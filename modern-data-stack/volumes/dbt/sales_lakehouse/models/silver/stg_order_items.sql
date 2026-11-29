select
    order_id,
    line_number,
    product_id,
    quantity,
    cast(unit_price as decimal(10, 2)) as unit_price,
    cast(discount as decimal(4, 3)) as discount,
    cast(quantity * unit_price * (1 - discount) as decimal(12, 2)) as net_amount
from ({{ latest_version(source('bronze_sales_db', 'order_items'), ['order_id', 'line_number']) }})
