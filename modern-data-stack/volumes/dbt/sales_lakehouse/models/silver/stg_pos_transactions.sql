-- Itens vendidos no caixa. Uma mesma mensagem lida duas vezes do Kafka teria o mesmo
-- transaction_id e product_id: fica só a primeira, pela ordem do offset.
with ranked as (
    select
        *,
        row_number() over (partition by transaction_id, product_id order by kafka_offset) as copy_number
    from {{ source('bronze_streaming', 'pos_transactions') }}
)
select
    transaction_id || '-' || cast(product_id as varchar) as pos_line_id,
    transaction_id,
    event_timestamp as sold_at,
    store_id,
    register_id,
    employee_id,
    customer_id,
    product_id,
    quantity,
    cast(unit_price as decimal(10, 2)) as unit_price,
    cast(discount as decimal(4, 3)) as discount,
    cast(quantity * unit_price * (1 - discount) as decimal(12, 2)) as net_amount,
    payment_method
from ranked
where copy_number = 1
