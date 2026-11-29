-- Estado atual do cliente. O histórico do loyalty_tier fica no snapshot customers_snapshot.
select customer_id, customer_code, customer_name, email, loyalty_tier, city, state, region, created_at, updated_at
from ({{ latest_version(source('bronze_sales_db', 'customers'), ['customer_id']) }})
