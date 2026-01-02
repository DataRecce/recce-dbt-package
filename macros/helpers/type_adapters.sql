{#
Cross-warehouse type adapters for Recce dbt package.
Handles differences between Snowflake, DuckDB, PostgreSQL, BigQuery, etc.
#}


{% macro type_string() %}
    {# Returns the appropriate string type for the target warehouse #}
    {% set adapter_type = adapter.type() %}

    {% if adapter_type == 'snowflake' %}
        {{ return('VARCHAR') }}
    {% elif adapter_type == 'duckdb' %}
        {{ return('VARCHAR') }}
    {% elif adapter_type == 'postgres' or adapter_type == 'redshift' %}
        {{ return('TEXT') }}
    {% elif adapter_type == 'bigquery' %}
        {{ return('STRING') }}
    {% else %}
        {{ return('VARCHAR') }}
    {% endif %}
{% endmacro %}


{% macro type_long_string() %}
    {# Returns type for long strings like raw_code (supports large SQL) #}
    {% set adapter_type = adapter.type() %}

    {% if adapter_type == 'snowflake' %}
        {{ return('VARCHAR(16777216)') }}  {# Max Snowflake VARCHAR #}
    {% elif adapter_type == 'duckdb' %}
        {{ return('VARCHAR') }}
    {% elif adapter_type == 'postgres' or adapter_type == 'redshift' %}
        {{ return('TEXT') }}
    {% elif adapter_type == 'bigquery' %}
        {{ return('STRING') }}
    {% else %}
        {{ return('VARCHAR') }}
    {% endif %}
{% endmacro %}


{% macro type_timestamp() %}
    {# Returns the appropriate timestamp type #}
    {% set adapter_type = adapter.type() %}

    {% if adapter_type == 'snowflake' %}
        {{ return('TIMESTAMP_NTZ') }}
    {% elif adapter_type == 'duckdb' %}
        {{ return('TIMESTAMP') }}
    {% elif adapter_type == 'postgres' or adapter_type == 'redshift' %}
        {{ return('TIMESTAMP') }}
    {% elif adapter_type == 'bigquery' %}
        {{ return('TIMESTAMP') }}
    {% else %}
        {{ return('TIMESTAMP') }}
    {% endif %}
{% endmacro %}


{% macro current_timestamp_expr() %}
    {#
    Returns the current timestamp expression that matches type_timestamp().
    Snowflake's current_timestamp() returns TIMESTAMP_TZ, but we need TIMESTAMP_NTZ.
    #}
    {% set adapter_type = adapter.type() %}

    {% if adapter_type == 'snowflake' %}
        {{ return('CURRENT_TIMESTAMP()::TIMESTAMP_NTZ') }}
    {% else %}
        {{ return(dbt.current_timestamp()) }}
    {% endif %}
{% endmacro %}


{% macro type_json() %}
    {# Returns the appropriate JSON type for storing depends_on and config #}
    {% set adapter_type = adapter.type() %}

    {% if adapter_type == 'snowflake' %}
        {{ return('VARIANT') }}
    {% elif adapter_type == 'duckdb' %}
        {{ return('JSON') }}
    {% elif adapter_type == 'postgres' %}
        {{ return('JSONB') }}
    {% elif adapter_type == 'redshift' %}
        {{ return('SUPER') }}
    {% elif adapter_type == 'bigquery' %}
        {{ return('JSON') }}
    {% else %}
        {{ return('VARCHAR') }}  {# Fallback: store as string #}
    {% endif %}
{% endmacro %}


{% macro type_integer() %}
    {# Returns the appropriate integer type #}
    {{ return('INTEGER') }}
{% endmacro %}


{% macro type_float() %}
    {# Returns the appropriate float type for execution_time #}
    {% set adapter_type = adapter.type() %}

    {% if adapter_type == 'snowflake' %}
        {{ return('FLOAT') }}
    {% elif adapter_type == 'duckdb' %}
        {{ return('DOUBLE') }}
    {% elif adapter_type == 'postgres' or adapter_type == 'redshift' %}
        {{ return('DOUBLE PRECISION') }}
    {% elif adapter_type == 'bigquery' %}
        {{ return('FLOAT64') }}
    {% else %}
        {{ return('FLOAT') }}
    {% endif %}
{% endmacro %}


{% macro to_json_array(items) %}
    {# Converts a list to the appropriate JSON array format #}
    {% set adapter_type = adapter.type() %}
    {% set json_str = tojson(items) %}

    {% if adapter_type == 'snowflake' %}
        {{ return("PARSE_JSON('" ~ json_str ~ "')") }}
    {% elif adapter_type == 'duckdb' %}
        {{ return("'" ~ json_str ~ "'::JSON") }}
    {% elif adapter_type == 'postgres' %}
        {{ return("'" ~ json_str ~ "'::JSONB") }}
    {% elif adapter_type == 'bigquery' %}
        {{ return("PARSE_JSON('" ~ json_str ~ "')") }}
    {% else %}
        {{ return("'" ~ json_str ~ "'") }}
    {% endif %}
{% endmacro %}


{% macro to_json_object(obj) %}
    {# Converts a dict to the appropriate JSON object format #}
    {% set adapter_type = adapter.type() %}

    {# Filter out non-serializable items and convert to JSON string #}
    {% set serializable_obj = {} %}
    {% if obj is mapping %}
        {% for key, value in obj.items() %}
            {% if value is string or value is number or value is sameas true or value is sameas false or value is none %}
                {% do serializable_obj.update({key: value}) %}
            {% elif value is iterable and value is not mapping %}
                {# Handle simple lists #}
                {% set simple_list = [] %}
                {% for item in value %}
                    {% if item is string or item is number %}
                        {% do simple_list.append(item) %}
                    {% endif %}
                {% endfor %}
                {% do serializable_obj.update({key: simple_list}) %}
            {% endif %}
        {% endfor %}
    {% endif %}

    {% set json_str = tojson(serializable_obj) %}

    {% if adapter_type == 'snowflake' %}
        {{ return("PARSE_JSON('" ~ json_str | replace("'", "''") ~ "')") }}
    {% elif adapter_type == 'duckdb' %}
        {{ return("'" ~ json_str | replace("'", "''") ~ "'::JSON") }}
    {% elif adapter_type == 'postgres' %}
        {{ return("'" ~ json_str | replace("'", "''") ~ "'::JSONB") }}
    {% elif adapter_type == 'bigquery' %}
        {{ return("PARSE_JSON('" ~ json_str | replace("'", "''") ~ "')") }}
    {% else %}
        {{ return("'" ~ json_str | replace("'", "''") ~ "'") }}
    {% endif %}
{% endmacro %}


{% macro escape_sql_string(text) %}
    {# Safely escape a string for SQL insertion #}
    {% if text is none or text == '' %}
        {{ return('NULL') }}
    {% else %}
        {# Replace single quotes with double single quotes #}
        {% set escaped = text | replace("'", "''") %}
        {# Handle backslashes #}
        {% set escaped = escaped | replace("\\", "\\\\") %}
        {{ return("'" ~ escaped ~ "'") }}
    {% endif %}
{% endmacro %}
