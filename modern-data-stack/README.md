# Modern Data Stack: por que a recompra caiu?

Este laboratório monta um **data lakehouse** completo em Docker e o usa para responder uma pergunta de negócio de um varejo omnichannel:

> **A recompra em 90 dias caiu no último trimestre. Por quê, e quem a empresa deve chamar de volta?**

O varejo vende pelo app, pelo site e por lojas físicas. Os dados chegam de três fontes: o banco transacional de pedidos, o caixa das lojas e os cliques do app. Nos exercícios, você leva esses dados da origem até um dashboard, camada por camada, e no fim encontra a causa da queda nos dados.

## Estrutura do repositório

- `configs/`: configuração de cada ferramenta, os produtores de eventos e o job Spark.
- `volumes/`: dados persistidos dos containers, a DAG do Airflow e o projeto dbt.
- `begin-here-linux-mac.sh` e `begin-here-windows.bat`: sobem o núcleo do ambiente e, se pedido, as camadas de streaming e do Airflow.

## Arquitetura

```mermaid
flowchart LR
    subgraph SRC["Fontes"]
        PG[("PostgreSQL<br/>sales_db")]
        POS["pos_producer<br/>caixa das lojas"]
        APP["app_producer<br/>cliques do app"]
    end

    subgraph INGEST["Ingestão"]
        BATCH["Spark (lote)<br/>JDBC + append"]
        KAFKA["Kafka<br/>pos_transactions, app_events"]
        STREAM["Spark Structured Streaming"]
    end

    subgraph LAKE["Lakehouse: Iceberg (Lakekeeper) sobre SeaweedFS"]
        BRONZE[("bronze<br/>tudo o que chegou<br/>(só append)")]
        SILVER[("silver<br/>limpa, sem duplicatas<br/>+ histórico do cliente")]
        GOLD[("gold<br/>dimensões, fatos<br/>e data products")]
    end

    subgraph CONSUME["Consumo"]
        TRINO["Trino"]
        SUPERSET["Superset<br/>dashboard Recompra do varejo"]
    end

    AIRFLOW["Airflow<br/>3 DAGs encadeadas por datasets"]

    PG --> BATCH --> BRONZE
    POS --> KAFKA
    APP --> KAFKA
    KAFKA --> STREAM --> BRONZE
    BRONZE -->|dbt| SILVER -->|dbt| GOLD
    GOLD --> TRINO --> SUPERSET
    AIRFLOW -. ingest_sales_db .-> BATCH
    AIRFLOW -. dbt_silver e dbt_gold .-> SILVER
```

## Tecnologias

| Ferramenta | Papel no lab |
|---|---|
| [PostgreSQL](https://www.postgresql.org/docs/) | `sales_db`, o banco transacional de pedidos (a fonte em lote). |
| [Apache Kafka](https://kafka.apache.org/documentation/) | Recebe os eventos do caixa e do app em tempo real. |
| [Apache Spark](https://spark.apache.org/docs/latest/) | Ingestão em lote (JDBC) e em streaming (Structured Streaming) na bronze. |
| [SeaweedFS](https://github.com/seaweedfs/seaweedfs/wiki) | Armazenamento de objetos compatível com S3, onde ficam os arquivos do lakehouse. |
| [Apache Iceberg](https://iceberg.apache.org/docs/latest/) | Formato de tabela: transações ACID, `MERGE`, snapshots e *time travel*. |
| [Lakekeeper](https://docs.lakekeeper.io/) | Catálogo REST do Iceberg, com um warehouse por camada. |
| [Trino](https://trino.io/docs/current/) | Motor SQL que o dbt e o Superset usam para ler e escrever no lakehouse. |
| [dbt (dbt-trino)](https://docs.getdbt.com/) | Transformação versionada e testada: silver, gold e o histórico do cliente. |
| [Apache Airflow](https://airflow.apache.org/docs/) | Orquestra a ingestão em lote e o dbt, em DAGs encadeadas por datasets. |
| [Apache Superset](https://superset.apache.org/docs/intro) | Dashboard e SQL Lab. |

## Como subir o ambiente

Pré-requisito: [Docker](https://www.docker.com/get-started/) com pelo menos 8 GB de memória disponíveis para os containers.

1. Clone o repositório e entre no diretório do lab:
   ```bash
   git clone https://github.com/stailer37/impacta-labs.git
   cd impacta-labs/modern-data-stack
   ```
2. Suba o núcleo do ambiente: armazenamento, catálogo, Trino, `sales_db` e Superset. O script também constrói a imagem do job Spark em lote:
   ```bash
   # Linux/Mac
   bash begin-here-linux-mac.sh
   # Windows
   begin-here-windows.bat
   ```
   O streaming e o Airflow ficam de fora para economizar memória: cada exercício sobe o que precisa. Para subir tudo de uma vez, passe `all` (ou `streaming`, ou `airflow`) ao script, por exemplo `bash begin-here-linux-mac.sh all`.
3. Acesse as ferramentas:

| Serviço | Endereço | Usuário/senha |
|---|---|---|
| Superset | [http://localhost:8088](http://localhost:8088) | `admin`/`impacta2025` |
| Airflow (camada `airflow`) | [http://localhost:8089](http://localhost:8089) | `admin`/`impacta2025` |
| Kafka UI (camada `streaming`) | [http://localhost:8083](http://localhost:8083) | sem login |
| SeaweedFS Filer (navegar nos buckets) | [http://localhost:8888](http://localhost:8888) | sem login |
| SeaweedFS Admin | [http://localhost:12535](http://localhost:12535) | sem login |
| SeaweedFS S3 API | `http://localhost:8333` | chaves em `configs/seaweedfs/s3.json` |
| Lakekeeper | [http://localhost:8181](http://localhost:8181) | sem login |
| Trino | [http://localhost:8084](http://localhost:8084) | usuário `trino`, sem senha |
| sales_db | `postgresql://localhost:5432/sales_db` | `sales_user`/`sales_pass` |
| Spark UI (streaming, camada `streaming`) | [http://localhost:4040](http://localhost:4040) | sem login |

Na subida, o ambiente já cria os buckets `bronze`, `silver` e `gold` no SeaweedFS, registra um warehouse para cada um no Lakekeeper e importa o dashboard no Superset.

> [!NOTE]
> Os serviços se dividem em camadas (*profiles* do Docker Compose), para o lab consumir só o que cada exercício usa:
>
> | Camada | Serviços | Quando sobe |
> |---|---|---|
> | núcleo | SeaweedFS, Lakekeeper, Trino, `sales_db` e Superset | Sempre, com o script de subida. |
> | `batch` | `spark_batch` e `dbt` | O `spark_batch` é a imagem que o Airflow executa; o script de subida a constrói. O `dbt` roda sob demanda, com `docker compose run --rm dbt <comando>`, no exercício 3; a partir do 5, quem o roda é o Airflow. |
> | `streaming` | Kafka, Kafka UI, `pos_producer`, `app_producer` e `spark_streaming` | No exercício 4. |
> | `airflow` | Airflow e `docker-proxy` | No exercício 2, para disparar a ingestão; no 5, para encadear o dbt. |

## O caso

O `sales_db` simula 21 meses de operação, de janeiro de 2025 a setembro de 2026, com cerca de 5.000 clientes e 20.000 pedidos online. Os dados são gerados de forma determinística: sempre os mesmos números.

| Tabela | Conteúdo |
|---|---|
| `customers` | Cliente, cidade, região e nível de fidelidade (`loyalty_tier`: Classic, Plus, Premium). |
| `orders` | Pedido online, com canal (`app` ou `web`) e status (`shipped`, `delivered`, `canceled`). |
| `order_items` | Itens de cada pedido, com preço e desconto. |
| `shipments` | Entrega de cada pedido: transportadora, data prometida e data de entrega. |
| `products` | Catálogo, com SKU e categoria. |
| `stores` e `employees` | Lojas físicas e funcionários. |

Todas as tabelas, exceto `stores`, têm a coluna `updated_at`, que a ingestão incremental usa.

Os eventos em tempo real complementam o banco:
- **Caixa das lojas** (`pos_producer`, tópico `pos_transactions`): cada carrinho fechado gera uma mensagem por item. Em 80% dos carrinhos o cliente se identifica.
- **App** (`app_producer`, tópico `app_events`): sessões com busca, visualização de produto, carrinho, checkout e avaliação do app. Cerca de 5% dos eventos chegam duplicados, como acontece quando o app reenvia um evento depois de uma falha de rede.

**A métrica.** `repurchase_90d` é a fração dos clientes ativos que fizeram 2 ou mais pedidos nos 90 dias até o fechamento do trimestre. Cliente ativo é quem fez pelo menos 1 pedido no período. Pedidos cancelados não contam. A definição completa está em `volumes/dbt/sales_lakehouse/models/gold/data_products/_data_products.yml`.

## Exercícios

Os exercícios seguem a ordem do pipeline: cada um usa o que o anterior produziu.

### 1. Conhecer a fonte

Antes de mover dado, olhe a origem. O Trino já tem um catálogo `sales_db` que lê o PostgreSQL diretamente, e o Superset já fala com o Trino pela conexão `Lakehouse`. Basta escrever o nome completo da tabela: `catálogo.schema.tabela`.

1. Abra o Superset em [http://localhost:8088](http://localhost:8088), entre com `admin`/`impacta2025` e abra o SQL Lab (`SQL` > `SQL Lab`), com o database `Lakehouse`.
2. Liste as tabelas da origem e veja as colunas de uma delas:
   ```sql
   SHOW TABLES FROM sales_db.public;
   ```
   ```sql
   DESCRIBE sales_db.public.orders;
   ```
   Repare que todas as tabelas, exceto `stores`, têm a coluna `updated_at`: é ela que a ingestão incremental do exercício 2 usa.
3. Rode as consultas abaixo, uma de cada vez:
   ```sql
   -- Pedidos por trimestre
   SELECT format('%dT/%d', quarter(created_at), year(created_at)) AS trimestre,
          count(*) AS pedidos
   FROM sales_db.public.orders
   GROUP BY 1
   ORDER BY min(created_at);
   ```
   ```sql
   -- Clientes por nível de fidelidade
   SELECT loyalty_tier, count(*) AS customers
   FROM sales_db.public.customers
   GROUP BY 1
   ORDER BY 2 DESC;
   ```

No painel da esquerda do SQL Lab, o seletor `Catalog` mostra cada catálogo do Trino com o seu nome:

| Catálogo | O que é |
|---|---|
| `sales_db` | A origem: o PostgreSQL, lido diretamente. |
| `bronze` | Tudo o que chegou da origem, só com append, e os eventos do streaming, como chegaram. |
| `silver` | Os dados limpos, sem duplicatas, e o histórico do cliente. |
| `gold` | Dimensões, fatos e os data products que o dashboard usa. |

Escolha um catálogo e um schema para navegar pelas tabelas. Nas consultas, o nome completo (`catálogo.schema.tabela`) funciona em qualquer catálogo selecionado. As camadas ficam vazias até a carga do exercício 2 e o dbt do exercício 3.

Consultar a origem dessa forma serve para explorar. Para análise, os dados precisam ir para o lakehouse: uma consulta pesada no banco transacional compete com as vendas.

### 2. Ingestão em lote com Spark via JDBC

O job `configs/spark/ingest_sales_db.py` copia o `sales_db` para a camada bronze (`bronze.sales_db.*`):

- **Leitura incremental:** o job lê só as linhas com `updated_at` maior ou igual ao maior `updated_at` que já está na bronze (a *watermark*).
- **Leitura paralela:** o Spark divide a consulta em 4 faixas da chave primária (`partitionColumn`) e lê as faixas ao mesmo tempo.
- **Só append:** a primeira execução cria a tabela Iceberg. As seguintes acrescentam as linhas lidas, com a hora da carga (`_ingested_at`), sem alterar nem apagar nada: a bronze é a camada raw. Se um registro mudou três vezes, a bronze guarda as três versões; a silver monta o estado atual no exercício 3. As linhas da fronteira da watermark que a bronze já tem são descartadas, então rodar o job duas vezes não grava nada repetido.

1. Suba a camada do Airflow, que vai disparar a carga:
   ```bash
   docker compose --profile airflow up -d
   ```
2. Abra o Airflow em [http://localhost:8089](http://localhost:8089) (`admin`/`impacta2025`). Na DAG `ingest_sales_db`, clique em `Trigger DAG` (o botão ▶). A DAG tem uma tarefa só, `ingest_sales_db`: o Airflow pede ao Docker um container com o job Spark e espera o fim.
3. Quando a tarefa ficar verde, abra o log dela (`Grid` > `ingest_sales_db` > `Logs`). Para cada tabela, uma linha `[ingest]` mostra a watermark e o número de linhas lidas. Na primeira carga, não há watermark: o job copia tudo.
4. Confira na bronze pelo SQL Lab do Superset. No seletor `Catalog`, escolha `bronze` e o schema `sales_db`: o painel da esquerda lista as tabelas que a carga criou. Compare a contagem com a da origem, do exercício 1:
   ```sql
   SELECT
       (SELECT count(*) FROM sales_db.public.orders) AS origem,
       (SELECT count(*) FROM bronze.sales_db.orders) AS bronze;
   ```
   As duas contagens devem ser iguais.
5. Veja a carga incremental funcionar com um **insert**. Crie um pedido novo na origem:
   ```bash
   docker compose exec -T -e PGPASSWORD=sales_pass sales_db psql -U sales_user -d sales_db -c "INSERT INTO orders (customer_id, channel, order_date, status, created_at, updated_at) SELECT customer_id, 'app', now(), 'shipped', now(), now() FROM customers WHERE customer_code = 'C-4821' RETURNING order_id"
   ```
   O comando fica numa linha só para funcionar igual no bash e no PowerShell. A resposta mostra o `order_id` do pedido novo.

   Rode de novo a comparação do passo 4. A origem tem um pedido a mais que a bronze:
   ```sql
   SELECT
       (SELECT count(*) FROM sales_db.public.orders) AS origem,
       (SELECT count(*) FROM bronze.sales_db.orders) AS bronze;
   ```
   Dispare a DAG `ingest_sales_db` de novo e, quando ela terminar, rode a comparação mais uma vez: as contagens voltam a ser iguais. No log da tarefa, a linha `[ingest]` de `orders` mostra a watermark da carga anterior e poucas linhas lidas, não as mais de 20 mil da primeira carga.
6. Agora faça um **update**. O pedido do passo 5 foi entregue: mude o status dele na origem:
   ```bash
   docker compose exec -T -e PGPASSWORD=sales_pass sales_db psql -U sales_user -d sales_db -c "UPDATE orders SET status = 'delivered', updated_at = now() WHERE order_id = (SELECT max(order_id) FROM orders)"
   ```
   A resposta esperada é `UPDATE 1`. Dispare a DAG `ingest_sales_db` e, quando ela terminar, rode a comparação de novo:
   ```sql
   SELECT
       (SELECT count(*) FROM sales_db.public.orders) AS origem,
       (SELECT count(*) FROM bronze.sales_db.orders) AS bronze;
   ```
   Desta vez a origem continua com o mesmo número de pedidos, mas a bronze tem uma linha a mais. Na origem, o update sobrescreveu o pedido; na bronze, ele virou uma linha nova. Veja as duas versões:
   ```sql
   SELECT order_id, status, updated_at, _ingested_at
   FROM bronze.sales_db.orders
   WHERE order_id = (SELECT max(order_id) FROM sales_db.public.orders)
   ORDER BY updated_at;
   ```
   A bronze guarda o pedido como `shipped` e como `delivered`, cada um com a hora da carga que o trouxe. A bronze é a camada raw: ela nunca altera nem apaga. Quem reconstrói a tabela como ela está na origem, com uma linha por pedido, é a silver, no exercício 3.
7. Veja como a tabela fica guardada no object storage. Primeiro, pergunte ao Trino, pelo SQL Lab, onde estão os arquivos de `orders`. A tabela de metadados `$files` lista os arquivos de dados:
   ```sql
   SELECT file_format, record_count, file_path
   FROM bronze.sales_db."orders$files";
   ```
   Depois, abra o Filer do SeaweedFS em [http://localhost:8888](http://localhost:8888) e navegue em `buckets/bronze`. O Lakekeeper dá a cada tabela uma pasta com um identificador (UUID), não com o nome da tabela: o `file_path` da consulta mostra qual é a pasta de `orders`. Dentro dela:
   - `data/`: os arquivos Parquet, com os dados guardados por coluna.
   - `metadata/`: um `metadata.json` por versão da tabela e os manifestos, em Avro.

   O catálogo guarda só o ponteiro para o `metadata.json` atual. Para o SeaweedFS, dado e metadado são só objetos.
8. Veja as versões da tabela. Cada carga que mudou a tabela criou um snapshot:
   ```sql
   SELECT committed_at, snapshot_id, operation
   FROM bronze.sales_db."orders$snapshots"
   ORDER BY committed_at;
   ```
   São três snapshots: a carga inicial, a do insert e a do update, todos com a operação `append`. Copie o `snapshot_id` da primeira linha, a carga inicial, e compare a tabela de antes com a de agora:
   ```sql
   SELECT
       (SELECT count(*) FROM bronze.sales_db.orders FOR VERSION AS OF <snapshot_id>) AS antes,
       (SELECT count(*) FROM bronze.sales_db.orders) AS agora;
   ```
   A versão antiga tem duas linhas a menos: o pedido novo e a segunda versão dele ainda não existiam. Nada foi restaurado: o Trino só seguiu outra versão nos metadados. Isso é o *time travel*.

### 3. Transformação com dbt: a parte do lote

O projeto dbt fica em `volumes/dbt/sales_lakehouse/`. Cada modelo é um `SELECT` versionado, com testes e dependências explícitas: o dbt monta a ordem de execução a partir dos `ref()` entre os modelos.

Os nomes dos modelos seguem a convenção do dbt, que indica pelo prefixo o papel de cada um:

| Prefixo | Papel | Camada no lab |
|---|---|---|
| `stg_` | *Staging*: um modelo por tabela de origem, só com ajustes leves (renomear, ajustar tipos, tirar duplicatas, pegar a versão mais recente). Ainda sem regra de negócio. | silver |
| `dim_` e `fct_` | Dimensões e fatos, o modelo que o negócio consome. | gold |

Por isso aparece `silver.retail.stg_orders`: *silver* é o nome da camada na arquitetura medalhão, e `stg_` é o nome que o dbt dá aos modelos que fazem esse papel. São dois vocabulários para a mesma ideia.

Parte do projeto usa os eventos do streaming, que só chegam no exercício 4. Por isso, o dbt roda em duas etapas: agora, só o que depende do lote, pela linha de comando; no exercício 5, o projeto inteiro, pelo Airflow.

1. Teste a conexão e rode a parte do lote (modelos, snapshot e testes):
   ```bash
   docker compose run --rm dbt debug
   docker compose run --rm dbt build --exclude "source:bronze_streaming+"
   ```
   O `--exclude "source:bronze_streaming+"` deixa de fora as tabelas de streaming da bronze e tudo o que depende delas.
2. Explore o que foi construído:
   - **silver** (`models/silver/`, catálogo `silver.retail`): um modelo `stg_*` por tabela do `sales_db`. A macro `latest_version` (`macros/latest_version.sql`) reconstrói a tabela transacional: de todas as versões que a bronze guardou, fica a com o maior `updated_at`. Depois, o modelo renomeia, ajusta tipos e calcula campos simples, como `is_late` e `delay_days` em `stg_shipments`.
   - **snapshot** (`snapshots/customers_snapshot.sql`, catálogo `silver.snapshots`): guarda cada mudança no cadastro do cliente, como a troca de `loyalty_tier`, como uma nova versão (SCD tipo 2).
   - **gold** (`models/gold/`, catálogo `gold.marts`): as dimensões `dim_customer` (uma linha por versão do cliente), `dim_product`, `dim_store`, `dim_channel` e `dim_date`, e o fato `fct_shipments`.
3. Veja a silver reconstruir a tabela transacional. Compare os pedidos na origem, na bronze e na silver pelo SQL Lab:
   ```sql
   SELECT
       (SELECT count(*) FROM sales_db.public.orders) AS origem,
       (SELECT count(*) FROM bronze.sales_db.orders) AS bronze,
       (SELECT count(*) FROM silver.retail.stg_orders) AS silver;
   ```
   A bronze tem uma linha a mais: as duas versões do pedido atualizado no exercício 2. A silver volta ao número da origem, com uma linha por pedido, na versão mais recente:
   ```sql
   SELECT order_id, status, updated_at
   FROM silver.retail.stg_orders
   WHERE order_id = (SELECT max(order_id) FROM sales_db.public.orders);
   ```
4. Veja o histórico do cliente funcionar. Mude o nível de fidelidade de um cliente na origem, como faria o CRM, que sobrescreve o valor antigo:
   ```bash
   docker compose exec -T -e PGPASSWORD=sales_pass sales_db psql -U sales_user -d sales_db -c "UPDATE customers SET loyalty_tier = 'Premium', updated_at = now() WHERE customer_code = 'C-4821'"
   ```
   A resposta esperada é `UPDATE 1`. Dispare a DAG `ingest_sales_db` no Airflow e, quando ela terminar, veja o cliente na bronze pelo SQL Lab:
   ```sql
   SELECT customer_code, loyalty_tier, updated_at, _ingested_at
   FROM bronze.sales_db.customers
   WHERE customer_code = 'C-4821'
   ORDER BY updated_at;
   ```
   A bronze tem duas linhas do cliente: a versão antiga e a nova. Nada foi sobrescrito. Agora rode a parte do lote do dbt de novo:
   ```bash
   docker compose run --rm dbt build --exclude "source:bronze_streaming+"
   ```
   Depois, consulte no SQL Lab:
   ```sql
   SELECT customer_code, loyalty_tier, valid_from, valid_to, is_current
   FROM gold.marts.dim_customer
   WHERE customer_code = 'C-4821'
   ORDER BY valid_from;
   ```
   A `silver.retail.stg_customers` tem só a versão atual do cliente, e a `dim_customer` tem as duas versões, com o período de validade de cada uma. No exercício 5, as vendas anteriores à mudança continuam ligadas à versão antiga: a recompra de um trimestre passado não muda quando o cliente sobe de nível hoje.

### 4. Streaming com Kafka e Spark Structured Streaming

O lote traz o retrato do banco a cada execução. O caixa das lojas e o app geram eventos o tempo todo, e esses eventos não passam pelo `sales_db`. O streaming leva cada evento para a bronze poucos segundos depois de ele acontecer.

1. Suba a camada de streaming: o Kafka, os produtores e o job de streaming:
   ```bash
   docker compose --profile streaming up -d
   ```
   Os tópicos `pos_transactions` e `app_events` são criados na primeira mensagem, com 3 partições cada. Cada produtor envia os eventos com uma **chave**, e o Kafka manda a mesma chave sempre para a mesma partição. A chave é escolhida pelo que precisa ficar em ordem:

   | Tópico | Chave | O que fica junto e em ordem |
   |---|---|---|
   | `pos_transactions` | `transaction_id` | Os itens de uma mesma compra no caixa |
   | `app_events` | `session_id` | Os eventos de uma sessão do app: abrir, buscar, ver produto, carrinho |

   No Kafka UI, a coluna `Key` de cada mensagem mostra a chave, e a coluna `Partition`, para onde ela foi.
2. No Kafka UI ([http://localhost:8083](http://localhost:8083)), abra `Topics` > `pos_transactions` > `Messages` e veja os eventos chegando. Exemplo de mensagem do caixa:
   ```json
   {
     "transaction_id": "f47ac10b-58cc-4372-a567-0e02b2c3d479",
     "event_timestamp": "2026-11-26T14:32:10.123456+00:00",
     "store_id": "STORE-03",
     "register_id": 2,
     "employee_id": 7,
     "customer_id": 123,
     "product_id": 45,
     "quantity": 2,
     "unit_price": 19.9,
     "discount": 0.05,
     "payment_method": "credit_card"
   }
   ```
3. O `spark_streaming` (`configs/spark/streaming_app.py`) lê os dois tópicos a cada 10 segundos e grava em `bronze.streaming.pos_transactions` e `bronze.streaming.app_events`. A bronze guarda o evento como chegou (`payload`), com a partição e o offset do Kafka. Acompanhe na Spark UI ([http://localhost:4040](http://localhost:4040)) ou consulte no SQL Lab:
   ```sql
   SELECT count(*) AS events,
          count(DISTINCT json_extract_scalar(payload, '$.event_id')) AS unique_events
   FROM bronze.streaming.app_events;
   ```
   A diferença entre as duas contagens são as duplicatas do app. A silver remove essas duplicatas no exercício 5.
4. Acompanhe o streaming no dashboard **Acompanhamento do streaming**, em [http://localhost:8088/superset/dashboard/streaming/](http://localhost:8088/superset/dashboard/streaming/). Ele lê o dado bruto da bronze, onde um problema aparece primeiro, e se atualiza a cada 10 segundos:

   | Gráfico | O que mostra | Sinal de problema |
   |---|---|---|
   | Segundos desde o último evento | Há quanto tempo chegou o evento mais recente | O número só cresce: nada está chegando. |
   | Eventos duplicados do app (%) | Reenvios do app depois de falhas de rede | Bem acima de 5%: o app está reenviando mais que o normal. |
   | Eventos por minuto | Volume de cada tópico | Uma queda brusca: produtor ou job parado. |
   | Latência até a bronze | Tempo entre o evento acontecer e ser gravado | Latência crescendo: o job não está dando conta. |
   | Eventos por partição do Kafka | Distribuição entre as 3 partições de cada tópico | Uma partição muito maior que as outras: chave mal distribuída. |
   | Tipos de evento do app | Buscas, visualizações, carrinho, checkout, avaliações | Um tipo some ou dispara: mudança no app ou no comportamento. |

   Repare na latência dos dois tópicos: o caixa grava cada venda na hora, e a latência fica perto do intervalo do job, 10 segundos. O app guarda os eventos da sessão e envia tudo ao final, então os primeiros eventos de uma sessão chegam com minutos de atraso. É o comportamento real de muitos apps, que economizam bateria e rede.
5. Simule uma falha: pare o job de streaming e observe o dashboard por cerca de um minuto.
   ```bash
   docker compose stop spark_streaming
   ```
   O "segundos desde o último evento" começa a crescer, e os eventos por minuto caem a zero. Os produtores continuam publicando no Kafka: os eventos esperam no tópico. Suba o job de novo:
   ```bash
   docker compose --profile streaming up -d spark_streaming
   ```
   O job retoma do ponto onde parou, sem perder nem reprocessar eventos, porque o progresso fica no *checkpoint*, em `s3a://bronze/_checkpoints/`. No dashboard, o último evento volta a poucos segundos, e a latência sobe por um momento: são os eventos que esperaram no Kafka enquanto o job estava parado.

Deixe a camada rodando: o dbt usa as tabelas de streaming para construir a gold. Depois do exercício 5, se a memória apertar, pare só os serviços dela com `docker compose stop kafka kafka-ui pos_producer app_producer spark_streaming`. As tabelas continuam na bronze.

### 5. Orquestração com Airflow: lote e streaming juntos

Com os eventos do caixa e do app na bronze, o dbt já consegue construir o projeto inteiro. Desta vez, quem roda o dbt é o Airflow. Até aqui, você disparou a ingestão à mão e rodou o dbt pela linha de comando, o que serve para testar. Em produção, o Airflow encadeia as etapas, respeita a ordem entre elas, tenta de novo quando uma tarefa falha e guarda o histórico.

O pipeline em lote é dividido em três DAGs, uma por etapa, no arquivo `volumes/airflow/dags/sales_lakehouse_dag.py`:

```mermaid
flowchart TB
    subgraph INGEST["DAG ingest_sales_db"]
        direction LR
        I1["ingest_sales_db<br/>Spark (DockerOperator)"]
    end
    subgraph SILVER["DAG dbt_silver"]
        direction LR
        S1["dbt_snapshot"] --> S2["dbt_run_silver"] --> S3["dbt_test_silver"]
    end
    subgraph GOLD["DAG dbt_gold"]
        direction LR
        G1["dbt_run_gold"] --> G2["dbt_test_gold"]
    end

    D1[("dataset<br/>bronze.sales_db")]
    D2[("dataset<br/>silver.retail")]
    D3[("dataset<br/>gold.marts")]

    INGEST -- atualiza --> D1
    D1 -. inicia .-> SILVER
    SILVER -- atualiza --> D2
    D2 -. inicia .-> GOLD
    GOLD -- atualiza --> D3
```

Uma DAG não chama a outra. Cada uma declara o **dataset** que produz e o dataset de que depende. Quando a etapa de cima atualiza o dataset, o Airflow inicia a a próxima DAG sozinho É o agendamento orientado a dados: a etapa roda quando o dado de que ela precisa muda, não num horário fixo. No Airflow 3, os datasets se chamam *assets*; a ideia é a mesma.

| DAG | Tarefas | Roda quando | Atualiza |
|---|---|---|---|
| `ingest_sales_db` | `ingest_sales_db` | Alguém dispara | `bronze.sales_db` |
| `dbt_silver` | `dbt_snapshot`, `dbt_run_silver`, `dbt_test_silver` | `bronze.sales_db` muda | `silver.retail` |
| `dbt_gold` | `dbt_run_gold`, `dbt_test_gold` | `silver.retail` muda | `gold.marts` |

1. No Airflow ([http://localhost:8089](http://localhost:8089)), abra o menu `Datasets` e veja o grafo: cada dataset liga a DAG que o produz à DAG que o consome.
2. Ative as DAGs `dbt_silver` e `dbt_gold`. Elas nascem pausadas porque a gold depende das tabelas de streaming, que só existem a partir do exercício 4.
3. Dispare a `ingest_sales_db` com o botão `Trigger DAG`. Quando a ingestão termina, a `dbt_silver` começa sozinha; quando os testes da silver passam, a `dbt_gold` começa. Acompanhe as três na tela inicial do Airflow e abra o log de `dbt_run_gold` para ver os modelos sendo construídos.
4. Repare em `ingest_sales_db`. É um `DockerOperator`: o Airflow não processa o dado, ele pede ao Docker um container da imagem do Spark em lote e espera o fim. O Spark roda fora do Airflow, como rodaria num cluster. O Airflow chega ao Docker pelo `docker-proxy`, que libera só as chamadas de criar, iniciar e remover containers.
5. Repare nos `default_args` das DAGs: se uma tarefa falha, o Airflow tenta de novo uma vez, 30 segundos depois (`retries` e `retry_delay`). Uma falha passageira, como uma queda de rede, costuma se resolver nesse tempo.
6. Quando a `dbt_gold` terminar, explore pelo SQL Lab o que esta etapa acrescentou. São quatro peças, da silver até o que o dashboard consome.

   **a) A silver do streaming tira as duplicatas.** No exercício 4, você viu que o app reenvia cerca de 5% dos eventos depois de uma falha de rede. A bronze guarda as duas cópias, porque é o registro do que chegou. Os modelos `stg_app_events` e `stg_pos_transactions` ficam só com a primeira cópia de cada evento, pela ordem do offset no Kafka (`row_number()`). Compare:
   ```sql
   SELECT
       (SELECT count(*) FROM bronze.streaming.app_events) AS bronze,
       (SELECT count(*) FROM silver.retail.stg_app_events) AS silver;
   ```
   A diferença são as duplicatas. Sem essa limpeza, as sessões e as visualizações do app sairiam infladas.

   **b) A `fct_sales` junta lote e streaming numa tabela só.** Cada linha é um item vendido, em qualquer canal: as vendas online (`app` e `web`) vêm do lote do `sales_db`; as da loja física (`store`), do streaming do caixa. Veja a divisão por canal:
   ```sql
   SELECT channel, count(*) AS itens, sum(net_amount) AS receita
   FROM gold.marts.fct_sales
   WHERE NOT is_canceled
   GROUP BY channel
   ORDER BY receita DESC;
   ```
   Cada venda aponta para a versão do cliente válida no momento da compra (`customer_sk`), pela `dim_customer` do exercício 3. Uma venda de antes da mudança de nível do `C-4821` continua ligada ao nível antigo.

   **c) A `customer_quarter_activity` prepara a métrica.** Ela tem uma linha por cliente ativo em cada fechamento de trimestre: quantos pedidos ele fez nos 90 dias até o fechamento (`orders_90d`), se recomprou (`repurchased`, 2 pedidos ou mais) e se teve uma entrega atrasada no período (`had_late_delivery`).
   ```sql
   SELECT year_quarter, count(*) AS clientes_ativos, count_if(repurchased) AS recompraram
   FROM gold.marts.customer_quarter_activity
   GROUP BY year_quarter
   ORDER BY year_quarter;
   ```

   **d) Os data products são o que o BI consome.** Ficam em `models/gold/data_products/` e não são só tabelas: cada um tem dono, descrição e regra escritos em `_data_products.yml`. Abra o arquivo e veja a `repurchase_90d`:
   - **Dono** (`meta.owner`): a área que responde pela métrica, aqui o Marketing.
   - **Definição única:** a regra da recompra está escrita uma vez, no modelo e na descrição. Qualquer ferramenta que leia a tabela usa o mesmo número.
   - **Contrato** (`contract: enforced: true`): o nome e o tipo de cada coluna são fixos. Se alguém mudar o modelo e quebrar uma coluna, o dbt falha antes de publicar, e o dashboard não quebra.

   A própria descrição avisa como somar: para juntar regiões ou níveis, some os clientes e divida; não tire a média das taxas. Veja a recompra por trimestre:
   ```sql
   SELECT
       year_quarter,
       sum(active_customers) AS ativos,
       sum(repurchasing_customers) AS recompraram,
       round(sum(repurchasing_customers) * 1.0 / sum(active_customers), 3) AS recompra
   FROM gold.marts.repurchase_90d
   WHERE is_complete
   GROUP BY year_quarter
   ORDER BY year_quarter;
   ```
   O `is_complete` deixa de fora o trimestre em andamento, que ainda não tem todos os dados. Os cinco data products e a pergunta que cada um responde:

   | Data product | Pergunta que responde |
   |---|---|
   | `repurchase_90d` | Quanto é a recompra, por trimestre, região e nível de fidelidade? |
   | `repurchase_by_delivery` | Quem recebeu com atraso volta a comprar no trimestre seguinte? |
   | `delivery_performance` | Qual a taxa de atraso por trimestre, região e transportadora? |
   | `sales_by_channel` | Quanto cada canal (app, web, loja) vende por dia? |
   | `churn_risk` | Quais clientes estão em risco de não voltar, e por quê? |

   No exercício 6, o dashboard do Superset lê esses data products para investigar a queda da recompra.

Quem atualiza o dataset de cada camada é a tarefa de **teste**. Se um teste da silver falha, o dataset `silver.retail` não muda, a `dbt_gold` não roda, e o dashboard continua mostrando o dado da execução anterior, em vez de um dado errado.

No lab, a ingestão é disparada à mão para você controlar cada exercício. Em produção, ela teria um agendamento, por exemplo a cada 15 minutos, e o resto da cadeia seguiria sozinho.

### 6. Investigar no Superset

Agora o pipeline está completo, e é hora de responder à pergunta do lab: **a recompra caiu; por quê, e quem a empresa deve chamar de volta?** A investigação segue o caminho de qualquer análise de causa: confirmar o sintoma, localizar onde ele acontece, levantar uma hipótese, testar a hipótese e só então agir.

O dashboard **Recompra do varejo** já vem pronto. Ele é importado de `configs/superset/dashboards/recompra/` quando o Superset sobe, e lê só os data products da gold pela conexão `Lakehouse`. Nenhum gráfico lê tabela da silver ou da bronze: o BI consome o que tem dono e definição.

Abra [http://localhost:8088/superset/dashboard/recompra/](http://localhost:8088/superset/dashboard/recompra/). Se os gráficos aparecerem vazios, confira se a `dbt_gold` terminou no exercício 5. Para cada passo abaixo, anote a sua resposta antes de seguir; as respostas esperadas ficam no fim do exercício.

1. **Confirme o sintoma.** No número **Recompra em 90 dias (último trimestre fechado)**, compare o trimestre fechado mais recente com o anterior.
   - Pergunta: a recompra caiu mesmo? Quantos pontos?
   - Por que começar aqui: antes de procurar uma causa, confirme que o problema existe e qual é o tamanho dele. Uma variação pequena pode ser ruído.
2. **Localize onde caiu.** No gráfico **Recompra em 90 dias por região**, veja a recompra de cada região ao longo dos trimestres.
   - Pergunta: a queda é geral ou se concentra em algumas regiões? Quais?
   - Cuidado: isso mostra **onde** a recompra caiu, não **por quê**. Uma região é um lugar, não uma causa. Algo que acontece nessa região é que explica a queda.
3. **Levante uma hipótese.** O que mudou na experiência dos clientes dessas regiões? Uma candidata é a entrega: quem recebe com atraso pode não voltar. No gráfico **Taxa de atraso por transportadora**, veja como a taxa de atraso de cada transportadora evolui.
   - Pergunta: alguma transportadora piorou? A partir de quando? Ela atende as regiões do passo 2?
4. **Teste a hipótese.** No gráfico **Voltaram a comprar no trimestre seguinte**, compare quem recebeu entregas de 2026-Q2 no prazo com quem recebeu com atraso.
   - Pergunta: quem recebeu com atraso volta a comprar menos?

   O gráfico junta todas as regiões. Para separar o efeito do atraso do efeito da região, compare clientes **da mesma região** com e sem atraso. Abra o SQL Lab (`SQL` > `SQL Lab`, database `Lakehouse`) e rode:
   ```sql
   SELECT
       region,
       delivery_experience,
       SUM(customers_delivered) AS customers,
       ROUND(SUM(returned_next_quarter) * 1.0 / SUM(customers_delivered), 3) AS return_rate
   FROM gold.marts.repurchase_by_delivery
   WHERE delivery_quarter = '2026-Q2'
   GROUP BY region, delivery_experience
   ORDER BY region, delivery_experience;
   ```
   Como ler: para cada região, compare a linha `late` com a `on_time`. Se o atraso é a causa, a taxa de retorno de quem recebeu com atraso é menor **em todas as regiões**, inclusive nas que não caíram. Nesse caso, as regiões do passo 2 caíram porque concentraram mais atrasos, e não por serem quem são.
5. **Decida a ação.** A causa sugere duas frentes: resolver a origem do atraso e recuperar quem já foi afetado. Para a segunda, o número **Clientes com risco alto de churn** e a tabela **Clientes em risco alto: lista para a campanha** mostram quem chamar. Monte a lista no SQL Lab:
   ```sql
   SELECT customer_code, region, loyalty_tier, days_since_last_order,
          last_delivery_late, app_sessions_30d, worst_rating_30d, churn_score
   FROM gold.marts.churn_risk
   WHERE churn_risk = 'high'
   ORDER BY churn_score DESC, days_since_last_order;
   ```
   O `churn_score` vai de 0 a 1 e soma quatro sinais, cada um com um peso:

   | Sinal | Peso | De onde vem |
   |---|---|---|
   | Sem pedido há mais de 60 dias | 0,35 | Lote (`sales_db`) |
   | Última entrega atrasada | 0,35 | Lote (`sales_db`) |
   | Nenhuma sessão no app nos últimos 30 dias | 0,15 | Streaming (app) |
   | Avaliação ruim no app (nota 1 ou 2) nos últimos 30 dias | 0,15 | Streaming (app) |

   Com 0,65 ou mais, o risco é alto; com 0,35 ou mais, médio. Quem não compra há mais de 180 dias já é considerado perdido (`churned`) e fica fora da campanha: ela mira quem ainda dá para reter. Repare que a decisão usa dado do banco e do app juntos, o motivo de o lab ter as duas ingestões. Uma regra simples e com pesos explícitos também tem uma vantagem: o Marketing consegue explicar por que cada cliente entrou na lista.
6. **Versione o dashboard.** Um dashboard também é código. Para mudar e guardar a mudança no Git: edite no Superset, exporte (`...` > `Download` > `Export to YAML`) e substitua o conteúdo de `configs/superset/dashboards/recompra/` pelo ZIP exportado. Na próxima subida, o Superset importa a versão nova.

<details>
<summary>O que você deve encontrar (abra depois de investigar)</summary>

- A recompra de 2026-Q3 cai cerca de 2,5 pontos em relação ao trimestre anterior. A queda se concentra no Nordeste e no Norte.
- A partir de maio de 2026, a transportadora Rota Norte, que atende essas duas regiões, passa a atrasar cerca de 45% das entregas. As outras transportadoras ficam entre 8% e 11%.
- Em todas as regiões, quem recebeu com atraso volta a comprar muito menos no trimestre seguinte. A região não é a causa; o atraso é.
- Ação: renegociar ou trocar a transportadora e chamar de volta os clientes de risco alto da lista de churn.

</details>

### 7. (Opcional) Manutenção de tabelas Iceberg

Cada escrita numa tabela Iceberg cria um **snapshot** novo e arquivos novos, sem apagar os anteriores. É isso que permite *time travel* e leitura concorrente sem lock. Sem manutenção, os arquivos pequenos e os snapshots antigos se acumulam: a leitura fica mais lenta e o armazenamento cresce.

A tabela `bronze.streaming.app_events` é a melhor para praticar: o streaming grava nela a cada 10 segundos. Os comandos funcionam do mesmo jeito em qualquer tabela Iceberg do lab.

1. Veja no SQL Lab quantos snapshots e arquivos a tabela acumulou:
   ```sql
   SELECT count(*) AS snapshots FROM bronze.streaming."app_events$snapshots";
   ```
   ```sql
   SELECT count(*) AS files, sum(file_size_in_bytes) AS bytes FROM bronze.streaming."app_events$files";
   ```
   Os passos seguintes alteram a tabela. A conexão do Superset só permite leitura, então eles rodam pelo Trino na linha de comando. Repita as duas consultas no fim para ver o efeito.
2. Compacte os arquivos pequenos (resolve a **leitura**):
   ```bash
   docker compose exec -T trino trino --execute "ALTER TABLE bronze.streaming.app_events EXECUTE optimize"
   ```
3. Expire os snapshots antigos (resolve o **metadado** e libera o **armazenamento**):
   ```bash
   docker compose exec -T trino trino --execute "ALTER TABLE bronze.streaming.app_events EXECUTE expire_snapshots(retention_threshold => '0d')"
   ```
   O comando apaga os snapshots mais antigos que o limite e os arquivos que só eles usavam. Depois disso, o *time travel* para essas versões deixa de funcionar.

   Em produção, a retenção fica em dias (por exemplo, `'7d'`) para preservar uma janela de *time travel*. O valor `'0d'` serve só para ver o efeito no lab. O Trino recusa valores abaixo de 7 dias por padrão; os catálogos do lab liberam esse limite com `iceberg.expire-snapshots.min-retention=0d` e `iceberg.remove-orphan-files.min-retention=0d`.
4. Apague os arquivos órfãos (limpa os **restos**):
   ```bash
   docker compose exec -T trino trino --execute "ALTER TABLE bronze.streaming.app_events EXECUTE remove_orphan_files(retention_threshold => '0d')"
   ```
   Um arquivo órfão está na pasta da tabela, mas nenhum metadado o conhece, como o resto de uma escrita que falhou no meio. O `expire_snapshots` não enxerga esses arquivos, porque eles nunca entraram num snapshot.

As três rotinas costumam rodar juntas, uma vez por dia. Uma tarefa de manutenção na DAG do Airflow resolveria isso.

## Recomeçar do zero

Para pausar o lab sem perder dados, pare todas as camadas e, depois, suba de novo só as que você vai usar:

```bash
docker compose --profile batch --profile streaming --profile airflow stop
docker compose start                        # só o núcleo
docker compose --profile streaming start    # núcleo + streaming
```

> [!WARNING]
> `docker compose down` remove os containers, e o lakehouse vai junto: os arquivos do SeaweedFS e o catálogo do Lakekeeper ficam dentro deles. Na próxima subida, dispare de novo a ingestão (exercício 2) com as DAGs `dbt_silver` e `dbt_gold` ativas: o Airflow refaz a silver e a gold em seguida.

Os exercícios também alteram o `sales_db` (o pedido novo do exercício 2 e o nível do cliente `C-4821` no exercício 3), que fica em `volumes/sales/` e sobrevive ao `down`. Para voltar tudo ao estado original:

```bash
docker compose --profile batch --profile streaming --profile airflow down -v
# Linux/Mac
rm -rf volumes/sales/data volumes/sales/.user_scripts_initialized
# Windows (PowerShell)
Remove-Item -Recurse -Force volumes/sales/data, volumes/sales/.user_scripts_initialized
```

Na próxima subida, o PostgreSQL recria o banco a partir de `configs/sales/`.
