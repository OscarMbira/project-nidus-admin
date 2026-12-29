-- ============================================================================
-- v280: Module access — Admin controls (monorepo PRD/plan v1363 Step 0, D6 / D7 / D8)
--
--   * Permissions: system.modules.view, system.modules.edit
--   * admin.feature_flags 'module.<code>' for the twelve differentiator modules — all OFF (D6)
--   * public.admin_module_access_overview()                                  modules, flag state, counts
--   * public.admin_module_access_detail(code)                                plan grid + organisation overrides
--   * public.admin_module_set_flag(code, on, reason)                         the module's feature flag
--   * public.admin_module_set_plan_setting(code, plan, included, allowance, reason)
--   * public.admin_module_set_override(code, account, on, reason)            early access / switch off one organisation
--   * public.admin_module_remove_override(code, account, reason)
--   * public.admin_module_search_accounts(search)                            organisation picker
--   * admin.nav_nodes: System › Modules (/system/modules)
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files, like v227/v242):
-- Admin writes public.module_access_plan_settings and public.module_access_overrides ONLY through these
-- SECURITY DEFINER RPCs, gated by the permissions above, reason required, audited in admin.log_admin_action.
-- Platform, Simulator and Planner read admin.feature_flags 'module.*' only inside the monorepo SQL v1684
-- functions (read-only).
-- Prerequisites: monorepo SQL v1684; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.modules.view', 'View Modules', 'system', 'See which add-on modules are on, which plans include them and which organisations have early access'),
  ('system.modules.edit', 'Edit Modules', 'system', 'Switch add-on modules on or off, change plan settings and organisation early access (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.modules.view'),
  ('super_admin', 'system.modules.edit'),
  ('system_admin', 'system.modules.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Flags: one per module, OFF (D6) ─────────────────────────────────────────
INSERT INTO admin.feature_flags (flag_key, flag_name, description, applies_to, is_enabled, updated_at)
SELECT 'module.' || m.module_code, 'Module: ' || m.label,
       'Switches the ' || m.label || ' module on for every organisation whose plan includes it (System › Modules). Organisations with early access see it while this is off.',
       'both', FALSE, NOW()
  FROM public.module_access_modules m
 WHERE NOT EXISTS (SELECT 1 FROM admin.feature_flags f WHERE f.flag_key = 'module.' || m.module_code);

-- ── Read ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_module_access_overview(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.modules.view', p_admin_user_id);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'module_code', m.module_code,
             'label', m.label,
             'description', m.description,
             'apps', to_jsonb(m.apps),
             'is_active', m.is_active,
             'flag_enabled', COALESCE((SELECT f.is_enabled FROM admin.feature_flags f WHERE f.flag_key = 'module.' || m.module_code), FALSE),
             'plans_included', (SELECT count(*) FROM public.module_access_plan_settings s WHERE s.module_code = m.module_code AND s.included),
             'early_access_count', (SELECT count(*) FROM public.module_access_overrides o WHERE o.module_code = m.module_code AND o.is_enabled),
             'switched_off_count', (SELECT count(*) FROM public.module_access_overrides o WHERE o.module_code = m.module_code AND NOT o.is_enabled)
           ) ORDER BY m.sort_order, lower(m.label))
      FROM public.module_access_modules m
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_module_access_detail(p_module_code TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_module public.module_access_modules%ROWTYPE;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.modules.view', p_admin_user_id);
  SELECT * INTO v_module FROM public.module_access_modules WHERE module_code = p_module_code;
  IF NOT FOUND THEN RAISE EXCEPTION 'Module not found'; END IF;
  RETURN jsonb_build_object(
    'module_code', v_module.module_code,
    'label', v_module.label,
    'description', v_module.description,
    'apps', to_jsonb(v_module.apps),
    'created_at', v_module.created_at,
    'updated_at', v_module.updated_at,
    'flag_enabled', COALESCE((SELECT f.is_enabled FROM admin.feature_flags f WHERE f.flag_key = 'module.' || v_module.module_code), FALSE),
    'flag_updated_at', (SELECT f.updated_at FROM admin.feature_flags f WHERE f.flag_key = 'module.' || v_module.module_code),
    'plans', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'plan_key', k.plan_key,
               'label', k.label,
               'app', k.app,
               'is_paid', k.is_paid,
               'included', COALESCE(s.included, FALSE),
               'monthly_allowance', s.monthly_allowance,
               'updated_at', s.updated_at
             ) ORDER BY k.sort_order)
        FROM public.module_access_plan_keys k
        LEFT JOIN public.module_access_plan_settings s ON s.plan_key = k.plan_key AND s.module_code = v_module.module_code
       WHERE k.app = ANY (v_module.apps)
    ), '[]'::jsonb),
    'overrides', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'account_id', o.account_id,
               'account_name', COALESCE(a.account_display_name, a.account_name, a.company_name),
               'account_code', a.account_code,
               'is_enabled', o.is_enabled,
               'reason', o.reason,
               'created_at', o.created_at,
               'updated_at', o.updated_at
             ) ORDER BY lower(COALESCE(a.account_display_name, a.account_name, a.company_name)), o.created_at)
        FROM public.module_access_overrides o
        JOIN public.accounts a ON a.id = o.account_id
       WHERE o.module_code = v_module.module_code
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_module_search_accounts(p_search TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS TABLE (id UUID, account_name TEXT, account_code TEXT)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.modules.edit', p_admin_user_id);
  RETURN QUERY
    SELECT a.id, COALESCE(a.account_display_name, a.account_name, a.company_name)::text, a.account_code::text
      FROM public.accounts a
     WHERE COALESCE(a.is_deleted, FALSE) = FALSE
       AND (COALESCE(btrim(p_search), '') = ''
            OR COALESCE(a.account_display_name, a.account_name, a.company_name, '') ILIKE '%' || btrim(p_search) || '%'
            OR COALESCE(a.account_code, '') ILIKE '%' || btrim(p_search) || '%')
     ORDER BY lower(COALESCE(a.account_display_name, a.account_name, a.company_name)), a.created_at
     LIMIT 25;
END;
$$;

-- ── Write ────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_module_set_flag(
  p_module_code TEXT, p_enabled BOOLEAN, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.modules.edit', p_admin_user_id);
  v_label  TEXT;
  v_before BOOLEAN;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_enabled IS NULL THEN RAISE EXCEPTION 'Choose on or off'; END IF;
  v_label := (SELECT label FROM public.module_access_modules WHERE module_code = p_module_code);
  IF v_label IS NULL THEN RAISE EXCEPTION 'Module not found'; END IF;
  v_before := (SELECT is_enabled FROM admin.feature_flags WHERE flag_key = 'module.' || p_module_code);
  INSERT INTO admin.feature_flags (flag_key, flag_name, description, applies_to, is_enabled, updated_by, updated_at)
  VALUES ('module.' || p_module_code, 'Module: ' || v_label, 'Add-on module switch (System › Modules).', 'both', p_enabled, v_admin, NOW())
  ON CONFLICT (flag_key) DO UPDATE SET is_enabled = EXCLUDED.is_enabled, updated_by = v_admin, updated_at = NOW();
  PERFORM admin.log_admin_action(v_admin, CASE WHEN p_enabled THEN 'module.flag_on' ELSE 'module.flag_off' END,
                                 'module', NULL, jsonb_build_object('reason', p_reason, 'module_code', p_module_code),
                                 jsonb_build_object('is_enabled', v_before), jsonb_build_object('is_enabled', p_enabled));
  RETURN jsonb_build_object('module_code', p_module_code, 'flag_enabled', p_enabled);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_module_set_plan_setting(
  p_module_code TEXT, p_plan_key TEXT, p_included BOOLEAN, p_monthly_allowance INTEGER,
  p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.modules.edit', p_admin_user_id);
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_included IS NULL THEN RAISE EXCEPTION 'Choose included or not included'; END IF;
  IF p_monthly_allowance IS NOT NULL AND (p_monthly_allowance < 0 OR p_monthly_allowance > 1000000) THEN
    RAISE EXCEPTION 'The monthly allowance must be between 0 and 1,000,000, or blank for no limit';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.module_access_modules m JOIN public.module_access_plan_keys k ON k.app = ANY (m.apps)
                  WHERE m.module_code = p_module_code AND k.plan_key = p_plan_key) THEN
    RAISE EXCEPTION 'This plan does not belong to an app the module is offered in';
  END IF;
  v_before := (SELECT jsonb_build_object('included', included, 'monthly_allowance', monthly_allowance)
                 FROM public.module_access_plan_settings WHERE module_code = p_module_code AND plan_key = p_plan_key);
  INSERT INTO public.module_access_plan_settings (module_code, plan_key, included, monthly_allowance, updated_at, updated_by_admin)
  VALUES (p_module_code, p_plan_key, p_included, p_monthly_allowance, NOW(), v_admin)
  ON CONFLICT (module_code, plan_key) DO UPDATE SET included = EXCLUDED.included, monthly_allowance = EXCLUDED.monthly_allowance,
                                                    updated_at = NOW(), updated_by_admin = v_admin;
  PERFORM admin.log_admin_action(v_admin, 'module.plan_setting', 'module', NULL,
                                 jsonb_build_object('reason', p_reason, 'module_code', p_module_code, 'plan_key', p_plan_key),
                                 v_before, jsonb_build_object('included', p_included, 'monthly_allowance', p_monthly_allowance));
  RETURN jsonb_build_object('module_code', p_module_code, 'plan_key', p_plan_key, 'included', p_included, 'monthly_allowance', p_monthly_allowance);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_module_set_override(
  p_module_code TEXT, p_account_id UUID, p_enabled BOOLEAN, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.modules.edit', p_admin_user_id);
  v_before BOOLEAN;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_enabled IS NULL THEN RAISE EXCEPTION 'Choose on or off'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.module_access_modules WHERE module_code = p_module_code) THEN RAISE EXCEPTION 'Module not found'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.accounts WHERE id = p_account_id AND COALESCE(is_deleted, FALSE) = FALSE) THEN
    RAISE EXCEPTION 'Organisation not found';
  END IF;
  v_before := (SELECT is_enabled FROM public.module_access_overrides WHERE module_code = p_module_code AND account_id = p_account_id);
  INSERT INTO public.module_access_overrides (module_code, account_id, is_enabled, reason, updated_at, updated_by_admin)
  VALUES (p_module_code, p_account_id, p_enabled, btrim(p_reason), NOW(), v_admin)
  ON CONFLICT (module_code, account_id) DO UPDATE SET is_enabled = EXCLUDED.is_enabled, reason = EXCLUDED.reason,
                                                      updated_at = NOW(), updated_by_admin = v_admin;
  PERFORM admin.log_admin_action(v_admin, 'module.override_set', 'account', p_account_id,
                                 jsonb_build_object('reason', p_reason, 'module_code', p_module_code),
                                 jsonb_build_object('is_enabled', v_before), jsonb_build_object('is_enabled', p_enabled));
  RETURN jsonb_build_object('module_code', p_module_code, 'account_id', p_account_id, 'is_enabled', p_enabled);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_module_remove_override(
  p_module_code TEXT, p_account_id UUID, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.modules.edit', p_admin_user_id);
  v_before BOOLEAN;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  DELETE FROM public.module_access_overrides WHERE module_code = p_module_code AND account_id = p_account_id
  RETURNING is_enabled INTO v_before;
  IF v_before IS NULL THEN RAISE EXCEPTION 'This organisation has no override for this module'; END IF;
  PERFORM admin.log_admin_action(v_admin, 'module.override_removed', 'account', p_account_id,
                                 jsonb_build_object('reason', p_reason, 'module_code', p_module_code),
                                 jsonb_build_object('is_enabled', v_before), NULL);
  RETURN jsonb_build_object('module_code', p_module_code, 'account_id', p_account_id, 'removed', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_module_set_flag(TEXT, BOOLEAN, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_module_set_plan_setting(TEXT, TEXT, BOOLEAN, INTEGER, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_module_set_override(TEXT, UUID, BOOLEAN, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_module_remove_override(TEXT, UUID, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_module_access_overview(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_module_access_detail(TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_module_search_accounts(TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_module_set_flag(TEXT, BOOLEAN, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_module_set_plan_setting(TEXT, TEXT, BOOLEAN, INTEGER, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_module_set_override(TEXT, UUID, BOOLEAN, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_module_remove_override(TEXT, UUID, TEXT, UUID) TO authenticated, service_role;

-- ── Navigation: System › Modules ─────────────────────────────────────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2801-4a1a-9c2a-1d7e5b928001'::uuid,
    'system-security:system:system:modules',
    'system-security:system',
    'item',
    'Modules',
    '/system/modules',
    ARRAY['/system/modules/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    196,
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
  ('admin.module_access.flag_enabled', 'Module switched on', 'Turns the module on for every organisation whose plan includes it. Organisations given early access see it even while this is off.', 'Off while the module is tested with two early-access organisations', NULL, NULL, 'admin_system'),
  ('admin.module_access.included', 'Included in plan', 'Whether organisations (or Simulator learners) on this plan can use the module once it is switched on.', 'Included in Professional, not in the trial', NULL, NULL, 'admin_system'),
  ('admin.module_access.monthly_allowance', 'Monthly allowance', 'How many uses (for example messages) the plan gets each month. Leave blank for no limit.', '500', 'Whole number from 0 to 1,000,000, or blank.', NULL, 'admin_system'),
  ('admin.module_access.account_id', 'Organisation', 'The organisation this early-access setting applies to.', 'Example Freight Ltd', NULL, NULL, 'admin_system'),
  ('admin.module_access.override_enabled', 'Access for this organisation', 'On gives the organisation the module even if the module is switched off or its plan does not include it. Off hides it from them even when it is on.', 'On — early access for a pilot customer', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v280 applied: module access admin RPCs, permissions, twelve module flags (off), System › Modules'; END $$;

-- Check: the twelve module flags, all off.
SELECT flag_key, is_enabled FROM admin.feature_flags WHERE flag_key LIKE 'module.%' ORDER BY flag_key;
