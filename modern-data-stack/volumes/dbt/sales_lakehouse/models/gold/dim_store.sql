select store_id, store_name, city, state, region, opened_at
from {{ ref('stg_stores') }}
