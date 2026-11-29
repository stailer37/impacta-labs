-- Fato de vendas omnichannel. Grão: um item vendido, em qualquer canal.
-- Online (app e web) vem do lote do sales_db; loja física vem do streaming do PDV.
-- O cliente aponta para a versão da dim_customer válida no momento da venda.
with online as (
    select
        'O-' || cast(o.order_id as varchar) || '-' || cast(i.line_number as varchar) as sales_line_id,
        'O-' || cast(o.order_id as varchar) as order_key,
        o.channel,
        o.order_ts,
        o.status as order_status,
        o.customer_id,
        cast(null as varchar) as store_id,
        i.product_id,
        i.quantity,
        i.unit_price,
        i.discount,
        i.net_amount
    from {{ ref('stg_orders') }} o
    join {{ ref('stg_order_items') }} i on i.order_id = o.order_id
),

store as (
    select
        'T-' || pos_line_id as sales_line_id,
        'T-' || transaction_id as order_key,
        'store' as channel,
        sold_at as order_ts,
        'completed' as order_status,
        customer_id,
        store_id,
        product_id,
        quantity,
        unit_price,
        discount,
        net_amount
    from {{ ref('stg_pos_transactions') }}
),

sales as (
    select * from online
    union all
    select * from store
)

select
    s.sales_line_id,
    s.order_key,
    s.channel,
    s.order_ts,
    cast(s.order_ts as date) as order_date,
    s.order_status,
    s.order_status = 'canceled' as is_canceled,
    s.customer_id,
    c.customer_sk,
    s.store_id,
    s.product_id,
    s.quantity,
    s.unit_price,
    s.discount,
    s.net_amount
from sales s
left join {{ ref('dim_customer') }} c
    on c.customer_id = s.customer_id
   and s.order_ts >= c.valid_from
   and s.order_ts < c.valid_to
