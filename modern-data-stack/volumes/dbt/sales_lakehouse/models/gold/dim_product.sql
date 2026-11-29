select product_id, sku, product_name, category, unit_price, active
from {{ ref('stg_products') }}
