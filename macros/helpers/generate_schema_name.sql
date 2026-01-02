{% macro generate_schema_name(custom_schema_name, node) -%}
    {#
    Custom schema name generation for recce package.

    When recce_schema var is set:
      - Recce models use EXACTLY that schema (no target prefix)
      - Other models use default dbt behavior

    When recce_schema var is NOT set:
      - All models use default dbt behavior (target.schema)
    #}

    {% set recce_schema = var('recce_schema', none) %}

    {# Check if this is a recce model and recce_schema is configured #}
    {% if recce_schema is not none and node.package_name == 'recce' %}
        {{ recce_schema }}
    {% else %}
        {# Default dbt behavior #}
        {% if custom_schema_name is none %}
            {{ target.schema }}
        {% else %}
            {{ target.schema }}_{{ custom_schema_name | trim }}
        {% endif %}
    {% endif %}
{%- endmacro %}
