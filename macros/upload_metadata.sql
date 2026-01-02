{% macro upload_metadata() %}
    {# Main entry point called from on-run-end hook #}

    {# Skip if disabled via var #}
    {% if var('disable_recce_metadata_upload', false) %}
        {{ log("Recce metadata upload disabled via var", info=True) }}
        {{ return('') }}
    {% endif %}

    {# Only run at execution time, not parse time #}
    {% if execute %}
        {{ log("Recce: Uploading metadata to warehouse...", info=True) }}

        {# Generate a unique invocation ID #}
        {% set invocation_id = invocation_id %}

        {# Upload invocation metadata first #}
        {{ recce.upload_invocation(invocation_id) }}

        {# Upload all nodes (models, sources, seeds, snapshots, exposures, metrics) #}
        {{ recce.upload_nodes(invocation_id) }}

        {# Upload run results (which nodes were actually executed) #}
        {{ recce.upload_run_results(invocation_id) }}

        {{ log("Recce: Metadata upload complete", info=True) }}
    {% endif %}

    {{ return('') }}
{% endmacro %}


{% macro upload_invocation(invocation_id) %}
    {# Insert the current invocation into recce_invocations table #}
    {# Note: Table must be created first by running 'dbt run -m recce' #}

    {% set recce_schema = recce.get_recce_schema() %}
    {% set invocations_table = recce_schema ~ '.recce_invocations' %}

    {# Get project metadata #}
    {% set adapter_type = adapter.type() %}
    {% set project_name = project_name %}
    {% set package_version = var('recce_package_version', '0.1.0') %}

    {# Get dbt version #}
    {% set dbt_version = dbt_version %}

    {# Detect run context and git info from environment variables #}
    {% set run_context = recce.detect_run_context() %}
    {% set run_context_metadata = recce.get_run_context_metadata(run_context) %}
    {% set git_sha = recce.get_git_sha() %}
    {% set git_branch = recce.get_git_branch() %}

    {% set insert_sql %}
        INSERT INTO {{ invocations_table }} (
            invocation_id,
            generated_at,
            project_name,
            framework,
            framework_version,
            adapter_type,
            git_sha,
            git_branch,
            run_context,
            run_context_metadata,
            recce_package_version,
            inserted_at
        ) VALUES (
            '{{ invocation_id }}',
            {{ recce.current_timestamp_expr() }},
            '{{ project_name }}',
            'dbt',
            '{{ dbt_version }}',
            '{{ adapter_type }}',
            {{ "'" ~ git_sha ~ "'" if git_sha else 'NULL' }},
            {{ "'" ~ git_branch ~ "'" if git_branch else 'NULL' }},
            {{ "'" ~ run_context ~ "'" if run_context else 'NULL' }},
            {{ recce.to_json_object(run_context_metadata) if run_context_metadata else 'NULL' }},
            '{{ package_version }}',
            {{ recce.current_timestamp_expr() }}
        )
    {% endset %}

    {% do run_query(insert_sql) %}
    {{ log("Recce: Uploaded invocation " ~ invocation_id ~ " (context: " ~ run_context ~ ")", info=True) }}
{% endmacro %}


{% macro upload_nodes(invocation_id) %}
    {# Upload all nodes from the graph to recce_nodes_dbt table #}
    {# Note: Table must be created first by running 'dbt run -m recce' #}

    {% set recce_schema = recce.get_recce_schema() %}
    {% set nodes_table = recce_schema ~ '.recce_nodes_dbt' %}

    {# Collect all nodes #}
    {% set all_nodes = [] %}

    {# Process regular nodes (models, seeds, snapshots, tests) #}
    {% for node in graph.nodes.values() %}
        {% if node.resource_type in ['model', 'seed', 'snapshot'] %}
            {% do all_nodes.append(node) %}
        {% endif %}
    {% endfor %}

    {# Process sources #}
    {% for source in graph.sources.values() %}
        {% do all_nodes.append(source) %}
    {% endfor %}

    {# Process exposures #}
    {% for exposure in graph.exposures.values() %}
        {% do all_nodes.append(exposure) %}
    {% endfor %}

    {# Process metrics (if available) #}
    {% if graph.metrics is defined %}
        {% for metric in graph.metrics.values() %}
            {% do all_nodes.append(metric) %}
        {% endfor %}
    {% endif %}

    {# Batch insert nodes #}
    {% if all_nodes | length > 0 %}
        {{ recce.insert_nodes_batch(nodes_table, all_nodes, invocation_id) }}
        {{ log("Recce: Uploaded " ~ (all_nodes | length) ~ " nodes", info=True) }}
    {% endif %}
{% endmacro %}


{% macro insert_nodes_batch(nodes_table, nodes, invocation_id) %}
    {# Insert nodes in batches to avoid SQL statement limits #}
    {# Uses SELECT UNION ALL instead of VALUES for Snowflake compatibility (PARSE_JSON not allowed in VALUES) #}

    {% set batch_size = 50 %}
    {% set batches = (nodes | length / batch_size) | round(0, 'ceil') | int %}

    {% for batch_num in range(batches) %}
        {% set start_idx = batch_num * batch_size %}
        {% set end_idx = [start_idx + batch_size, nodes | length] | min %}
        {% set batch_nodes = nodes[start_idx:end_idx] %}

        {% set insert_sql %}
            INSERT INTO {{ nodes_table }} (
                unique_id,
                invocation_id,
                name,
                resource_type,
                package_name,
                database_name,
                schema_name,
                depends_on,
                checksum,
                raw_code,
                language,
                source_name,
                config,
                inserted_at
            )
            {% for node in batch_nodes %}
                SELECT
                    '{{ node.unique_id }}',
                    '{{ invocation_id }}',
                    '{{ node.name }}',
                    '{{ node.resource_type }}',
                    '{{ node.package_name }}',
                    {{ "'" ~ node.database ~ "'" if node.database else 'NULL' }},
                    {{ "'" ~ node.schema ~ "'" if node.schema else 'NULL' }},
                    {{ recce.to_json_array(node.depends_on.nodes if node.depends_on and node.depends_on.nodes else []) }},
                    {{ "'" ~ node.checksum.checksum ~ "'" if node.checksum and node.checksum.checksum else 'NULL' }},
                    {{ recce.escape_sql_string(node.raw_code if node.raw_code else node.raw_sql if node.raw_sql else '') }},
                    '{{ node.language | default("sql") }}',
                    {{ "'" ~ node.source_name ~ "'" if node.source_name else 'NULL' }},
                    {{ recce.to_json_object(node.config) if node.config else 'NULL' }},
                    {{ recce.current_timestamp_expr() }}
                {{ 'UNION ALL' if not loop.last else '' }}
            {% endfor %}
        {% endset %}

        {% do run_query(insert_sql) %}
    {% endfor %}
{% endmacro %}


{% macro upload_run_results(invocation_id) %}
    {# Upload run results to recce_run_results_dbt table #}
    {# Note: Table must be created first by running 'dbt run -m recce' #}

    {% set recce_schema = recce.get_recce_schema() %}
    {% set run_results_table = recce_schema ~ '.recce_run_results_dbt' %}

    {# Process results from the dbt run #}
    {% if results is defined and results | length > 0 %}
        {% set insert_sql %}
            INSERT INTO {{ run_results_table }} (
                invocation_id,
                node_unique_id,
                status,
                execution_time,
                rows_affected,
                message,
                inserted_at
            ) VALUES
            {% for result in results %}
                (
                    '{{ invocation_id }}',
                    '{{ result.node.unique_id }}',
                    '{{ result.status }}',
                    {{ result.execution_time if result.execution_time else 'NULL' }},
                    {{ result.adapter_response.rows_affected if result.adapter_response and result.adapter_response.rows_affected else 'NULL' }},
                    {{ recce.escape_sql_string(result.message if result.message else '') }},
                    {{ recce.current_timestamp_expr() }}
                ){{ ',' if not loop.last else '' }}
            {% endfor %}
        {% endset %}

        {% do run_query(insert_sql) %}
        {{ log("Recce: Uploaded " ~ (results | length) ~ " run results", info=True) }}
    {% endif %}
{% endmacro %}


{# ============================================================================
   Environment Detection Helpers
   ============================================================================ #}

{% macro detect_run_context() %}
    {#
    Detect the run context based on environment variables.
    Priority order:
    1. RECCE_RUN_CONTEXT env var (user override)
    2. DBT_CLOUD_RUN_ID → 'dbt_cloud'
    3. PARADIME_RUN_ID → 'paradime'
    4. GITHUB_ACTIONS=true → 'github_actions'
    5. GITLAB_CI=true → 'gitlab_ci'
    6. CIRCLECI=true → 'circleci'
    7. JENKINS_URL set → 'jenkins'
    8. CI=true → 'ci_unknown'
    9. Default → 'local'
    #}

    {# Check user override first #}
    {% set recce_context = env_var('RECCE_RUN_CONTEXT', '') %}
    {% if recce_context %}
        {{ return(recce_context) }}
    {% endif %}

    {# Check for dbt Cloud #}
    {% set dbt_cloud_run_id = env_var('DBT_CLOUD_RUN_ID', '') %}
    {% if dbt_cloud_run_id %}
        {{ return('dbt_cloud') }}
    {% endif %}

    {# Check for Paradime #}
    {% set paradime_run_id = env_var('PARADIME_RUN_ID', '') %}
    {% if paradime_run_id %}
        {{ return('paradime') }}
    {% endif %}

    {# Check for GitHub Actions #}
    {% set github_actions = env_var('GITHUB_ACTIONS', '') %}
    {% if github_actions == 'true' %}
        {{ return('github_actions') }}
    {% endif %}

    {# Check for GitLab CI #}
    {% set gitlab_ci = env_var('GITLAB_CI', '') %}
    {% if gitlab_ci == 'true' %}
        {{ return('gitlab_ci') }}
    {% endif %}

    {# Check for CircleCI #}
    {% set circleci = env_var('CIRCLECI', '') %}
    {% if circleci == 'true' %}
        {{ return('circleci') }}
    {% endif %}

    {# Check for Jenkins #}
    {% set jenkins_url = env_var('JENKINS_URL', '') %}
    {% if jenkins_url %}
        {{ return('jenkins') }}
    {% endif %}

    {# Check for generic CI #}
    {% set ci = env_var('CI', '') %}
    {% if ci == 'true' %}
        {{ return('ci_unknown') }}
    {% endif %}

    {# Default to local #}
    {{ return('local') }}
{% endmacro %}


{% macro get_run_context_metadata(run_context) %}
    {#
    Get platform-specific metadata based on run context.
    Returns a dictionary with relevant IDs and URLs.
    #}

    {% set metadata = {} %}

    {% if run_context == 'dbt_cloud' %}
        {% set run_id = env_var('DBT_CLOUD_RUN_ID', '') %}
        {% set job_id = env_var('DBT_CLOUD_JOB_ID', '') %}
        {% set project_id = env_var('DBT_CLOUD_PROJECT_ID', '') %}
        {% if run_id %}
            {% do metadata.update({'run_id': run_id}) %}
        {% endif %}
        {% if job_id %}
            {% do metadata.update({'job_id': job_id}) %}
        {% endif %}
        {% if project_id %}
            {% do metadata.update({'project_id': project_id}) %}
        {% endif %}

    {% elif run_context == 'paradime' %}
        {% set run_id = env_var('PARADIME_RUN_ID', '') %}
        {% set schedule_name = env_var('PARADIME_SCHEDULE_NAME', '') %}
        {% if run_id %}
            {% do metadata.update({'run_id': run_id}) %}
        {% endif %}
        {% if schedule_name %}
            {% do metadata.update({'schedule_name': schedule_name}) %}
        {% endif %}

    {% elif run_context == 'github_actions' %}
        {% set run_id = env_var('GITHUB_RUN_ID', '') %}
        {% set run_number = env_var('GITHUB_RUN_NUMBER', '') %}
        {% set workflow = env_var('GITHUB_WORKFLOW', '') %}
        {% set repository = env_var('GITHUB_REPOSITORY', '') %}
        {% if run_id %}
            {% do metadata.update({'run_id': run_id}) %}
        {% endif %}
        {% if run_number %}
            {% do metadata.update({'run_number': run_number}) %}
        {% endif %}
        {% if workflow %}
            {% do metadata.update({'workflow': workflow}) %}
        {% endif %}
        {% if repository %}
            {% do metadata.update({'repository': repository}) %}
        {% endif %}

    {% elif run_context == 'gitlab_ci' %}
        {% set job_id = env_var('CI_JOB_ID', '') %}
        {% set pipeline_id = env_var('CI_PIPELINE_ID', '') %}
        {% set project_path = env_var('CI_PROJECT_PATH', '') %}
        {% if job_id %}
            {% do metadata.update({'job_id': job_id}) %}
        {% endif %}
        {% if pipeline_id %}
            {% do metadata.update({'pipeline_id': pipeline_id}) %}
        {% endif %}
        {% if project_path %}
            {% do metadata.update({'project_path': project_path}) %}
        {% endif %}

    {% elif run_context == 'circleci' %}
        {% set build_num = env_var('CIRCLE_BUILD_NUM', '') %}
        {% set workflow_id = env_var('CIRCLE_WORKFLOW_ID', '') %}
        {% set project_reponame = env_var('CIRCLE_PROJECT_REPONAME', '') %}
        {% if build_num %}
            {% do metadata.update({'build_num': build_num}) %}
        {% endif %}
        {% if workflow_id %}
            {% do metadata.update({'workflow_id': workflow_id}) %}
        {% endif %}
        {% if project_reponame %}
            {% do metadata.update({'project_reponame': project_reponame}) %}
        {% endif %}

    {% elif run_context == 'jenkins' %}
        {% set build_number = env_var('BUILD_NUMBER', '') %}
        {% set job_name = env_var('JOB_NAME', '') %}
        {% set build_url = env_var('BUILD_URL', '') %}
        {% if build_number %}
            {% do metadata.update({'build_number': build_number}) %}
        {% endif %}
        {% if job_name %}
            {% do metadata.update({'job_name': job_name}) %}
        {% endif %}
        {% if build_url %}
            {% do metadata.update({'build_url': build_url}) %}
        {% endif %}
    {% endif %}

    {{ return(metadata if metadata else none) }}
{% endmacro %}


{% macro get_git_sha() %}
    {#
    Get git SHA from environment variables.
    Checked in order: RECCE_GIT_SHA, GIT_SHA, GITHUB_SHA, CI_COMMIT_SHA
    #}

    {% set sha = env_var('RECCE_GIT_SHA', '') %}
    {% if sha %}
        {{ return(sha) }}
    {% endif %}

    {% set sha = env_var('GIT_SHA', '') %}
    {% if sha %}
        {{ return(sha) }}
    {% endif %}

    {% set sha = env_var('GITHUB_SHA', '') %}
    {% if sha %}
        {{ return(sha) }}
    {% endif %}

    {% set sha = env_var('CI_COMMIT_SHA', '') %}
    {% if sha %}
        {{ return(sha) }}
    {% endif %}

    {{ return(none) }}
{% endmacro %}


{% macro get_git_branch() %}
    {#
    Get git branch from environment variables.
    Checked in order: RECCE_GIT_BRANCH, GIT_BRANCH, GITHUB_REF_NAME, CI_COMMIT_BRANCH
    #}

    {% set branch = env_var('RECCE_GIT_BRANCH', '') %}
    {% if branch %}
        {{ return(branch) }}
    {% endif %}

    {% set branch = env_var('GIT_BRANCH', '') %}
    {% if branch %}
        {{ return(branch) }}
    {% endif %}

    {% set branch = env_var('GITHUB_REF_NAME', '') %}
    {% if branch %}
        {{ return(branch) }}
    {% endif %}

    {% set branch = env_var('CI_COMMIT_BRANCH', '') %}
    {% if branch %}
        {{ return(branch) }}
    {% endif %}

    {{ return(none) }}
{% endmacro %}
