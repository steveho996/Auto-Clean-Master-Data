{# Vendors and customers share these fields and rules. #}

{% macro stage_partner(entity, key, extra=[]) %}
select
    r.batch_id || '-' || r.row_number as record_id,
    r.batch_id,
    r.row_number,
    f.file_name as source_file,
    f.loaded_at,
    r.{{ key }} as raw_key,
    {{ clean_key('r.' ~ key) }} as {{ key }},
    {{ clean_text('r.name') }} as name,
    {{ clean_text('r.street') }} as street,
    upper({{ clean_text('r.postal_code') }}) as postal_code,
    {{ clean_text('r.city') }} as city,
    {{ clean_text('r.country', na_is_null=false) }} as raw_country,
    {{ clean_text('r.tax_id') }} as raw_tax_id,
    {{ clean_text('r.email') }} as raw_email,
    {{ clean_text('r.phone') }} as raw_phone,
    {{ clean_text('r.payment_terms') }} as raw_payment_terms,
    {{ clean_text('r.currency') }} as raw_currency
    {%- for c in extra %},
    {{ clean_text('r.' ~ c) }} as raw_{{ c }}
    {%- endfor %}
from {{ source('raw', entity) }} r
join {{ source('raw', 'ingested_files') }} f using (batch_id)
{% endmacro %}

{% macro standardise_partner(stg, key, extra=[]) %}
with coded as (
    select
        s.*,
        co.iso2 as country,
        co.dial_code,
        co.tax_id_prefix,
        co.tax_id_regex,
        {{ alias_key('s.raw_tax_id') }} as tax_key,
        pt.code as payment_terms,
        cu.code as currency
        {%- for c in extra %},
        x{{ loop.index }}.code as {{ c }}
        {%- endfor %}
    from {{ ref(stg) }} s
    left join {{ ref('int_country_aliases') }} ca on ca.alias_key = {{ alias_key('s.raw_country') }}
    left join {{ ref('ref_countries') }} co on co.iso2 = ca.iso2
    left join {{ ref('int_code_aliases') }} pt
        on pt.domain = 'payment_terms' and pt.alias_key = {{ alias_key('s.raw_payment_terms') }}
    left join {{ ref('int_code_aliases') }} cu
        on cu.domain = 'currency' and cu.alias_key = {{ alias_key('s.raw_currency') }}
    {%- for c in extra %}
    left join {{ ref('int_code_aliases') }} x{{ loop.index }}
        on x{{ loop.index }}.domain = '{{ c }}' and x{{ loop.index }}.alias_key = {{ alias_key('s.raw_' ~ c) }}
    {%- endfor %}
),
prefixed as (
    select *,
        case when coalesce(tax_id_prefix, '') <> '' and not starts_with(tax_key, tax_id_prefix)
            then tax_id_prefix || tax_key else tax_key end as full_tax_id
    from coded
)
select
    * exclude (dial_code, tax_id_prefix, tax_id_regex, tax_key, full_tax_id),
    -- Countries without a pattern keep the value as given.
    case
        when coalesce(tax_id_regex, '') = '' then upper(raw_tax_id)
        when regexp_matches(full_tax_id, tax_id_regex) then full_tax_id
    end as tax_id,
    case when regexp_full_match(lower(raw_email), '[a-z0-9._%+''-]+@([a-z0-9-]+\.)+[a-z]{2,}')
        then lower(raw_email) end as email,
    {{ parse_phone('raw_phone', 'dial_code', "coalesce(country, '')") }} as phone,
    {{ key }} is not null
        and count(*) over (partition by {{ key }}, batch_id) > 1 as is_repeated_in_file
from prefixed
{% endmacro %}

{% macro partner_rules(key, extra=[]) %}
    {%- set rules = [
        [key, 'missing_key', 'error', key ~ ' is null', 'raw_key'],
        ['name', 'missing_name', 'error', 'name is null', 'name'],
        ['country', 'missing_country', 'error', 'raw_country is null', 'raw_country'],
        ['country', 'unknown_country', 'error', 'raw_country is not null and country is null', 'raw_country'],
        [key, 'repeated_key_in_file', 'warning', 'is_repeated_in_file', 'raw_key'],
        ['tax_id', 'invalid_tax_id', 'warning', 'raw_tax_id is not null and tax_id is null', 'raw_tax_id'],
        ['email', 'invalid_email', 'warning', 'raw_email is not null and email is null', 'raw_email'],
        ['phone', 'invalid_phone', 'warning', 'raw_phone is not null and phone is null', 'raw_phone'],
        ['payment_terms', 'unknown_payment_terms', 'warning', 'raw_payment_terms is not null and payment_terms is null', 'raw_payment_terms'],
        ['currency', 'unknown_currency', 'warning', 'raw_currency is not null and currency is null', 'raw_currency'],
    ] -%}
    {%- for c in extra -%}
        {%- do rules.append([c, 'unknown_' ~ c, 'warning', 'raw_' ~ c ~ ' is not null and ' ~ c ~ ' is null', 'raw_' ~ c]) -%}
    {%- endfor -%}
    {{ return(rules) }}
{% endmacro %}
