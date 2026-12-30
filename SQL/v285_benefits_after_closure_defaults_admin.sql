-- ============================================================================
-- v285: Benefits After Closure defaults — Admin controls (monorepo PRD/plan v1368, B7)
--
--   * Permissions: system.benefits_after_closure.view, system.benefits_after_closure.edit
--   * public.admin_benefits_after_closure_defaults()                   the system defaults + organisation override count
--   * public.admin_benefits_after_closure_set_defaults(months, lead, escalation, reason)
--   * admin.nav_nodes: System › Benefits After Closure Defaults (/system/benefits-after-closure)
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files, like v284):
-- Admin writes ONLY the defaults row (account_id IS NULL) of public.benefits_after_closure_settings, ONLY through
-- admin_benefits_after_closure_set_defaults, gated by system.benefits_after_closure.edit, reason required, audited
-- in admin.log_admin_action. Organisation rows stay with each organisation's PMO admin in Platform.
-- Prerequisites: monorepo SQL v1705; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.benefits_after_closure.view', 'View Benefits After Closure Defaults', 'system', 'See the system defaults for tracking benefits after a project closes'),
  ('system.benefits_after_closure.edit', 'Edit Benefits After Closure Defaults', 'system', 'Change the system defaults for tracking benefits after a project closes (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.benefits_after_closure.view'),
  ('super_admin', 'system.benefits_after_closure.edit'),
  ('system_admin', 'system.benefits_after_closure.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Read ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_benefits_after_closure_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_row JSONB;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.benefits_after_closure.view', p_admin_user_id);
  v_row := (SELECT jsonb_build_object(
              'review_by_months', s.review_by_months,
              'lead_days', s.lead_days,
              'escalation_days', s.escalation_days,
              'created_at', s.created_at,
              'updated_at', s.updated_at,
              'updated_by_admin', s.updated_by_admin,
              'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
              FROM public.benefits_after_closure_settings s WHERE s.account_id IS NULL LIMIT 1);
  RETURN COALESCE(v_row, jsonb_build_object('review_by_months', 12, 'lead_days', 7, 'escalation_days', 14))
         || jsonb_build_object('organisation_overrides',
              (SELECT count(*) FROM public.benefits_after_closure_settings s WHERE s.account_id IS NOT NULL));
END;
$$;

-- ── Write ────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_benefits_after_closure_set_defaults(
  p_review_by_months INT, p_lead_days INT, p_escalation_days INT, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.benefits_after_closure.edit', p_admin_user_id);
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_review_by_months IS NULL OR p_review_by_months < 1 OR p_review_by_months > 120 THEN
    RAISE EXCEPTION 'Review tracking after must be between 1 and 120 months';
  END IF;
  IF p_lead_days IS NULL OR p_lead_days < 0 OR p_lead_days > 60 THEN
    RAISE EXCEPTION 'Remind owners before must be between 0 and 60 days';
  END IF;
  IF p_escalation_days IS NULL OR p_escalation_days < 1 OR p_escalation_days > 120 THEN
    RAISE EXCEPTION 'Tell the PMO after must be between 1 and 120 days';
  END IF;

  v_before := (SELECT jsonb_build_object('review_by_months', s.review_by_months, 'lead_days', s.lead_days,
                                         'escalation_days', s.escalation_days)
                 FROM public.benefits_after_closure_settings s WHERE s.account_id IS NULL LIMIT 1);

  IF v_before IS NULL THEN
    INSERT INTO public.benefits_after_closure_settings (account_id, review_by_months, lead_days, escalation_days, updated_by_admin)
    VALUES (NULL, p_review_by_months, p_lead_days, p_escalation_days, v_admin);
  ELSE
    UPDATE public.benefits_after_closure_settings
       SET review_by_months = p_review_by_months, lead_days = p_lead_days, escalation_days = p_escalation_days,
           updated_by = NULL, updated_by_admin = v_admin, updated_at = NOW()
     WHERE account_id IS NULL;
  END IF;

  PERFORM admin.log_admin_action(v_admin, 'benefits_after_closure.defaults_updated', 'benefits_after_closure_settings', NULL,
                                 jsonb_build_object('reason', p_reason),
                                 v_before,
                                 jsonb_build_object('review_by_months', p_review_by_months, 'lead_days', p_lead_days,
                                                    'escalation_days', p_escalation_days));
  RETURN public.admin_benefits_after_closure_defaults(p_admin_user_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_benefits_after_closure_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_benefits_after_closure_set_defaults(INT, INT, INT, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_benefits_after_closure_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_benefits_after_closure_set_defaults(INT, INT, INT, TEXT, UUID) TO authenticated, service_role;

-- ── Navigation: System › Benefits After Closure Defaults ─────────────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2851-4a1a-9c2a-1d7e5b928501'::uuid,
    'system-security:system:system:benefits-after-closure',
    'system-security:system',
    'item',
    'Benefits After Closure Defaults',
    '/system/benefits-after-closure',
    ARRAY['/system/benefits-after-closure/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    199,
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
  ('admin.benefits_after_closure_settings.review_by_months', 'Review tracking after (months)', 'The system default for how many months after closure the review-by date is set when benefits are handed over. Organisations can set their own.', '12', 'A whole number from 1 to 120.', NULL, 'admin_system'),
  ('admin.benefits_after_closure_settings.lead_days', 'Remind owners before (days)', 'The system default for how many days before a measurement is due the benefit owner is reminded. A second reminder is sent on the day.', '7', 'A whole number from 0 to 60.', NULL, 'admin_system'),
  ('admin.benefits_after_closure_settings.escalation_days', 'Tell the PMO after (days)', 'The system default for how many days after a missed due date the PMO is told.', '14', 'A whole number from 1 to 120.', NULL, 'admin_system'),
  ('admin.benefits_after_closure_settings.reason', 'Reason for the change', 'Why the default changes. Kept in the audit log.', 'Agreed with the product owner after the pilot', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v285 applied: benefits after closure defaults admin RPCs, permissions, System › Benefits After Closure Defaults'; END $$;

SELECT review_by_months, lead_days, escalation_days FROM public.benefits_after_closure_settings WHERE account_id IS NULL;
