"""
Emulador dos eventos do app (clickstream).

Cada sessão de um cliente gera uma sequência de eventos JSON no tópico app_events:
session_start, buscas, visualizações de produto, carrinho, início de checkout e, às vezes,
uma avaliação do app. Dois comportamentos do mundo real estão embutidos de propósito:

* Duplicatas: numa falha de rede, o app reenvia o evento. Cerca de 5% dos eventos chegam
  duas vezes, com o mesmo event_id. A bronze guarda as duas cópias; a silver remove.
* Sinal de churn: quem parou de comprar abre menos o app, e quem teve a última entrega
  atrasada avalia mal ("Não compro de novo."). É desse sinal que a gold calcula o risco
  de churn por cliente.
"""

import json
import os
import random
import time
import uuid
from datetime import datetime, timedelta, timezone

import psycopg2
from kafka import KafkaProducer

KAFKA_BOOTSTRAP_SERVERS = os.environ.get("KAFKA_BOOTSTRAP_SERVERS", "kafka:9092")
KAFKA_TOPIC = os.environ.get("KAFKA_TOPIC", "app_events")
SALES_DB_DSN = os.environ.get("SALES_DB_DSN", "postgresql://sales_user:sales_pass@sales_db:5432/sales_db")
SLEEP_SECONDS = float(os.environ.get("SLEEP_SECONDS", "1"))
DUPLICATE_RATE = float(os.environ.get("DUPLICATE_RATE", "0.05"))

APP_VERSIONS = ["5.2.0", "5.3.1", "5.4.0"]
SEARCH_TERMS = ["tênis", "fone bluetooth", "presente", "cafeteira", "jaqueta", "kit skincare", "quebra-cabeça"]
GOOD_REVIEWS = ["Chegou antes do prazo!", "Entrega rápida, recomendo.", "App fácil de usar.", "Ótimos preços."]
BAD_REVIEWS = [
    "Entrega atrasou de novo. Não compro de novo.",
    "Pedido chegou uma semana depois do prometido.",
    "Prazo de entrega não é cumprido na minha região.",
]


def load_customers():
    """Clientes com o peso de atividade no app e se a última entrega atrasou."""
    conn = psycopg2.connect(SALES_DB_DSN)
    with conn, conn.cursor() as cur:
        cur.execute(
            """
            WITH last_order AS (
                SELECT DISTINCT ON (o.customer_id)
                    o.customer_id, o.order_date,
                    s.delivered_at::date > s.promised_date AS late
                FROM orders o
                LEFT JOIN shipments s USING (order_id)
                WHERE o.status <> 'canceled'
                ORDER BY o.customer_id, o.order_date DESC
            )
            SELECT c.customer_id, lo.order_date, coalesce(lo.late, false)
            FROM customers c
            LEFT JOIN last_order lo USING (customer_id)
            """
        )
        rows = cur.fetchall()
        cur.execute("SELECT product_id FROM products WHERE active")
        products = [r[0] for r in cur.fetchall()]
        cur.execute("SELECT max(order_date) FROM orders")
        cutoff = cur.fetchone()[0]
    conn.close()

    customers, weights = [], []
    for customer_id, last_order, late in rows:
        active = last_order is not None and last_order >= cutoff - timedelta(days=90)
        customers.append((customer_id, late))
        # Quem segue comprando abre o app com frequência; quem parou quase não abre.
        weights.append(1.0 if active else 0.15)
    return customers, weights, products


def session_events(customer_id, late, products):
    session_id = str(uuid.uuid4())
    device = random.choice(["android", "ios"])
    app_version = random.choice(APP_VERSIONS)
    clock = datetime.now(timezone.utc)

    def event(event_type, **fields):
        nonlocal clock
        clock += timedelta(seconds=random.uniform(2, 40))
        return {
            "event_id": str(uuid.uuid4()),
            "event_type": event_type,
            "event_timestamp": clock.isoformat(),
            "session_id": session_id,
            "customer_id": customer_id,
            "device": device,
            "app_version": app_version,
            "product_id": fields.get("product_id"),
            "search_term": fields.get("search_term"),
            "rating": fields.get("rating"),
            "comment": fields.get("comment"),
        }

    yield event("session_start")
    for _ in range(random.randint(0, 2)):
        yield event("search", search_term=random.choice(SEARCH_TERMS))
    viewed = random.sample(products, k=random.randint(1, 4))
    for product_id in viewed:
        yield event("product_view", product_id=product_id)
    if random.random() < 0.3:
        yield event("add_to_cart", product_id=viewed[0])
        if random.random() < 0.4:
            yield event("checkout_start")
    if random.random() < 0.1:
        if late:
            yield event("app_review", rating=random.randint(1, 2), comment=random.choice(BAD_REVIEWS))
        else:
            yield event("app_review", rating=random.randint(4, 5), comment=random.choice(GOOD_REVIEWS))


def main():
    customers, weights, products = load_customers()
    producer = KafkaProducer(
        bootstrap_servers=[KAFKA_BOOTSTRAP_SERVERS],
        value_serializer=lambda v: json.dumps(v, ensure_ascii=False).encode("utf-8"),
        key_serializer=lambda k: k.encode("utf-8"),
    )
    print(f"Emulador do app iniciado - publicando no tópico '{KAFKA_TOPIC}'", flush=True)
    while True:
        customer_id, late = random.choices(customers, weights=weights, k=1)[0]
        # O app guarda os eventos da sessão e envia tudo ao final, como um app real faz para
        # economizar bateria e rede: o último evento acontece agora, e os anteriores, antes.
        session = list(session_events(customer_id, late, products))
        shift = datetime.fromisoformat(session[-1]["event_timestamp"]) - datetime.now(timezone.utc)
        for event in session:
            event["event_timestamp"] = (datetime.fromisoformat(event["event_timestamp"]) - shift).isoformat()
        for event in session:
            # Chave = session_id: a sessão inteira vai para a mesma partição, e os eventos dela
            # (abrir o app, buscar, ver produto, carrinho) ficam na ordem em que aconteceram.
            producer.send(KAFKA_TOPIC, key=event["session_id"], value=event)
            if random.random() < DUPLICATE_RATE:
                # Reenvio após falha de rede: mesmo event_id, mesmo conteúdo, mesma chave.
                producer.send(KAFKA_TOPIC, key=event["session_id"], value=event)
        producer.flush()
        print(f"Sessão enviada: cliente {customer_id}", flush=True)
        time.sleep(SLEEP_SECONDS)


if __name__ == "__main__":
    main()
