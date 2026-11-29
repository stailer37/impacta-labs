-- Dimensão de cliente com histórico (SCD tipo 2): uma linha por versão do cliente.
-- Cada venda aponta para a versão válida na data da venda. Assim, a recompra por
-- loyalty_tier do ano passado usa o nível que o cliente tinha no ano passado.
with versions as (
    select
        *,
        row_number() over (partition by customer_id order by dbt_valid_from) as version
    from {{ ref('customers_snapshot') }}
)
select
    to_hex(md5(to_utf8(cast(customer_id as varchar) || '|' || cast(version as varchar)))) as customer_sk,
    customer_id,
    customer_code,
    customer_name,
    loyalty_tier,
    city,
    state,
    region,
    version,
    -- A primeira versão vale desde o cadastro: o snapshot só começou a registrar depois.
    case when version = 1 then cast(created_at as timestamp(6) with time zone)
         else cast(dbt_valid_from as timestamp(6) with time zone) end as valid_from,
    coalesce(cast(dbt_valid_to as timestamp(6) with time zone),
             timestamp '9999-12-31 00:00:00.000000 UTC') as valid_to,
    dbt_valid_to is null as is_current
from versions
