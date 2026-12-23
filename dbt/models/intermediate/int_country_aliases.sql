with spellings as (
    select iso2, unnest([iso2, iso3, name] || string_split(coalesce(aliases, ''), '|')) as spelling
    from {{ ref('ref_countries') }}
)
select distinct {{ alias_key('spelling') }} as alias_key, iso2
from spellings
where {{ alias_key('spelling') }} <> ''
