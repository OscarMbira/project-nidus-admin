-- ============================================================================
-- v272: ID Generation rules for import_jobs (monorepo v1361 / SQL v1669)
-- Admin schema — companion to project-nidus SQL/v1669_import_jobs_and_imports_process.sql.
-- Idempotent; skips when table missing or rule exists.
-- ============================================================================

DO $$
BEGIN
  IF to_regclass('public.import_jobs') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'public.import_jobs') THEN
    PERFORM admin.create_id_generation_rule(
      'public.import_jobs',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'IMP' AND is_active = TRUE) THEN 'IMPJ' ELSE 'IMP' END,
      'Migration Centre / bulk import job identifiers',
      '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  ELSE
    RAISE NOTICE 'v272: public.import_jobs rule skipped (table missing or rule already exists)';
  END IF;

  IF to_regclass('sim.import_jobs') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'sim.import_jobs') THEN
    PERFORM admin.create_id_generation_rule(
      'sim.import_jobs',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'SIMP' AND is_active = TRUE) THEN 'SIMJ' ELSE 'SIMP' END,
      'Simulator Migration Centre / bulk import job identifiers',
      '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  ELSE
    RAISE NOTICE 'v272: sim.import_jobs rule skipped (table missing or rule already exists)';
  END IF;
END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('public.import_jobs', 'sim.import_jobs');
