{% for e in ['materials', 'vendors', 'customers'] %}
select
    '{{ e }}' as entity,
    (select count(*) from {{ source('raw', e) }}) as received,
    (select count(*) from {{ ref('clean_' ~ e) }}) as clean,
    (select count(*) from {{ ref('rejected_' ~ e) }}) as rejected,
    (select count(*) from {{ ref('int_' ~ e ~ '_status') }} where status = 'superseded') as superseded,
    (select count(*) from {{ ref('data_quality_issues') }} where entity = '{{ e }}' and severity = 'warning') as warnings
{% if not loop.last %}union all{% endif %}
{% endfor %}
