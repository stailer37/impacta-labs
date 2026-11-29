select
    order_id,
    customer_id,
    channel,
    order_date as order_ts,
    cast(order_date as date) as order_date,
    status,
    status = 'canceled' as is_canceled,
    updated_at
from ({{ latest_version(source('bronze_sales_db', 'orders'), ['order_id']) }})
