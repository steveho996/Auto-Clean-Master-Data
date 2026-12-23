select
    customer_number, name, street, postal_code, city, country, tax_id, email, phone,
    payment_terms, currency, industry, source_file, loaded_at
from {{ ref('int_customers_status') }}
where status = 'clean'
