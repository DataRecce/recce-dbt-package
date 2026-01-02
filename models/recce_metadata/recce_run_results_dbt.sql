{{
    config(
        materialized='incremental',
        unique_key=['invocation_id', 'node_unique_id'],
        on_schema_change='append_new_columns'
    )
}}

{# This model creates the recce_run_results_dbt table structure #}
{# Data is inserted during on-run-end via upload_run_results macro #}

{{ recce.get_recce_run_results_empty_table_query() }}
