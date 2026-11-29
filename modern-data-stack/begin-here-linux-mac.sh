#!/bin/bash
# Starts the lab core (storage, catalog, Trino, sales_db and Superset). Each argument adds a layer:
#   bash begin-here-linux-mac.sh            core only
#   bash begin-here-linux-mac.sh streaming  core + Kafka, producers and Spark Streaming
#   bash begin-here-linux-mac.sh airflow    core + Airflow
#   bash begin-here-linux-mac.sh all        everything
set -e

profiles=()
for layer in "$@"; do
  case "$layer" in
    streaming|airflow) profiles+=(--profile "$layer") ;;
    all) profiles+=(--profile streaming --profile airflow) ;;
    *) echo "Camada desconhecida: $layer (use streaming, airflow ou all)"; exit 1 ;;
  esac
done

# The Spark batch image is built up front: exercise 2 and the Airflow DAG run it.
docker compose --profile batch build spark_batch
docker compose "${profiles[@]}" up -d
echo "Modern Data Stack is starting up..."
