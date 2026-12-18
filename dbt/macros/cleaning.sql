-- Shared cleaning helpers. Each one fixes a data problem listed in the README.

-- Text placeholders that mean "no value": '', '-', 'n/a', 'N/A', 'null', 'none'.
{% macro null_if_placeholder(col) -%}
    case
        when lower(trim({{ col }})) in ('', '-', 'n/a', 'na', 'null', 'none') then null
        else trim({{ col }})
    end
{%- endmacro %}

-- Lowercased, trimmed email, or null if it isn't an email.
{% macro clean_email(col) -%}
    case
        when lower(trim({{ col }})) ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then lower(trim({{ col }}))
    end
{%- endmacro %}

-- The profile slug from any LinkedIn URL format: with or without https/www,
-- any case, trailing slash, or query string (?trk=..., ?originalSubdomain=...).
-- 'https://www.linkedin.com/in/Noor-Joshi-ZZ1/?trk=x' -> 'noor-joshi-zz1'
{% macro linkedin_slug(col) -%}
    nullif(substring(lower(trim({{ col }})) from 'linkedin\.com/in/([^/?#]+)'), '')
{%- endmacro %}

-- Lowercase, no accents, no punctuation, single spaces: used only as a match key.
-- 'José  Müller' -> 'jose muller'
{% macro name_key(col) -%}
    nullif(trim(regexp_replace(lower(unaccent({{ col }})), '[^a-z]+', ' ', 'g')), '')
{%- endmacro %}

-- Location text -> lookup key for city_aliases: 'Berlin, Germany Area' -> 'berlin'
{% macro city_key(col) -%}
    nullif(trim(lower(unaccent(regexp_replace(
        regexp_replace(trim({{ col }}), '\s+Area$', '', 'i'),
        ',.*$', '')))), '')
{%- endmacro %}

-- Text timestamp -> timestamptz. Values without an offset are UTC (DATA.md).
{% macro to_utc(col) -%}
    case
        when nullif(trim({{ col }}), '') is null then null
        when trim({{ col }}) ~ '(Z|[+-]\d{2}:?\d{2})$' then trim({{ col }})::timestamptz
        else (trim({{ col }})::timestamp at time zone 'UTC')
    end
{%- endmacro %}

-- UTM medium: 'CPC' / 'paid' -> 'cpc'; 'Paid-Social' -> 'paid_social'.
{% macro normalise_medium(col) -%}
    case
        when lower(trim({{ col }})) in ('cpc', 'paid', 'ppc') then 'cpc'
        else nullif(replace(lower(trim({{ col }})), '-', '_'), '')
    end
{%- endmacro %}

-- UTM campaign: 'TALENT_LEADERS_ABM' / 'talent-leaders-abm' -> 'talent_leaders_abm'
{% macro normalise_campaign(col) -%}
    nullif(replace(lower(trim({{ col }})), '-', '_'), '')
{%- endmacro %}

-- Phone in 4 formats ('+1 555 555 5555', '1-555-555-5555', '(555) 555-5555',
-- '+15555555555') -> E.164 '+15555555555'. 10 digits = North American number.
{% macro clean_phone(col) -%}
    case
        when length(regexp_replace({{ null_if_placeholder(col) }}, '\D', '', 'g')) = 10
            then '+1' || regexp_replace({{ col }}, '\D', '', 'g')
        when length(regexp_replace({{ null_if_placeholder(col) }}, '\D', '', 'g')) between 11 and 15
            then '+' || regexp_replace({{ col }}, '\D', '', 'g')
    end
{%- endmacro %}

-- Personal (not work) email: the domain is a consumer mail provider.
-- Domains here are anonymised as 'gmail.example', so match on the first label.
{% macro is_personal_email(email_col) -%}
    split_part(split_part({{ email_col }}, '@', 2), '.', 1) in (
        'gmail', 'googlemail', 'yahoo', 'outlook', 'hotmail', 'icloud', 'proton', 'protonmail'
    )
{%- endmacro %}
