{%- set one_sign_three_digits = "'[1-9][0-9]{0,2}[,.][0-9]{3}'" -%}
{{ find_issues('materials', 'int_materials', 'material_number', [
    ['material_number', 'missing_key', 'error', 'material_number is null', 'raw_key'],
    ['description', 'missing_description', 'error', 'description is null', 'description'],
    ['base_uom', 'missing_uom', 'error', 'raw_base_uom is null', 'raw_base_uom'],
    ['base_uom', 'unknown_uom', 'error', 'raw_base_uom is not null and base_uom is null', 'raw_base_uom'],
    ['net_weight', 'net_exceeds_gross', 'error', 'net_weight_kg > gross_weight_kg', 'raw_net_weight'],
    ['material_number', 'repeated_key_in_file', 'warning', 'is_repeated_in_file', 'raw_key'],
    ['description', 'description_over_40_chars', 'warning', 'length(description) > 40', 'description'],
    ['material_type', 'unknown_material_type', 'warning', 'raw_material_type is not null and material_type is null', 'raw_material_type'],
    ['material_group', 'unknown_material_group', 'warning', 'raw_material_group is not null and material_group is null', 'raw_material_group'],
    ['gross_weight', 'invalid_weight', 'warning', 'is_bad_gross_weight', 'raw_gross_weight'],
    ['net_weight', 'invalid_weight', 'warning', 'is_bad_net_weight', 'raw_net_weight'],
    ['gross_weight', 'ambiguous_decimal', 'warning', 'regexp_full_match(raw_gross_weight, ' ~ one_sign_three_digits ~ ')', 'raw_gross_weight'],
    ['net_weight', 'ambiguous_decimal', 'warning', 'regexp_full_match(raw_net_weight, ' ~ one_sign_three_digits ~ ')', 'raw_net_weight'],
    ['weight_unit', 'missing_or_unknown_weight_unit', 'warning', 'has_weight and kg_factor is null', 'raw_weight_unit'],
    ['country_of_origin', 'unknown_country', 'warning', 'raw_country_of_origin is not null and country_of_origin is null', 'raw_country_of_origin'],
]) }}
