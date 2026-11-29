select employee_id, first_name || ' ' || last_name as employee_name, role, store_id, hire_date
from ({{ latest_version(source('bronze_sales_db', 'employees'), ['employee_id']) }})
