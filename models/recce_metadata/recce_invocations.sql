{{
    config(
        materialized='incremental',
        unique_key='invocation_id',
        on_schema_change='append_new_columns'
    )
}}

{# This model creates the recce_invocations table structure #}
{# Data is inserted during on-run-end via upload_invocation macro #}

{{ recce.get_recce_invocations_empty_table_query() }}
