-- ============================================================================
-- v278: Batch jobs list loads again (monorepo v1360 gate, Admin crawl F63)
-- PostgreSQL 15+ / Supabase
--
-- admin.get_batch_jobs (v28) declares created_by_email as TEXT but returned admin_users.email,
-- which is VARCHAR(255). Postgres refused every call ("structure of query does not match
-- function result type", 42804), so Batch Operations > Batch Jobs never loaded.
-- Same function as v28; the only change is au.email::TEXT. Safe to run more than once.
-- ============================================================================

CREATE OR REPLACE FUNCTION admin.get_batch_jobs(
    p_status TEXT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0,
    p_admin_user_id UUID DEFAULT NULL
)
RETURNS TABLE (
    id UUID,
    job_type TEXT,
    status TEXT,
    total_records INTEGER,
    processed_records INTEGER,
    succeeded_count INTEGER,
    failed_count INTEGER,
    parameters JSONB,
    result_summary JSONB,
    created_by UUID,
    created_by_email TEXT,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
    v_admin_user_id UUID;
BEGIN
    v_admin_user_id := COALESCE(p_admin_user_id, admin.current_admin_user_id());
    IF v_admin_user_id IS NULL THEN
        RAISE EXCEPTION 'Unable to resolve acting admin user';
    END IF;

    IF NOT admin.check_admin_permission(v_admin_user_id, 'batch.jobs.view') THEN
        RAISE EXCEPTION 'Permission denied: batch.jobs.view required';
    END IF;

    RETURN QUERY
    SELECT
        j.id,
        j.job_type,
        j.status,
        j.total_records,
        j.processed_records,
        j.succeeded_count,
        j.failed_count,
        j.parameters,
        j.result_summary,
        j.created_by,
        au.email::TEXT AS created_by_email,
        j.started_at,
        j.completed_at,
        j.created_at
    FROM admin.batch_jobs j
    LEFT JOIN admin.admin_users au ON au.id = j.created_by
    WHERE p_status IS NULL OR j.status = p_status
    ORDER BY j.created_at DESC
    LIMIT GREATEST(COALESCE(p_limit, 50), 1)
    OFFSET GREATEST(COALESCE(p_offset, 0), 0);
END;
$$;

GRANT EXECUTE ON FUNCTION admin.get_batch_jobs(TEXT, INTEGER, INTEGER, UUID) TO authenticated, service_role;
