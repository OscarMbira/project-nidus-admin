-- ============================================================================
-- v290: Donor and grant reporting pack — Admin controls (monorepo PRD/plan v1372, R15)
--
--   * Permissions: system.donor_reporting.view, system.donor_reporting.edit
--   * public.admin_donor_reporting_defaults()                     system defaults + how many organisations set their own
--   * public.admin_donor_reporting_set_defaults(settings, reason)  reminder days, variance threshold, days to submit
--   * ID generation rules: public.donor_reports (DRP), sim.donor_reports (SDRP)
--   * admin.nav_nodes: System › Donor Reporting Defaults (/system/donor-reporting-defaults), after Portal Defaults
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files):
-- Admin reads and writes ONLY the system defaults row (account_id IS NULL) of public.donor_reporting_settings, and
-- reads the number of organisation rows — only through these functions, gated by system.donor_reporting.view / .edit,
-- reason required, audited in admin.log_admin_action. Grants, reports, figures and sign-offs are never returned.
-- Prerequisites: monorepo SQL v1732 (table, display-ID triggers); Admin v225 (admin_require_public_site_permission),
-- v253 (field help). Run before monorepo v1738 (sample report gets its reference from the DRP rule). Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.donor_reporting.view', 'View Donor Reporting Defaults', 'system', 'See the system defaults for donor and grant reporting'),
  ('system.donor_reporting.edit', 'Edit Donor Reporting Defaults', 'system', 'Change the system defaults for donor and grant reporting (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.donor_reporting.view'),
  ('super_admin', 'system.donor_reporting.edit'),
  ('system_admin', 'system.donor_reporting.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Read ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_donor_reporting_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_defaults JSONB;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.donor_reporting.view', p_admin_user_id);
  v_defaults := (SELECT jsonb_build_object(
                   'reminder_days_before', s.reminder_days_before, 'variance_threshold_pct', s.variance_threshold_pct,
                   'due_days_after_period', s.due_days_after_period,
                   'created_at', s.created_at, 'updated_at', s.updated_at, 'updated_by_admin', s.updated_by_admin,
                   'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
                   FROM public.donor_reporting_settings s WHERE s.account_id IS NULL LIMIT 1);
  RETURN jsonb_build_object(
    'defaults', COALESCE(v_defaults, jsonb_build_object('reminder_days_before', 14, 'variance_threshold_pct', 10, 'due_days_after_period', 30)),
    'organisation_overrides', (SELECT count(*) FROM public.donor_reporting_settings s WHERE s.account_id IS NOT NULL));
END;
$$;

-- ── Write ────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_donor_reporting_set_defaults(p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.donor_reporting.edit', p_admin_user_id);
  v_rem    INT := (p_settings ->> 'reminder_days_before')::INT;
  v_thr    NUMERIC := (p_settings ->> 'variance_threshold_pct')::NUMERIC;
  v_due    INT := (p_settings ->> 'due_days_after_period')::INT;
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF v_rem IS NULL OR v_rem < 1 OR v_rem > 60 THEN RAISE EXCEPTION 'Remind before due must be between 1 and 60 days'; END IF;
  IF v_thr IS NULL OR v_thr < 1 OR v_thr > 100 THEN RAISE EXCEPTION 'Variance threshold must be between 1 and 100 percent'; END IF;
  IF v_due IS NULL OR v_due < 1 OR v_due > 120 THEN RAISE EXCEPTION 'Days to submit must be between 1 and 120'; END IF;
  v_before := (SELECT to_jsonb(s) - 'id' - 'account_id' - 'created_at' - 'updated_at' - 'updated_by' - 'updated_by_admin'
                 FROM public.donor_reporting_settings s WHERE s.account_id IS NULL LIMIT 1);
  IF v_before IS NULL THEN
    INSERT INTO public.donor_reporting_settings (account_id, reminder_days_before, variance_threshold_pct, due_days_after_period, updated_by_admin)
    VALUES (NULL, v_rem, v_thr, v_due, v_admin);
  ELSE
    UPDATE public.donor_reporting_settings
       SET reminder_days_before = v_rem, variance_threshold_pct = v_thr, due_days_after_period = v_due,
           updated_by = NULL, updated_by_admin = v_admin, updated_at = NOW()
     WHERE account_id IS NULL;
  END IF;
  PERFORM admin.log_admin_action(v_admin, 'donor_reporting.defaults_updated', 'donor_reporting_settings', NULL,
                                 jsonb_build_object('reason', p_reason), v_before,
                                 jsonb_build_object('reminder_days_before', v_rem, 'variance_threshold_pct', v_thr,
                                                    'due_days_after_period', v_due));
  RETURN public.admin_donor_reporting_defaults(p_admin_user_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_donor_reporting_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_donor_reporting_set_defaults(JSONB, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_donor_reporting_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_donor_reporting_set_defaults(JSONB, TEXT, UUID) TO authenticated, service_role;

-- ── ID generation rules (rule 16.2) ──────────────────────────────────────────
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('public.donor_reports', 'DRP', 'DONR', 'Donor and grant reports'),
      ('sim.donor_reports', 'SDRP', 'SDNR', 'Simulator practice donor and grant reports')
    ) AS t(target, abbr, alt, description)
  LOOP
    IF to_regclass(r.target) IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = r.target) THEN
      PERFORM admin.create_id_generation_rule(
        r.target,
        CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = r.abbr AND is_active = TRUE) THEN r.alt ELSE r.abbr END,
        r.description,
        '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
        (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
        'sequential', FALSE, NULL, NULL
      );
    ELSE
      RAISE NOTICE 'v290: % rule skipped (table missing or rule already exists)', r.target;
    END IF;
  END LOOP;
END $$;

-- ── Navigation: System › Donor Reporting Defaults (after Portal Defaults) ─────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2901-4a1a-9c2a-1d7e5b929001'::uuid,
    'system-security:system:system:donor-reporting-defaults',
    'system-security:system',
    'item',
    'Donor Reporting Defaults',
    '/system/donor-reporting-defaults',
    ARRAY['/system/donor-reporting-defaults/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    203,
    TRUE,
    NULL
)
ON CONFLICT (node_key) DO UPDATE SET
    parent_key = EXCLUDED.parent_key,
    label = EXCLUDED.label,
    path = EXCLUDED.path,
    active_paths = EXCLUDED.active_paths,
    roles = EXCLUDED.roles,
    sort_order = EXCLUDED.sort_order,
    is_active = EXCLUDED.is_active;

-- ── Field help (Admin rule 23) ───────────────────────────────────────────────
INSERT INTO admin.field_help (help_key, title, purpose, examples, format_notes, extra_notes, module_code)
VALUES
  ('admin.donor_reporting_settings.reminder_days_before', 'Remind before due (days)', 'How many days before a donor report is due the project manager and grant manager are reminded. Organisations can set their own.', '14', 'Whole days from 1 to 60.', NULL, 'admin_system'),
  ('admin.donor_reporting_settings.variance_threshold_pct', 'Variance threshold (%)', 'How far a budget line''s spending may be from the time elapsed before the report asks for a variance note. Organisations can set their own.', '10', 'From 1 to 100 percent.', NULL, 'admin_system'),
  ('admin.donor_reporting_settings.due_days_after_period', 'Days to submit', 'How many days after a reporting period ends a report is due, when the report template does not set its own. Organisations can set their own.', '30', 'Whole days from 1 to 120.', NULL, 'admin_system'),
  ('admin.donor_reporting_settings.reason', 'Reason for the change', 'Why the change is made. Kept in the audit log.', 'Donors now expect reports within 45 days', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v290 applied: donor reporting defaults admin RPCs, permissions, ID rules, System › Donor Reporting Defaults'; END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('public.donor_reports', 'sim.donor_reports');
