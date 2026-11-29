"""
Emulador de PDV (ponto de venda) das lojas físicas.

A cada poucos segundos, um caixa fecha um carrinho: 1 a 4 itens com o mesmo transaction_id.
Cada item vira uma mensagem JSON no tópico pos_transactions. Lojas, caixas, clientes e produtos
vêm do sales_db, para que as vendas da loja se liguem às vendas online pelo mesmo cliente.
"""

import json
import os
import random
import time
import uuid
from datetime import datetime, timezone

import psycopg2
from kafka import KafkaProducer

KAFKA_BOOTSTRAP_SERVERS = os.environ.get("KAFKA_BOOTSTRAP_SERVERS", "kafka:9092")
KAFKA_TOPIC = os.environ.get("KAFKA_TOPIC", "pos_transactions")
SALES_DB_DSN = os.environ.get("SALES_DB_DSN", "postgresql://sales_user:sales_pass@sales_db:5432/sales_db")
SLEEP_SECONDS = float(os.environ.get("SLEEP_SECONDS", "2"))

PAYMENT_METHODS = ["credit_card", "debit_card", "cash", "pix"]
DISCOUNTS = [0, 0, 0, 0.05, 0.1, 0.15]


def load_catalog():
    conn = psycopg2.connect(SALES_DB_DSN)
    with conn, conn.cursor() as cur:
        cur.execute("SELECT store_id, region FROM stores")
        stores = cur.fetchall()
        cur.execute("SELECT store_id, employee_id FROM employees WHERE role = 'Cashier'")
        cashiers = {}
        for store_id, employee_id in cur.fetchall():
            cashiers.setdefault(store_id, []).append(employee_id)
        cur.execute("SELECT region, customer_id FROM customers")
        customers_by_region = {}
        for region, customer_id in cur.fetchall():
            customers_by_region.setdefault(region, []).append(customer_id)
        cur.execute("SELECT product_id, unit_price FROM products WHERE active")
        products = cur.fetchall()
    conn.close()
    return stores, cashiers, customers_by_region, products


def build_cart_events(stores, cashiers, customers_by_region, products):
    store_id, region = random.choice(stores)
    transaction_id = str(uuid.uuid4())
    event_timestamp = datetime.now(timezone.utc).isoformat()
    # 80% dos carrinhos têm cliente identificado (CPF na nota ou programa de fidelidade);
    # o cliente é da mesma região da loja.
    customer_id = random.choice(customers_by_region[region]) if random.random() < 0.8 else None
    employee_id = random.choice(cashiers[store_id])
    register_id = random.randint(1, 4)
    payment_method = random.choice(PAYMENT_METHODS)

    for product_id, unit_price in random.sample(products, k=random.randint(1, 4)):
        yield {
            "transaction_id": transaction_id,
            "event_timestamp": event_timestamp,
            "store_id": store_id,
            "register_id": register_id,
            "employee_id": employee_id,
            "customer_id": customer_id,
            "product_id": product_id,
            "quantity": random.randint(1, 3),
            "unit_price": float(unit_price),
            "discount": random.choice(DISCOUNTS),
            "payment_method": payment_method,
        }


def main():
    catalog = load_catalog()
    producer = KafkaProducer(
        bootstrap_servers=[KAFKA_BOOTSTRAP_SERVERS],
        value_serializer=lambda v: json.dumps(v).encode("utf-8"),
        key_serializer=lambda k: k.encode("utf-8"),
    )
    print(f"Emulador de PDV iniciado - publicando no tópico '{KAFKA_TOPIC}'", flush=True)
    while True:
        for event in build_cart_events(*catalog):
            # Chave = transaction_id: todos os itens de uma compra vão para a mesma partição,
            # na ordem em que o caixa os registrou.
            producer.send(KAFKA_TOPIC, key=event["transaction_id"], value=event)
            print(f"Venda registrada: {event}", flush=True)
        producer.flush()
        time.sleep(SLEEP_SECONDS)


if __name__ == "__main__":
    main()
