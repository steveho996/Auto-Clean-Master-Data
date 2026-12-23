-- Open issues only: those of superseded rows have been replaced.
{% for e in ['materials', 'vendors', 'customers'] %}
select i.entity, i.record_key, i.severity, i.field, i.rule, i.raw_value, s.status as record_status, i.source_file, i.row_number
from {{ ref('int_' ~ e ~ '_issues') }} i
join {{ ref('int_' ~ e ~ '_status') }} s using (record_id)
where s.status <> 'superseded'
{% if not loop.last %}union all{% endif %}
{% endfor %}
