-- ============================================================================
-- v282: ID Generation rules for early warnings (monorepo v1365 / SQL v1689)
-- Admin schema — companion to project-nidus SQL/v1689_early_warning_foundation.sql (rules 16.1 / 16.2).
-- Warnings get EW-0001 (Platform / Planner) and SEW-0001 (Simulator).
-- Run after monorepo v1689. Idempotent; skips when the table is missing or the rule exists.
-- ============================================================================

DO $$
BEGIN
  IF to_regclass('public.early_warning_warnings') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'public.early_warning_warnings') THEN
    PERFORM admin.create_id_generation_rule(
      'public.early_warning_warnings',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'EW' AND is_active = TRUE) THEN 'EWN' ELSE 'EW' END,
      'Early warnings (project health signals)',
      '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  ELSE
    RAISE NOTICE 'v282: public.early_warning_warnings rule skipped (table missing or rule already exists)';
  END IF;

  IF to_regclass('sim.early_warning_warnings') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'sim.early_warning_warnings') THEN
    PERFORM admin.create_id_generation_rule(
      'sim.early_warning_warnings',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'SEW' AND is_active = TRUE) THEN 'SEWN' ELSE 'SEW' END,
      'Simulator early warnings (practice project health signals)',
      '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  ELSE
    RAISE NOTICE 'v282: sim.early_warning_warnings rule skipped (table missing or rule already exists)';
  END IF;
END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('public.early_warning_warnings', 'sim.early_warning_warnings');
