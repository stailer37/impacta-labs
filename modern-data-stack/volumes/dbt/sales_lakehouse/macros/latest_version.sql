{#
  A bronze do sales_db só recebe append: cada mudança na origem é uma linha a mais. Esta macro
  reconstrói o estado atual da tabela transacional: para cada chave, fica a versão com o maior
  updated_at; em caso de empate (ou sem updated_at, como em stores), a da carga mais recente.
#}
{% macro latest_version(relation, keys) %}
    select *
    from (
        select
            r.*,
            row_number() over (
                partition by {{ keys | join(', ') }}
                order by r.updated_at desc nulls last, r._ingested_at desc
            ) as _version_rank
        from {{ relation }} r
    )
    where _version_rank = 1
{% endmacro %}
