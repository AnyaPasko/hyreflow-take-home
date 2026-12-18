-- Use the folder schema as-is (staging, intermediate, marts) instead of dbt's
-- default "analytics_staging", so tables are easy to find: staging.stg_runs.
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}{{ target.schema }}{%- else -%}{{ custom_schema_name | trim }}{%- endif -%}
{%- endmacro %}
