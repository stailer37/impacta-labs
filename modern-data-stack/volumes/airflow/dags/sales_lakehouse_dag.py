"""
Pipeline em lote do lakehouse em três DAGs, encadeadas por datasets (no Airflow 3, "assets"):

    ingest_sales_db --[bronze.sales_db]--> dbt_silver --[silver.retail]--> dbt_gold --[gold.marts]

Uma DAG não chama a outra. Cada uma declara o dado que produz (outlets) e o dado de que depende
(schedule). Quando a etapa de cima atualiza o dataset, o Airflow inicia a de baixo.

* ingest_sales_db: o Airflow não processa dado. Ele pede ao Docker um container da imagem
  spark_batch, que lê o sales_db via JDBC (carga incremental) e faz append na bronze. O Spark
  roda separado do Airflow, como rodaria num cluster; o Airflow só coordena. Não tem
  agendamento: roda quando alguém dispara (exercício 2 do roteiro).
* dbt_silver: o snapshot registra as mudanças de loyalty_tier (SCD tipo 2); depois, a silver é
  construída e testada.
* dbt_gold: a gold é construída e testada.

O dataset de cada camada é atualizado pela tarefa de teste. Se um teste da silver falha, o
dataset silver.retail não muda, e a dbt_gold não roda: o dashboard continua com o dado da
execução anterior, em vez de mostrar um dado errado.

As DAGs dbt_silver e dbt_gold nascem pausadas: o roteiro as ativa no exercício 6, quando as
tabelas de streaming (bronze.streaming.*) já existem.

Pré-requisito: a imagem modern-data-stack-spark-batch:latest construída
(docker compose --profile batch build spark_batch).
"""

from datetime import datetime, timedelta

from airflow import DAG
from airflow.datasets import Dataset
from airflow.operators.bash import BashOperator
from airflow.providers.docker.operators.docker import DockerOperator

DBT = "dbt {command} --project-dir /opt/dbt/sales_lakehouse"
DEFAULT_ARGS = {"retries": 1, "retry_delay": timedelta(seconds=30)}
START = datetime(2026, 1, 1)

# Um dataset por camada. O nome é só um identificador: o Airflow não lê a tabela, só registra
# quando a etapa que a produz termina bem.
BRONZE_SALES_DB = Dataset("bronze.sales_db")
SILVER = Dataset("silver.retail")
GOLD = Dataset("gold.marts")


def dbt(task_id, command, outlets=None):
    return BashOperator(task_id=task_id, bash_command=DBT.format(command=command), outlets=outlets or [])


with DAG(
    dag_id="ingest_sales_db",
    description="Ingestão Spark (JDBC) do sales_db na bronze, sob demanda.",
    schedule=None,
    start_date=START,
    catchup=False,
    max_active_runs=1,
    # Já nasce ativa: sem agendamento, ela só roda quando alguém dispara.
    is_paused_upon_creation=False,
    default_args=DEFAULT_ARGS,
    tags=["spark", "sales_lakehouse"],
):
    DockerOperator(
        task_id="ingest_sales_db",
        image="modern-data-stack-spark-batch:latest",
        # O Airflow fala com o Docker por um proxy que só libera criar, iniciar e remover containers.
        docker_url="tcp://docker-proxy:2375",
        network_mode="modern-data-stack_infra-data-network",
        environment={
            "AWS_ACCESS_KEY_ID": "4PRJYFLGzQYTnOJGH1gA",
            "AWS_SECRET_ACCESS_KEY": "ovBkCsqh2cXNkyoteCzQMV5JWCUk5tHfsG1GwYbD",
        },
        auto_remove="success",
        mount_tmp_dir=False,
        outlets=[BRONZE_SALES_DB],
    )

with DAG(
    dag_id="dbt_silver",
    description="Snapshot do cliente e silver, quando a bronze do sales_db muda.",
    schedule=[BRONZE_SALES_DB],
    start_date=START,
    catchup=False,
    max_active_runs=1,
    default_args=DEFAULT_ARGS,
    tags=["dbt", "sales_lakehouse"],
):
    (
        dbt("dbt_snapshot", "snapshot")
        >> dbt("dbt_run_silver", "run --select silver")
        >> dbt("dbt_test_silver", "test --select silver", outlets=[SILVER])
    )

with DAG(
    dag_id="dbt_gold",
    description="Gold (dimensões, fatos e data products), quando a silver muda.",
    schedule=[SILVER],
    start_date=START,
    catchup=False,
    max_active_runs=1,
    default_args=DEFAULT_ARGS,
    tags=["dbt", "sales_lakehouse"],
):
    dbt("dbt_run_gold", "run --select gold") >> dbt("dbt_test_gold", "test --select gold", outlets=[GOLD])
