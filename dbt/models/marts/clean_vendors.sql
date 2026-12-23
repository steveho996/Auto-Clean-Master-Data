select
    vendor_number, name, street, postal_code, city, country, tax_id, email, phone,
    payment_terms, currency, source_file, loaded_at
from {{ ref('int_vendors_status') }}
where status = 'clean'
