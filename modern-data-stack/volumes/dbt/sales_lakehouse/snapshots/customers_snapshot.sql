{#
  SCD tipo 2 do cliente. O CRM sobrescreve o loyalty_tier quando o cliente muda de nível;
  a cada execução, o snapshot compara o updated_at e, se mudou, fecha a versão antiga
  (dbt_valid_to) e abre uma nova. O histórico passa a existir só no lakehouse.
#}
{% snapshot customers_snapshot %}
{{ config(unique_key='customer_id', strategy='timestamp', updated_at='updated_at') }}

-- A bronze guarda todas as versões que chegaram; o snapshot compara só a mais recente de cada cliente.
select customer_id, customer_code, customer_name, loyalty_tier, city, state, region, created_at, updated_at
from ({{ latest_version(source('bronze_sales_db', 'customers'), ['customer_id']) }})

{% endsnapshot %}
