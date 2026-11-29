select product_id, sku, product_name, category, cast(unit_price as decimal(10, 2)) as unit_price, active
from ({{ latest_version(source('bronze_sales_db', 'products'), ['product_id']) }})
