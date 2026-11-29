"""
Streaming com Spark Structured Streaming: Kafka -> camada bronze (Iceberg).

Dois tópicos, duas consultas contínuas no mesmo job:
* pos_transactions: vendas no caixa das lojas físicas -> bronze.streaming.pos_transactions
* app_events: cliques do app (clickstream)            -> bronze.streaming.app_events

Para cada tópico:
1. LER: readStream cria um DataFrame "infinito", que representa as mensagens que ainda vão chegar.
2. TRANSFORMAR: abre o JSON em colunas tipadas, com um schema explícito (o contrato do evento).
3. ESCREVER: a cada 10 segundos, grava o micro-lote em modo append numa tabela Iceberg.

A bronze guarda o dado como chegou: nada é filtrado nem deduplicado aqui. Os eventos do app
reenviados numa falha de rede aparecem duas vezes, com o mesmo event_id, e a camada silver
(dbt) é quem remove as duplicatas. Por isso a bronze também guarda o JSON original (payload)
e a posição da mensagem no Kafka (partition, offset): é a prova do que chegou e em que ordem.
"""

import os

from pyspark.sql import SparkSession
from pyspark.sql.functions import col, current_timestamp, from_json, to_timestamp
from pyspark.sql.types import DoubleType, IntegerType, StringType, StructField, StructType

CATALOG = "bronze"
NAMESPACE = "streaming"

CATALOG_URL = os.environ.get("LAKEKEEPER_CATALOG_URL", "http://lakekeeper:8181/catalog")
S3_ENDPOINT = os.environ.get("S3_ENDPOINT", "http://seaweedfs:8333")  # SeaweedFS simula um storage S3 localmente
S3_ACCESS_KEY = os.environ["AWS_ACCESS_KEY_ID"]
S3_SECRET_KEY = os.environ["AWS_SECRET_ACCESS_KEY"]
KAFKA_BOOTSTRAP_SERVERS = os.environ.get("KAFKA_BOOTSTRAP_SERVERS", "kafka:9092")
# O checkpoint guarda o progresso de cada consulta (até que offset do Kafka já foi gravado).
# Se o job cair e reiniciar, ele continua de onde parou, sem perder nem duplicar micro-lotes.
CHECKPOINT_ROOT = os.environ.get("CHECKPOINT_ROOT", "s3a://bronze/_checkpoints")


def schema(*fields):
    return StructType([StructField(name, kind, True) for name, kind in fields])


# Tópico -> (tabela de destino, schema do evento).
STREAMS = {
    "pos_transactions": (
        "pos_transactions",
        schema(
            ("transaction_id", StringType()),
            ("event_timestamp", StringType()),
            ("store_id", StringType()),
            ("register_id", IntegerType()),
            ("employee_id", IntegerType()),
            ("customer_id", IntegerType()),
            ("product_id", IntegerType()),
            ("quantity", IntegerType()),
            ("unit_price", DoubleType()),
            ("discount", DoubleType()),
            ("payment_method", StringType()),
        ),
    ),
    "app_events": (
        "app_events",
        schema(
            ("event_id", StringType()),
            ("event_type", StringType()),
            ("event_timestamp", StringType()),
            ("session_id", StringType()),
            ("customer_id", IntegerType()),
            ("device", StringType()),
            ("app_version", StringType()),
            ("product_id", IntegerType()),
            ("search_term", StringType()),
            ("rating", IntegerType()),
            ("comment", StringType()),
        ),
    ),
}

# A SparkSession conhece dois sistemas externos: o catálogo Iceberg (Lakekeeper), com os
# metadados das tabelas, e o storage S3 (SeaweedFS), onde ficam os arquivos e os checkpoints.
spark = (
    SparkSession.builder.appName("StreamingToBronze")
    .config("spark.sql.extensions", "org.apache.iceberg.spark.extensions.IcebergSparkSessionExtensions")
    .config(f"spark.sql.catalog.{CATALOG}", "org.apache.iceberg.spark.SparkCatalog")
    .config(f"spark.sql.catalog.{CATALOG}.type", "rest")
    .config(f"spark.sql.catalog.{CATALOG}.uri", CATALOG_URL)
    .config(f"spark.sql.catalog.{CATALOG}.warehouse", CATALOG)
    .config(f"spark.sql.catalog.{CATALOG}.io-impl", "org.apache.iceberg.aws.s3.S3FileIO")
    .config(f"spark.sql.catalog.{CATALOG}.s3.endpoint", S3_ENDPOINT)
    .config(f"spark.sql.catalog.{CATALOG}.s3.path-style-access", "true")
    .config("spark.hadoop.fs.s3a.endpoint", S3_ENDPOINT)
    .config("spark.hadoop.fs.s3a.access.key", S3_ACCESS_KEY)
    .config("spark.hadoop.fs.s3a.secret.key", S3_SECRET_KEY)
    .config("spark.hadoop.fs.s3a.path.style.access", "true")
    .config("spark.hadoop.fs.s3a.impl", "org.apache.hadoop.fs.s3a.S3AFileSystem")
    .config("spark.hadoop.fs.s3a.connection.ssl.enabled", "false")
    .config("spark.sql.session.timeZone", "UTC")
    .config("spark.sql.shuffle.partitions", "4")  # poucas partições: ambiente de laboratório, baixo volume
    .getOrCreate()
)
spark.sparkContext.setLogLevel("WARN")
spark.sql(f"CREATE NAMESPACE IF NOT EXISTS {CATALOG}.{NAMESPACE}")


def start(topic, table, event_schema):
    kafka = (
        spark.readStream.format("kafka")
        .option("kafka.bootstrap.servers", KAFKA_BOOTSTRAP_SERVERS)
        .option("subscribe", topic)
        # earliest: na primeira execução, lê tudo o que o tópico ainda guarda.
        .option("startingOffsets", "earliest")
        .option("failOnDataLoss", "false")
        .load()
    )
    events = (
        kafka.select(
            from_json(col("value").cast("string"), event_schema).alias("e"),
            col("value").cast("string").alias("payload"),
            col("partition").alias("kafka_partition"),
            col("offset").alias("kafka_offset"),
            col("timestamp").alias("kafka_timestamp"),
        )
        .select("e.*", "payload", "kafka_partition", "kafka_offset", "kafka_timestamp")
        .withColumn("event_timestamp", to_timestamp(col("event_timestamp")))
        # Momento em que o evento chegou ao lakehouse: a diferença para event_timestamp é a latência.
        .withColumn("ingestion_timestamp", current_timestamp())
    )
    return (
        events.writeStream.format("iceberg")
        .outputMode("append")
        .trigger(processingTime="10 seconds")
        .option("checkpointLocation", f"{CHECKPOINT_ROOT}/{table}")
        .toTable(f"{CATALOG}.{NAMESPACE}.{table}")
    )


for topic, (table, event_schema) in STREAMS.items():
    start(topic, table, event_schema)
    print(f"[streaming] {topic} -> {CATALOG}.{NAMESPACE}.{table}", flush=True)

# Mantém o job vivo, processando micro-lotes até ser interrompido.
spark.streams.awaitAnyTermination()
