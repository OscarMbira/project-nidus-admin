-- ============================================================================
-- v286: ID Generation rule for Simulator practice benefits (monorepo v1368 / SQL v1705)
-- Admin schema — companion to project-nidus SQL/v1705_benefits_after_closure_foundation.sql (rules 16.1 / 16.2).
-- Practice benefits get SBEN-0001 (sim.practice_benefits.benefit_code, filled by sim.trg_apply_admin_display_id).
-- Run after monorepo v1705 and before the Simulator seed v1709. Idempotent; skips when the table is missing or
-- the rule exists.
-- ============================================================================

DO $$
BEGIN
  IF to_regclass('sim.practice_benefits') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'sim.practice_benefits') THEN
    PERFORM admin.create_id_generation_rule(
      'sim.practice_benefits',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'SBEN' AND is_active = TRUE) THEN 'SPBN' ELSE 'SBEN' END,
      'Simulator practice benefits (benefits that survive closure)',
      '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  ELSE
    RAISE NOTICE 'v286: sim.practice_benefits rule skipped (table missing or rule already exists)';
  END IF;
END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table = 'sim.practice_benefits';
