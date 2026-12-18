-- One row per email on a vendor record (a record can carry several emails).
with emails as (
    select
        payload ->> 'id'      as vendor_id,
        email.value           as email_raw,
        email.position        as email_position
    from {{ source('raw', 'vendor_people') }},
        jsonb_array_elements_text(payload -> 'emails') with ordinality as email(value, position)
)

select distinct on (vendor_id, {{ clean_email('email_raw') }})
    vendor_id,
    {{ clean_email('email_raw') }}                                  as email,
    split_part({{ clean_email('email_raw') }}, '@', 2)              as email_domain,
    {{ is_personal_email(clean_email('email_raw')) }}                                                               as is_personal_email,
    email_position
from emails
where {{ clean_email('email_raw') }} is not null
order by vendor_id, {{ clean_email('email_raw') }}, email_position
