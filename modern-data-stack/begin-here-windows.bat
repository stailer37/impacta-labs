@echo off
setlocal enabledelayedexpansion

REM Starts the lab core (storage, catalog, Trino, sales_db and Superset). Each argument adds a layer:
REM   begin-here-windows.bat            core only
REM   begin-here-windows.bat streaming  core + Kafka, producers and Spark Streaming
REM   begin-here-windows.bat airflow    core + Airflow
REM   begin-here-windows.bat all        everything

set PROFILES=
for %%L in (%*) do (
  if /I "%%L"=="streaming" (
    set PROFILES=!PROFILES! --profile streaming
  ) else if /I "%%L"=="airflow" (
    set PROFILES=!PROFILES! --profile airflow
  ) else if /I "%%L"=="all" (
    set PROFILES=!PROFILES! --profile streaming --profile airflow
  ) else (
    echo Camada desconhecida: %%L ^(use streaming, airflow ou all^)
    exit /b 1
  )
)

REM The Spark batch image is built up front: exercise 2 and the Airflow DAG run it.
docker compose --profile batch build spark_batch
docker compose !PROFILES! up -d
echo Modern Data Stack is starting up...

endlocal
