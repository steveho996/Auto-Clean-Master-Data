-- Different keys that look like the same thing. For a person to decide: nothing is merged.
with materials as (
    select
        material_number as record_key, description as label,
        {{ alias_key('manufacturer') }} as maker,
        {{ alias_key('manufacturer_part_number') }} as part_number,
        -- Word order, punctuation and "CC 300" / "CC300" do not matter.
        array_to_string(list_sort(regexp_extract_all(strip_accents(description), '[A-Z]+|[0-9]+')), ' ') as words
    from {{ ref('clean_materials') }}
),
partners as (
    {% for e, key in [('vendors', 'vendor_number'), ('customers', 'customer_number')] %}
    select '{{ e }}' as entity, {{ key }} as record_key, name as label, country, tax_id,
        -- Company name without its legal form.
        trim(regexp_replace(
            regexp_replace(upper(strip_accents(name)), '[^A-Z0-9 ]', '', 'g'),
            '\b(OYJ|OY|AB|AS|ASA|APS|GMBH|AG|KG|LTD|LIMITED|LLC|INC|CORP|CO|PLC|SA|SPA|SRL|BV|NV|PTY|LTDA|SAC)\b', '', 'g')) as core_name
    from {{ ref('clean_' ~ e) }}
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
),
pairs as (
    select 'materials' as entity, a.record_key as key_a, a.label as label_a, b.record_key as key_b, b.label as label_b,
        'same manufacturer part number' as reason
    from materials a join materials b
        on a.maker = b.maker and a.part_number = b.part_number and a.record_key < b.record_key
    where a.maker <> '' and a.part_number <> ''
    union all
    select 'materials', a.record_key, a.label, b.record_key, b.label, 'same words in description'
    from materials a join materials b on a.words = b.words and a.record_key < b.record_key
    where a.words <> ''
    union all
    select a.entity, a.record_key, a.label, b.record_key, b.label, 'same tax ID'
    from partners a join partners b
        on a.entity = b.entity and a.country = b.country and a.tax_id = b.tax_id and a.record_key < b.record_key
    union all
    select a.entity, a.record_key, a.label, b.record_key, b.label, 'similar name in same country'
    from partners a join partners b
        on a.entity = b.entity and a.country = b.country and a.record_key < b.record_key
    where a.core_name <> '' and b.core_name <> ''
        and jaro_winkler_similarity(a.core_name, b.core_name) >= {{ var('name_similarity') }}
)
select entity, key_a, label_a, key_b, label_b, string_agg(reason, ', ' order by reason) as reasons
from pairs
group by all
