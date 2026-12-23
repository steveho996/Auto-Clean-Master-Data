select
    r.batch_id || '-' || r.row_number as record_id,
    r.batch_id,
    r.row_number,
    f.file_name as source_file,
    f.loaded_at,
    r.material_number as raw_key,
    {{ clean_key('r.material_number') }} as material_number,
    upper({{ clean_text('r.description') }}) as description,
    {{ clean_text('r.material_type') }} as raw_material_type,
    {{ clean_text('r.material_group') }} as raw_material_group,
    {{ clean_text('r.base_uom') }} as raw_base_uom,
    {{ clean_text('r.gross_weight') }} as raw_gross_weight,
    {{ clean_text('r.net_weight') }} as raw_net_weight,
    {{ clean_text('r.weight_unit') }} as raw_weight_unit,
    {{ clean_text('r.manufacturer') }} as manufacturer,
    upper({{ clean_text('r.manufacturer_part_number') }}) as manufacturer_part_number,
    {{ clean_text('r.country_of_origin', na_is_null=false) }} as raw_country_of_origin
from {{ source('raw', 'materials') }} r
join {{ source('raw', 'ingested_files') }} f using (batch_id)
