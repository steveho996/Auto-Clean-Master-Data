{# One row per broken rule. Each rule: [field, rule, severity, condition, raw column]. #}
{% macro find_issues(entity, model, key, rules) %}
{%- for r in rules %}
select '{{ entity }}' as entity, record_id, source_file, row_number, {{ key }} as record_key,
    '{{ r[0] }}' as field, '{{ r[1] }}' as rule, '{{ r[2] }}' as severity,
    cast({{ r[4] }} as varchar) as raw_value
from {{ ref(model) }}
where {{ r[3] }}
{% if not loop.last %}union all{% endif %}
{%- endfor %}
{% endmacro %}

{# Every received row gets exactly one status:
   clean      - latest valid version of its key
   rejected   - has an error and nothing newer was received for its key
   superseded - replaced by a newer row. An invalid row never replaces a valid one. #}
{% macro assign_status(model, issues, key) %}
with checked as (
    select m.*, e.reasons, e.record_id is not null as has_error
    from {{ ref(model) }} m
    left join (
        select record_id, string_agg(rule, ', ' order by rule) as reasons
        from {{ ref(issues) }} where severity = 'error' group by record_id
    ) e using (record_id)
),
ranked as (
    select *,
        count(*) over later as newer,
        count(*) filter (where not has_error) over later as newer_valid
    from checked
    window later as (
        partition by {{ key }} order by batch_id, row_number
        rows between 1 following and unbounded following)
)
select * exclude (has_error, newer, newer_valid),
    case
        when {{ key }} is null then 'rejected'
        when has_error then case when newer > 0 then 'superseded' else 'rejected' end
        when newer_valid > 0 then 'superseded'
        else 'clean'
    end as status
from ranked
{% endmacro %}

{# The row as received, so that it can be corrected and sent again. #}
{% macro rejected_rows(entity, status_model) %}
select s.source_file, s.row_number, s.reasons, r.* exclude (batch_id, row_number)
from {{ ref(status_model) }} s
join {{ source('raw', entity) }} r using (batch_id, row_number)
where s.status = 'rejected'
{% endmacro %}
