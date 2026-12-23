select
    material_number, description, material_type, material_group, base_uom,
    gross_weight_kg, net_weight_kg, manufacturer, manufacturer_part_number,
    country_of_origin, source_file, loaded_at
from {{ ref('int_materials_status') }}
where status = 'clean'
