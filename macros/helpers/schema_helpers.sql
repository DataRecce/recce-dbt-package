{% macro get_recce_schema() %}
    {#
    Returns the fully qualified schema name for recce metadata tables.

    Configuration (in user's dbt_project.yml):
      vars:
        recce_schema: recce_metadata    # Custom schema name
        recce_database: my_database     # Custom database (optional)

    If not configured, uses target.schema and target.database by default.

    Note: We don't quote identifiers here to match dbt's default behavior.
    Snowflake will uppercase unquoted identifiers, which matches how
    generate_schema_name creates schemas.
    #}
    {% set recce_database = var('recce_database', target.database) %}
    {% set recce_schema = var('recce_schema', target.schema) %}
    {{ return(recce_database ~ '.' ~ recce_schema) }}
{% endmacro %}


{% macro ensure_recce_schema() %}
    {# Creates the recce schema if it doesn't exist #}
    {% set recce_schema_name = var('recce_schema', 'recce_metadata') %}

    {% set create_schema_sql %}
        CREATE SCHEMA IF NOT EXISTS {{ adapter.quote(recce_schema_name) }}
    {% endset %}

    {% do run_query(create_schema_sql) %}
{% endmacro %}


{% macro ensure_invocations_table(recce_schema) %}
    {# Creates the recce_invocations table if it doesn't exist #}
    {{ recce.ensure_recce_schema() }}

    {% set create_table_sql %}
        CREATE TABLE IF NOT EXISTS {{ recce_schema }}.recce_invocations (
            invocation_id {{ recce.type_string() }} NOT NULL,
            generated_at {{ recce.type_timestamp() }} NOT NULL,
            project_name {{ recce.type_string() }} NOT NULL,

            {# Framework context #}
            framework {{ recce.type_string() }} NOT NULL,
            framework_version {{ recce.type_string() }},
            adapter_type {{ recce.type_string() }} NOT NULL,

            {# Git context (from env vars) #}
            git_sha {{ recce.type_string() }},
            git_branch {{ recce.type_string() }},

            {# Run context #}
            run_context {{ recce.type_string() }},
            run_context_metadata {{ recce.type_json() }},

            {# Package info #}
            recce_package_version {{ recce.type_string() }},
            inserted_at {{ recce.type_timestamp() }}
        )
    {% endset %}

    {% do run_query(create_table_sql) %}
{% endmacro %}


{% macro ensure_nodes_table(recce_schema) %}
    {# Creates the recce_nodes_dbt table if it doesn't exist #}
    {{ recce.ensure_recce_schema() }}

    {% set create_table_sql %}
        CREATE TABLE IF NOT EXISTS {{ recce_schema }}.recce_nodes_dbt (
            unique_id {{ recce.type_string() }} NOT NULL,
            invocation_id {{ recce.type_string() }} NOT NULL,
            name {{ recce.type_string() }} NOT NULL,
            resource_type {{ recce.type_string() }} NOT NULL,
            package_name {{ recce.type_string() }} NOT NULL,
            database_name {{ recce.type_string() }},
            schema_name {{ recce.type_string() }},
            depends_on {{ recce.type_json() }},
            checksum {{ recce.type_string() }},
            raw_code {{ recce.type_long_string() }},
            language {{ recce.type_string() }},
            source_name {{ recce.type_string() }},
            config {{ recce.type_json() }},
            inserted_at {{ recce.type_timestamp() }}
        )
    {% endset %}

    {% do run_query(create_table_sql) %}
{% endmacro %}


{% macro ensure_run_results_table(recce_schema) %}
    {# Creates the recce_run_results_dbt table if it doesn't exist #}
    {{ recce.ensure_recce_schema() }}

    {% set create_table_sql %}
        CREATE TABLE IF NOT EXISTS {{ recce_schema }}.recce_run_results_dbt (
            invocation_id {{ recce.type_string() }} NOT NULL,
            node_unique_id {{ recce.type_string() }} NOT NULL,
            status {{ recce.type_string() }} NOT NULL,
            execution_time {{ recce.type_float() }},
            rows_affected {{ recce.type_integer() }},
            message {{ recce.type_string() }},
            inserted_at {{ recce.type_timestamp() }}
        )
    {% endset %}

    {% do run_query(create_table_sql) %}
{% endmacro %}


{# ============================================================================ #}
{# Empty Table Query Macros - Used by dbt models to define table schemas        #}
{# These return SELECT queries that define the schema without any data          #}
{# ============================================================================ #}

{% macro get_recce_invocations_empty_table_query() %}
    {# Returns an empty SELECT query that defines the recce_invocations schema #}
    select
        cast(null as {{ recce.type_string() }}) as invocation_id,
        cast(null as {{ recce.type_timestamp() }}) as generated_at,
        cast(null as {{ recce.type_string() }}) as project_name,
        cast(null as {{ recce.type_string() }}) as framework,
        cast(null as {{ recce.type_string() }}) as framework_version,
        cast(null as {{ recce.type_string() }}) as adapter_type,
        cast(null as {{ recce.type_string() }}) as git_sha,
        cast(null as {{ recce.type_string() }}) as git_branch,
        cast(null as {{ recce.type_string() }}) as run_context,
        cast(null as {{ recce.type_json() }}) as run_context_metadata,
        cast(null as {{ recce.type_string() }}) as recce_package_version,
        cast(null as {{ recce.type_timestamp() }}) as inserted_at
    where 1 = 0
{% endmacro %}


{% macro get_recce_nodes_empty_table_query() %}
    {# Returns an empty SELECT query that defines the recce_nodes_dbt schema #}
    select
        cast(null as {{ recce.type_string() }}) as unique_id,
        cast(null as {{ recce.type_string() }}) as invocation_id,
        cast(null as {{ recce.type_string() }}) as name,
        cast(null as {{ recce.type_string() }}) as resource_type,
        cast(null as {{ recce.type_string() }}) as package_name,
        cast(null as {{ recce.type_string() }}) as database_name,
        cast(null as {{ recce.type_string() }}) as schema_name,
        cast(null as {{ recce.type_json() }}) as depends_on,
        cast(null as {{ recce.type_string() }}) as checksum,
        cast(null as {{ recce.type_long_string() }}) as raw_code,
        cast(null as {{ recce.type_string() }}) as language,
        cast(null as {{ recce.type_string() }}) as source_name,
        cast(null as {{ recce.type_json() }}) as config,
        cast(null as {{ recce.type_timestamp() }}) as inserted_at
    where 1 = 0
{% endmacro %}


{% macro get_recce_run_results_empty_table_query() %}
    {# Returns an empty SELECT query that defines the recce_run_results_dbt schema #}
    select
        cast(null as {{ recce.type_string() }}) as invocation_id,
        cast(null as {{ recce.type_string() }}) as node_unique_id,
        cast(null as {{ recce.type_string() }}) as status,
        cast(null as {{ recce.type_float() }}) as execution_time,
        cast(null as {{ recce.type_integer() }}) as rows_affected,
        cast(null as {{ recce.type_string() }}) as message,
        cast(null as {{ recce.type_timestamp() }}) as inserted_at
    where 1 = 0
{% endmacro %}
