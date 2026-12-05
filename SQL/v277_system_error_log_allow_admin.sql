-- ============================================================================
-- v277: Admin errors are logged as system 'admin' (monorepo v1360 gate, F62)
-- PostgreSQL 15+ / Supabase
--
-- The live check rule on admin.system_error_log still allows only 'platform' and 'simulator'
-- (v17 added 'admin' but is not in effect). Every Admin crash report was first refused
-- (HTTP 400, 23514) and then saved again as 'platform', so Admin errors were mislabelled.
-- This file changes only that rule; it is safe to run more than once.
-- ============================================================================

ALTER TABLE admin.system_error_log
    DROP CONSTRAINT IF EXISTS system_error_log_system_check;

ALTER TABLE admin.system_error_log
    ADD CONSTRAINT system_error_log_system_check
    CHECK (system IN ('platform', 'simulator', 'admin'));

-- Check: should list platform, simulator and admin.
SELECT pg_get_constraintdef(oid) AS system_rule
FROM pg_constraint
WHERE conname = 'system_error_log_system_check'
  AND conrelid = 'admin.system_error_log'::regclass;
