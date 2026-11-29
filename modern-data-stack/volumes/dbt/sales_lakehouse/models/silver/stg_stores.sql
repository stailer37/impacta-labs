select store_id, store_name, city, state, region, opened_at
from ({{ latest_version(source('bronze_sales_db', 'stores'), ['store_id']) }})
