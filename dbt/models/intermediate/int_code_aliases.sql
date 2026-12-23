-- Every accepted spelling of every code: the code itself, its name, its aliases.
with spellings as (
    select domain, code, factor, unnest([code, name] || string_split(coalesce(aliases, ''), '|')) as spelling
    from {{ ref('ref_codes') }}
)
select distinct domain, {{ alias_key('spelling') }} as alias_key, code, factor
from spellings
where {{ alias_key('spelling') }} <> ''
