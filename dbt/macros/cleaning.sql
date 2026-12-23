{# Collapse whitespace and turn placeholders into null.
   Country columns pass na_is_null=false: "NA" is the ISO code for Namibia. #}
{% macro clean_text(col, na_is_null=true) -%}
    case
        when upper(trim(regexp_replace({{ col }}, '[\s\x{00A0}]+', ' ', 'g'))) in (
            '', '-', '--', '.', '?', 'N/A', '#N/A', 'NULL', 'NONE', 'NIL', 'TBD', 'TBC', 'UNKNOWN', 'XXX'
            {%- if na_is_null %}, 'NA'{% endif %}
        ) then null
        else trim(regexp_replace({{ col }}, '[\s\x{00A0}]+', ' ', 'g'))
    end
{%- endmacro %}

{# SAP pads numeric keys with zeros and Excel removes them: 0000100234 = 100234. #}
{% macro clean_key(col) -%}
    nullif(
        case
            when regexp_full_match(replace({{ clean_text(col) }}, ' ', ''), '[0-9]+')
                then ltrim(replace({{ clean_text(col) }}, ' ', ''), '0')
            else upper(replace({{ clean_text(col) }}, ' ', ''))
        end, '')
{%- endmacro %}

{# Comparison key for code and name lookups: "m²" -> "M2", "Net 30" -> "NET30".
   Currency symbols are spelled out so that they survive. #}
{% macro alias_key(col) -%}
    regexp_replace(
        replace(replace(replace(replace(replace(
            upper(strip_accents({{ col }})), '²', '2'), '³', '3'), '€', 'EURSIGN'), '£', 'GBPSIGN'), '$', 'DOLLAR'),
        '[^A-Z0-9]', '', 'g')
{%- endmacro %}

{# Decimal comma and decimal point. With both, the last one is the decimal sign.
   A repeated sign (1,234,567) can only be a thousands separator. #}
{% macro parse_decimal(col) -%}
    {%- set v = "regexp_replace(" ~ col ~ ", '[\\s\\x{00A0}'']', '', 'g')" -%}
    try_cast(
        case
            when {{ v }} like '%,%' and {{ v }} like '%.%' then
                case when strpos(reverse({{ v }}), ',') < strpos(reverse({{ v }}), '.')
                    then replace(replace({{ v }}, '.', ''), ',', '.')
                    else replace({{ v }}, ',', '') end
            when {{ v }} like '%,%,%' then replace({{ v }}, ',', '')
            when {{ v }} like '%.%.%' then replace({{ v }}, '.', '')
            else replace({{ v }}, ',', '.')
        end as decimal(18, 4))
{%- endmacro %}

{# International format (+358401234567), or null when it cannot be derived. #}
{% macro parse_phone(col, dial_code, country) -%}
    {%- set d = "regexp_replace(replace(" ~ col ~ ", '(0)', ''), '[^0-9+]', '', 'g')" -%}
    case
        when regexp_matches({{ col }}, '[A-Za-z]') then null
        when regexp_full_match({{ d }}, '\+[1-9][0-9]{6,14}') then {{ d }}
        when regexp_full_match({{ d }}, '00[1-9][0-9]{6,14}') then '+' || substr({{ d }}, 3)
        when {{ dial_code }} = '1' and regexp_full_match({{ d }}, '[2-9][0-9]{9}') then '+1' || {{ d }}
        -- Italian numbers keep their leading zero abroad.
        when {{ country }} <> 'IT' and {{ dial_code }} <> ''
            and regexp_full_match({{ d }}, '0[1-9][0-9]{5,11}')
            then '+' || {{ dial_code }} || substr({{ d }}, 2)
    end
{%- endmacro %}
