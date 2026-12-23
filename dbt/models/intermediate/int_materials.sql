with coded as (
    select
        s.*,
        mt.code as material_type,
        mg.code as material_group,
        um.code as base_uom,
        co.iso2 as country_of_origin,
        wu.factor as kg_factor,
        {{ parse_decimal('s.raw_gross_weight') }} as gross_number,
        {{ parse_decimal('s.raw_net_weight') }} as net_number
    from {{ ref('stg_materials') }} s
    {%- for alias, domain in [('mt', 'material_type'), ('mg', 'material_group'), ('um', 'base_uom'), ('wu', 'weight_unit')] %}
    left join {{ ref('int_code_aliases') }} {{ alias }}
        on {{ alias }}.domain = '{{ 'uom' if domain == 'base_uom' else domain }}'
        and {{ alias }}.alias_key = {{ alias_key('s.raw_' ~ domain) }}
    {%- endfor %}
    left join {{ ref('int_country_aliases') }} co on co.alias_key = {{ alias_key('s.raw_country_of_origin') }}
)
select
    * exclude (gross_number, net_number),
    -- All weights in kg; zero means "not maintained" in SAP.
    cast(case when gross_number > 0 then gross_number * kg_factor end as decimal(18, 3)) as gross_weight_kg,
    cast(case when net_number > 0 then net_number * kg_factor end as decimal(18, 3)) as net_weight_kg,
    raw_gross_weight is not null and coalesce(gross_number, -1) < 0 as is_bad_gross_weight,
    raw_net_weight is not null and coalesce(net_number, -1) < 0 as is_bad_net_weight,
    coalesce(gross_number, 0) > 0 or coalesce(net_number, 0) > 0 as has_weight,
    material_number is not null
        and count(*) over (partition by material_number, batch_id) > 1 as is_repeated_in_file
from coded
