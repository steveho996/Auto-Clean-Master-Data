-- A spelling that maps to two codes would duplicate records in the joins.
select domain, alias_key from {{ ref('int_code_aliases') }} group by all having count(*) > 1
