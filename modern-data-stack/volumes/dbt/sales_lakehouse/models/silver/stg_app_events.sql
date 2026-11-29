-- Cliques do app sem as duplicatas. Numa falha de rede o app reenvia o evento com o mesmo
-- event_id; a bronze guarda as duas cópias (é o registro do que chegou) e aqui fica só a
-- primeira, pela ordem do offset no Kafka. Sem isso, sessões e visualizações ficam infladas.
with ranked as (
    select
        *,
        row_number() over (partition by event_id order by kafka_offset) as copy_number
    from {{ source('bronze_streaming', 'app_events') }}
)
select
    event_id,
    event_type,
    event_timestamp,
    session_id,
    customer_id,
    device,
    app_version,
    product_id,
    search_term,
    rating,
    comment
from ranked
where copy_number = 1
