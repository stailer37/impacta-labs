"""
Ingestão em lote do sales_db (PostgreSQL) para a camada bronze, com Spark via JDBC.

A bronze é a camada raw: só recebe linhas novas (append), nunca altera nem apaga.
Cada mudança na origem vira uma linha a mais, com o _ingested_at da carga. Assim a
bronze guarda o histórico de tudo o que chegou, e a silver (dbt) reconstrói o estado
atual de cada registro: a versão com o maior updated_at.

Para cada tabela de origem:
1. MARCA D'ÁGUA: lê o maior updated_at já gravado na bronze. Na primeira execução
   a tabela ainda não existe, e a carga é completa.
2. LEITURA PARALELA: lê no PostgreSQL só as linhas com updated_at >= marca d'água,
   dividindo a consulta em faixas da chave (partitionColumn), uma por conexão.
3. APPEND: grava as linhas lidas como linhas novas. Cada execução é um commit
   atômico no Iceberg, com um snapshot novo.

A comparação usa >= (e não >) de propósito: uma linha gravada na origem no mesmo
instante da marca d'água não se perde. As linhas da fronteira que a bronze já tem
(mesma chave e mesmo updated_at) são descartadas antes do append, então rodar o job
duas vezes seguidas não grava nada repetido.

Limite conhecido: uma linha apagada na origem não aparece na consulta incremental.
Para capturar exclusões é preciso CDC (Change Data Capture), lendo o log do banco.
"""

import os
import time

from pyspark.sql import SparkSession
from pyspark.sql.functions import col, current_timestamp, lit

CATALOG = "bronze"
NAMESPACE = "sales_db"

JDBC_URL = os.environ.get("SALES_DB_JDBC_URL", "jdbc:postgresql://sales_db:5432/sales_db")
JDBC_USER = os.environ.get("SALES_DB_USER", "sales_user")
JDBC_PASSWORD = os.environ.get("SALES_DB_PASSWORD", "sales_pass")
CATALOG_URL = os.environ.get("LAKEKEEPER_CATALOG_URL", "http://lakekeeper:8181/catalog")
S3_ENDPOINT = os.environ.get("S3_ENDPOINT", "http://seaweedfs:8333")
# Cada partição da leitura abre uma conexão no banco de origem. Em produção, esse número
# é limitado para não sobrecarregar o sistema transacional.
NUM_PARTITIONS = int(os.environ.get("JDBC_NUM_PARTITIONS", "4"))

# Tabela de origem -> (consulta, chave do registro, coluna de partição da leitura).
# A consulta precisa expor updated_at: é a coluna de marca d'água.
# order_items não tem updated_at; herda o do pedido, que muda sempre que o pedido muda.
# stores não tem updated_at; é pequena e vem inteira a cada execução.
TABLES = {
    "stores": ("SELECT s.*, NULL::timestamptz AS updated_at FROM stores s", ["store_id"], None),
    "employees": ("SELECT * FROM employees", ["employee_id"], None),
    "products": ("SELECT * FROM products", ["product_id"], None),
    "customers": ("SELECT * FROM customers", ["customer_id"], "customer_id"),
    "orders": ("SELECT * FROM orders", ["order_id"], "order_id"),
    "order_items": (
        "SELECT oi.*, o.updated_at FROM order_items oi JOIN orders o USING (order_id)",
        ["order_id", "line_number"],
        "order_id",
    ),
    "shipments": ("SELECT * FROM shipments", ["shipment_id"], "shipment_id"),
}

spark = (
    SparkSession.builder.appName("IngestSalesDb")
    .config("spark.sql.extensions", "org.apache.iceberg.spark.extensions.IcebergSparkSessionExtensions")
    .config(f"spark.sql.catalog.{CATALOG}", "org.apache.iceberg.spark.SparkCatalog")
    .config(f"spark.sql.catalog.{CATALOG}.type", "rest")
    .config(f"spark.sql.catalog.{CATALOG}.uri", CATALOG_URL)
    .config(f"spark.sql.catalog.{CATALOG}.warehouse", CATALOG)
    .config(f"spark.sql.catalog.{CATALOG}.io-impl", "org.apache.iceberg.aws.s3.S3FileIO")
    .config(f"spark.sql.catalog.{CATALOG}.s3.endpoint", S3_ENDPOINT)
    .config(f"spark.sql.catalog.{CATALOG}.s3.path-style-access", "true")
    .config("spark.sql.session.timeZone", "UTC")
    .config("spark.sql.shuffle.partitions", "4")
    .getOrCreate()
)
spark.sparkContext.setLogLevel("WARN")


def jdbc(query):
    """DataFrame de uma consulta no PostgreSQL, sem paralelismo (uma conexão)."""
    return (
        spark.read.format("jdbc")
        .option("url", JDBC_URL)
        .option("driver", "org.postgresql.Driver")
        .option("user", JDBC_USER)
        .option("password", JDBC_PASSWORD)
        .option("query", query)
        .load()
    )


def watermark(table):
    """Maior updated_at já gravado na bronze, ou None se a tabela ainda não existe."""
    if not spark.catalog.tableExists(table):
        return None
    return spark.sql(f"SELECT max(updated_at) AS wm FROM {table}").first()["wm"]


def read_increment(query, partition_column, wm):
    source = f"SELECT * FROM ({query}) q"
    if wm is not None:
        source += f" WHERE updated_at >= TIMESTAMPTZ '{wm.isoformat()}+00'"

    if partition_column is None:
        return jdbc(source)

    # As faixas da leitura paralela precisam dos limites da chave dentro do incremento.
    bounds = jdbc(f"SELECT min({partition_column}) AS lo, max({partition_column}) AS hi FROM ({source}) b").first()
    if bounds["lo"] is None:
        return jdbc(source)
    return (
        spark.read.format("jdbc")
        .option("url", JDBC_URL)
        .option("driver", "org.postgresql.Driver")
        .option("user", JDBC_USER)
        .option("password", JDBC_PASSWORD)
        .option("dbtable", f"({source}) src")
        .option("partitionColumn", partition_column)
        .option("lowerBound", bounds["lo"])
        .option("upperBound", bounds["hi"] + 1)
        .option("numPartitions", NUM_PARTITIONS)
        .load()
    )


spark.sql(f"CREATE NAMESPACE IF NOT EXISTS {CATALOG}.{NAMESPACE}")

for name, (query, keys, partition_column) in TABLES.items():
    started = time.time()
    table = f"{CATALOG}.{NAMESPACE}.{name}"
    wm = watermark(table)
    increment = read_increment(query, partition_column, wm)
    if wm is not None:
        # Fronteira da marca d'água: o >= relê as versões que a bronze já tem; elas não entram de novo.
        already_loaded = spark.table(table).where(col("updated_at") == lit(wm)).select(*keys, "updated_at")
        increment = increment.join(already_loaded, on=[*keys, "updated_at"], how="left_anti")
    increment = increment.withColumn("_ingested_at", current_timestamp())
    increment.cache()
    rows = increment.count()

    if not spark.catalog.tableExists(table):
        increment.writeTo(table).using("iceberg").tableProperty("format-version", "2").create()
        action = "carga completa (tabela criada)"
    elif rows == 0:
        action = "nada novo"
    else:
        increment.writeTo(table).append()
        action = "append"
    increment.unpersist()

    print(
        f"[ingest] {table}: marca d'água={wm or 'nenhuma'} | linhas lidas={rows} "
        f"| partições={increment.rdd.getNumPartitions()} | {action} | {time.time() - started:.1f}s",
        flush=True,
    )

spark.stop()
