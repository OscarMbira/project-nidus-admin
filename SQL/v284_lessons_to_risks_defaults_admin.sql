-- ============================================================================
-- v284: Lessons to Risks defaults — Admin controls (monorepo PRD/plan v1367, L11)
--
--   * Permissions: system.lessons_to_risks.view, system.lessons_to_risks.edit
--   * public.admin_lessons_to_risks_defaults()                     the system defaults + organisation override count
--   * public.admin_lessons_to_risks_set_defaults(max, min, threshold, prompt, reason)
--   * admin.nav_nodes: System › Lessons to Risks Defaults (/system/lessons-to-risks)
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files, like v283):
-- Admin writes ONLY the defaults row (account_id IS NULL) of public.lessons_to_risks_settings, ONLY through
-- admin_lessons_to_risks_set_defaults, gated by system.lessons_to_risks.edit, reason required, audited in
-- admin.log_admin_action. Organisation rows stay with each organisation's PMO admin in Platform / Simulator.
-- Prerequisites: monorepo SQL v1699; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.lessons_to_risks.view', 'View Lessons to Risks Defaults', 'system', 'See the system defaults used to suggest risks from earlier lessons'),
  ('system.lessons_to_risks.edit', 'Edit Lessons to Risks Defaults', 'system', 'Change the system defaults used to suggest risks from earlier lessons (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.lessons_to_risks.view'),
  ('super_admin', 'system.lessons_to_risks.edit'),
  ('system_admin', 'system.lessons_to_risks.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Read ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_lessons_to_risks_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_row JSONB;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.lessons_to_risks.view', p_admin_user_id);
  v_row := (SELECT jsonb_build_object(
              'max_suggestions', s.max_suggestions,
              'min_score', s.min_score,
              'promote_threshold', s.promote_threshold,
              'prompt_after_create', s.prompt_after_create,
              'created_at', s.created_at,
              'updated_at', s.updated_at)
              FROM public.lessons_to_risks_settings s WHERE s.account_id IS NULL LIMIT 1);
  RETURN COALESCE(v_row, jsonb_build_object('max_suggestions', 10, 'min_score', 0.35, 'promote_threshold', 3, 'prompt_after_create', TRUE))
         || jsonb_build_object('organisation_overrides',
              (SELECT count(*) FROM public.lessons_to_risks_settings s WHERE s.account_id IS NOT NULL));
END;
$$;

-- ── Write ────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_lessons_to_risks_set_defaults(
  p_max INT, p_min NUMERIC, p_threshold INT, p_prompt BOOLEAN, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.lessons_to_risks.edit', p_admin_user_id);
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_max IS NULL OR p_max < 1 OR p_max > 50 THEN RAISE EXCEPTION 'Number of suggestions must be between 1 and 50'; END IF;
  IF p_min IS NULL OR p_min < 0 OR p_min > 1 THEN RAISE EXCEPTION 'Minimum match must be between 0 and 1'; END IF;
  IF p_threshold IS NULL OR p_threshold < 1 OR p_threshold > 100 THEN RAISE EXCEPTION 'Promotion threshold must be between 1 and 100'; END IF;
  IF p_prompt IS NULL THEN RAISE EXCEPTION 'Choose on or off for the notice'; END IF;

  v_before := (SELECT jsonb_build_object('max_suggestions', s.max_suggestions, 'min_score', s.min_score,
                                         'promote_threshold', s.promote_threshold, 'prompt_after_create', s.prompt_after_create)
                 FROM public.lessons_to_risks_settings s WHERE s.account_id IS NULL LIMIT 1);

  IF v_before IS NULL THEN
    INSERT INTO public.lessons_to_risks_settings (account_id, max_suggestions, min_score, promote_threshold, prompt_after_create)
    VALUES (NULL, p_max, p_min, p_threshold, p_prompt);
  ELSE
    UPDATE public.lessons_to_risks_settings
       SET max_suggestions = p_max, min_score = p_min, promote_threshold = p_threshold,
           prompt_after_create = p_prompt, updated_by = NULL, updated_at = NOW()
     WHERE account_id IS NULL;
  END IF;

  PERFORM admin.log_admin_action(v_admin, 'lessons_to_risks.defaults_updated', 'lessons_to_risks_settings', NULL,
                                 jsonb_build_object('reason', p_reason),
                                 v_before,
                                 jsonb_build_object('max_suggestions', p_max, 'min_score', p_min,
                                                    'promote_threshold', p_threshold, 'prompt_after_create', p_prompt));
  RETURN public.admin_lessons_to_risks_defaults(p_admin_user_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_lessons_to_risks_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_lessons_to_risks_set_defaults(INT, NUMERIC, INT, BOOLEAN, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_lessons_to_risks_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_lessons_to_risks_set_defaults(INT, NUMERIC, INT, BOOLEAN, TEXT, UUID) TO authenticated, service_role;

-- ── Navigation: System › Lessons to Risks Defaults ───────────────────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2841-4a1a-9c2a-1d7e5b928401'::uuid,
    'system-security:system:system:lessons-to-risks',
    'system-security:system',
    'item',
    'Lessons to Risks Defaults',
    '/system/lessons-to-risks',
    ARRAY['/system/lessons-to-risks/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    198,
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
  ('admin.lessons_to_risks_settings.max_suggestions', 'Number of suggestions', 'The system default for the most lessons suggested on one project. Organisations can set their own.', '10', 'A whole number from 1 to 50.', NULL, 'admin_system'),
  ('admin.lessons_to_risks_settings.min_score', 'Minimum match', 'The system default for how close a lesson must be to a project before it is suggested. Higher shows fewer, closer lessons.', '0.35', 'A number from 0 to 1.', NULL, 'admin_system'),
  ('admin.lessons_to_risks_settings.promote_threshold', 'Suggest promoting after', 'The system default number of projects a lesson must become a risk on before the PMO is told to promote it.', '3', 'A whole number from 1 to 100.', NULL, 'admin_system'),
  ('admin.lessons_to_risks_settings.prompt_after_create', 'Notice after a project is created', 'The system default for showing a notice on a new project when earlier lessons match it.', 'On', NULL, NULL, 'admin_system'),
  ('admin.lessons_to_risks_settings.reason', 'Reason for the change', 'Why the default changes. Kept in the audit log.', 'Agreed with the product owner after the pilot', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v284 applied: lessons to risks defaults admin RPCs, permissions, System › Lessons to Risks Defaults'; END $$;

SELECT max_suggestions, min_score, promote_threshold, prompt_after_create FROM public.lessons_to_risks_settings WHERE account_id IS NULL;
