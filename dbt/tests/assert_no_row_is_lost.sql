-- Every received row is clean, rejected or superseded.
select * from {{ ref('run_summary') }} where received <> clean + rejected + superseded
