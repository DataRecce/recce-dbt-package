{{
    config(
        materialized='incremental',
        unique_key=['unique_id', 'invocation_id'],
        on_schema_change='append_new_columns'
    )
}}

{# This model creates the recce_nodes_dbt table structure #}
{# Data is inserted during on-run-end via upload_nodes macro #}

{{ recce.get_recce_nodes_empty_table_query() }}
