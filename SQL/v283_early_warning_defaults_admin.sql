-- ============================================================================
-- v283: Early warning defaults — Admin controls (monorepo PRD/plan v1365, E4 / E11)
--
--   * Permissions: system.early_warning.view, system.early_warning.edit
--   * public.admin_early_warning_signals()                         the twelve signals with system defaults
--   * public.admin_early_warning_set_signal(code, enabled, watch, at_risk, reason)
--   * admin.nav_nodes: System › Early Warning Defaults (/system/early-warning)
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files, like v280):
-- Admin writes public.early_warning_signals (is_enabled, default_watch, default_at_risk) ONLY through
-- admin_early_warning_set_signal, gated by system.early_warning.edit, reason required, audited in
-- admin.log_admin_action. Organisation and project overrides stay in Platform / Simulator. The 2-year
-- keep period of measurements and closed warnings is changed in System › Background Jobs (housekeeping, v262).
-- Prerequisites: monorepo SQL v1689; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.early_warning.view', 'View Early Warning Defaults', 'system', 'See the early-warning signals and their system default thresholds'),
  ('system.early_warning.edit', 'Edit Early Warning Defaults', 'system', 'Change system default thresholds or switch an early-warning signal off everywhere (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.early_warning.view'),
  ('super_admin', 'system.early_warning.edit'),
  ('system_admin', 'system.early_warning.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Read ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_early_warning_signals(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.early_warning.view', p_admin_user_id);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'signal_code', s.signal_code,
             'signal_group', s.signal_group,
             'label', s.label,
             'description', s.description,
             'apps', to_jsonb(s.apps),
             'unit', s.unit,
             'comparison', s.comparison,
             'is_enabled', s.is_enabled,
             'default_watch', s.default_watch,
             'default_at_risk', s.default_at_risk,
             'organisation_overrides', (SELECT count(*) FROM public.early_warning_thresholds t WHERE t.signal_code = s.signal_code AND t.scope = 'organisation'),
             'project_overrides', (SELECT count(*) FROM public.early_warning_thresholds t WHERE t.signal_code = s.signal_code AND t.scope = 'project'),
             'created_at', s.created_at,
             'updated_at', s.updated_at
           ) ORDER BY s.sort_order)
      FROM public.early_warning_signals s
  ), '[]'::jsonb);
END;
$$;

-- ── Write ────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_early_warning_set_signal(
  p_signal_code TEXT, p_enabled BOOLEAN, p_watch NUMERIC, p_at_risk NUMERIC, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.early_warning.edit', p_admin_user_id);
  v_before JSONB;
  v_cmp    TEXT;
  v_unit   TEXT;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_enabled IS NULL THEN RAISE EXCEPTION 'Choose on or off'; END IF;
  IF p_watch IS NULL THEN RAISE EXCEPTION 'A Watch value is required'; END IF;
  v_before := (SELECT jsonb_build_object('is_enabled', s.is_enabled, 'default_watch', s.default_watch, 'default_at_risk', s.default_at_risk)
                 FROM public.early_warning_signals s WHERE s.signal_code = p_signal_code);
  IF v_before IS NULL THEN RAISE EXCEPTION 'Signal not found'; END IF;
  v_cmp  := (SELECT comparison FROM public.early_warning_signals WHERE signal_code = p_signal_code);
  v_unit := (SELECT unit FROM public.early_warning_signals WHERE signal_code = p_signal_code);
  IF p_at_risk IS NOT NULL AND v_cmp = 'gte' AND p_at_risk < p_watch THEN
    RAISE EXCEPTION 'The At-risk value must be at least the Watch value';
  END IF;
  IF p_at_risk IS NOT NULL AND v_cmp IN ('lte', 'lt') AND p_at_risk > p_watch THEN
    RAISE EXCEPTION 'The At-risk value must be at most the Watch value';
  END IF;
  IF v_unit IN ('count', 'percent', 'ratio') AND (p_watch < 0 OR p_at_risk < 0) THEN
    RAISE EXCEPTION 'Values cannot be negative';
  END IF;

  UPDATE public.early_warning_signals
     SET is_enabled = p_enabled, default_watch = p_watch, default_at_risk = p_at_risk,
         updated_by_admin = v_admin, updated_at = NOW()
   WHERE signal_code = p_signal_code;

  PERFORM admin.log_admin_action(v_admin, 'early_warning.signal_updated', 'early_warning_signal', NULL,
                                 jsonb_build_object('reason', p_reason, 'signal_code', p_signal_code),
                                 v_before,
                                 jsonb_build_object('is_enabled', p_enabled, 'default_watch', p_watch, 'default_at_risk', p_at_risk));
  RETURN jsonb_build_object('signal_code', p_signal_code, 'is_enabled', p_enabled, 'default_watch', p_watch, 'default_at_risk', p_at_risk);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_early_warning_signals(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_early_warning_set_signal(TEXT, BOOLEAN, NUMERIC, NUMERIC, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_early_warning_signals(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_early_warning_set_signal(TEXT, BOOLEAN, NUMERIC, NUMERIC, TEXT, UUID) TO authenticated, service_role;

-- ── Navigation: System › Early Warning Defaults ──────────────────────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2831-4a1a-9c2a-1d7e5b928301'::uuid,
    'system-security:system:system:early-warning',
    'system-security:system',
    'item',
    'Early Warning Defaults',
    '/system/early-warning',
    ARRAY['/system/early-warning/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    197,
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
  ('admin.early_warning_signals.is_enabled', 'Signal switched on', 'Off stops this signal for every organisation and project, whatever their own settings say.', 'On', NULL, NULL, 'admin_system'),
  ('admin.early_warning_signals.default_watch', 'Watch at', 'The system default value at which this signal shows Watch. Organisations and projects can set their own.', '10 (working days of float)', 'For float, CPI and SPI a lower value is worse; for the others a higher value is worse.', NULL, 'admin_system'),
  ('admin.early_warning_signals.default_at_risk', 'At risk at', 'The system default value at which this signal shows At risk. Leave blank for signals that only ever show Watch.', '3 (working days of float)', 'Must be on the worse side of the Watch value.', NULL, 'admin_system'),
  ('admin.early_warning_signals.reason', 'Reason for the change', 'Why the default changes. Kept in the audit log.', 'Agreed with the product owner after the pilot', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v283 applied: early warning defaults admin RPCs, permissions, System › Early Warning Defaults'; END $$;

SELECT signal_code, is_enabled, default_watch, default_at_risk FROM public.early_warning_signals ORDER BY sort_order;
