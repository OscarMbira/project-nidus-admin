-- ============================================================================
-- v289: Client and donor portal with evidence — Admin controls (monorepo PRD/plan v1371, P8)
--
--   * Permissions: system.portal_evidence.view, system.portal_evidence.edit
--   * public.admin_portal_defaults()                     system guest limits + how many organisations set their own
--   * public.admin_portal_set_defaults(settings, reason)  system defaults and maximums for portal guests
--   * ID generation rules: public.portal_evidence_items (PEV), sim.portal_evidence_items (SPEV),
--                          public.portal_signoffs (PSO), sim.portal_signoffs (SPSO)
--   * admin.nav_nodes: System › Portal Defaults (/system/portal-defaults), next to Messaging & Approvals
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files):
-- Admin reads and writes ONLY the system defaults row (account_id IS NULL) of public.portal_settings, and reads the
-- number of organisation rows — only through these functions, gated by system.portal_evidence.view / .edit, reason
-- required, audited in admin.log_admin_action. Guests, evidence, sign-offs and portal content are never returned.
-- Prerequisites: monorepo SQL v1724–v1729; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.portal_evidence.view', 'View Portal Defaults', 'system', 'See the system defaults and maximums for client / donor portal guests'),
  ('system.portal_evidence.edit', 'Edit Portal Defaults', 'system', 'Change the system defaults and maximums for client / donor portal guests (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.portal_evidence.view'),
  ('super_admin', 'system.portal_evidence.edit'),
  ('system_admin', 'system.portal_evidence.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Read ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_portal_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_defaults JSONB;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.portal_evidence.view', p_admin_user_id);
  v_defaults := (SELECT jsonb_build_object(
                   'invite_days_default', s.invite_days_default, 'invite_days_max', s.invite_days_max,
                   'code_minutes', s.code_minutes, 'code_tries', s.code_tries, 'visit_hours', s.visit_hours,
                   'max_guests', s.max_guests, 'reminder_working_days', s.reminder_working_days,
                   'created_at', s.created_at, 'updated_at', s.updated_at, 'updated_by_admin', s.updated_by_admin,
                   'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
                   FROM public.portal_settings s WHERE s.account_id IS NULL LIMIT 1);
  RETURN jsonb_build_object(
    'defaults', COALESCE(v_defaults, jsonb_build_object('invite_days_default', 90, 'invite_days_max', 365, 'code_minutes', 10,
                                                        'code_tries', 5, 'visit_hours', 8, 'max_guests', 25, 'reminder_working_days', 5)),
    'organisation_overrides', (SELECT count(*) FROM public.portal_settings s WHERE s.account_id IS NOT NULL));
END;
$$;

-- ── Write ────────────────────────────────────────────────────────────────────
-- invite_days_max, code_minutes, code_tries, visit_hours and max_guests are also the highest values an organisation
-- may set for itself.
CREATE OR REPLACE FUNCTION public.admin_portal_set_defaults(p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.portal_evidence.edit', p_admin_user_id);
  v_inv    INT := (p_settings ->> 'invite_days_default')::INT;
  v_max    INT := (p_settings ->> 'invite_days_max')::INT;
  v_min    INT := (p_settings ->> 'code_minutes')::INT;
  v_tries  INT := (p_settings ->> 'code_tries')::INT;
  v_hours  INT := (p_settings ->> 'visit_hours')::INT;
  v_guests INT := (p_settings ->> 'max_guests')::INT;
  v_rem    INT := (p_settings ->> 'reminder_working_days')::INT;
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF v_max IS NULL OR v_max < 1 OR v_max > 365 THEN RAISE EXCEPTION 'Longest invitation must be between 1 and 365 days'; END IF;
  IF v_inv IS NULL OR v_inv < 1 OR v_inv > v_max THEN RAISE EXCEPTION 'Invitation length must be between 1 day and the longest invitation'; END IF;
  IF v_min IS NULL OR v_min < 5 OR v_min > 30 THEN RAISE EXCEPTION 'Code valid for must be between 5 and 30 minutes'; END IF;
  IF v_tries IS NULL OR v_tries < 3 OR v_tries > 10 THEN RAISE EXCEPTION 'Code tries must be between 3 and 10'; END IF;
  IF v_hours IS NULL OR v_hours < 1 OR v_hours > 24 THEN RAISE EXCEPTION 'Visit length must be between 1 and 24 hours'; END IF;
  IF v_guests IS NULL OR v_guests < 1 OR v_guests > 200 THEN RAISE EXCEPTION 'Guests per portal must be between 1 and 200'; END IF;
  IF v_rem IS NULL OR v_rem < 1 OR v_rem > 30 THEN RAISE EXCEPTION 'Reminder after must be between 1 and 30 working days'; END IF;
  v_before := (SELECT to_jsonb(s) - 'id' - 'account_id' - 'created_at' - 'updated_at' - 'updated_by' - 'updated_by_admin'
                 FROM public.portal_settings s WHERE s.account_id IS NULL LIMIT 1);
  IF v_before IS NULL THEN
    INSERT INTO public.portal_settings (account_id, invite_days_default, invite_days_max, code_minutes, code_tries,
                                        visit_hours, max_guests, reminder_working_days, updated_by_admin)
    VALUES (NULL, v_inv, v_max, v_min, v_tries, v_hours, v_guests, v_rem, v_admin);
  ELSE
    UPDATE public.portal_settings
       SET invite_days_default = v_inv, invite_days_max = v_max, code_minutes = v_min, code_tries = v_tries,
           visit_hours = v_hours, max_guests = v_guests, reminder_working_days = v_rem,
           updated_by = NULL, updated_by_admin = v_admin, updated_at = NOW()
     WHERE account_id IS NULL;
  END IF;
  PERFORM admin.log_admin_action(v_admin, 'portal_evidence.defaults_updated', 'portal_settings', NULL,
                                 jsonb_build_object('reason', p_reason), v_before,
                                 jsonb_build_object('invite_days_default', v_inv, 'invite_days_max', v_max, 'code_minutes', v_min,
                                                    'code_tries', v_tries, 'visit_hours', v_hours, 'max_guests', v_guests,
                                                    'reminder_working_days', v_rem));
  RETURN public.admin_portal_defaults(p_admin_user_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_portal_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_portal_set_defaults(JSONB, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_portal_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_portal_set_defaults(JSONB, TEXT, UUID) TO authenticated, service_role;

-- ── ID generation rules (rule 16.2) ──────────────────────────────────────────
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('public.portal_evidence_items', 'PEV', 'PEVI', 'Client portal evidence items'),
      ('sim.portal_evidence_items', 'SPEV', 'SPEI', 'Simulator client portal evidence items'),
      ('public.portal_signoffs', 'PSO', 'PSOF', 'Client portal milestone sign-offs'),
      ('sim.portal_signoffs', 'SPSO', 'SPSF', 'Simulator client portal milestone sign-offs')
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
      RAISE NOTICE 'v289: % rule skipped (table missing or rule already exists)', r.target;
    END IF;
  END LOOP;
END $$;

-- ── Navigation: System › Portal Defaults (after Messaging & Approvals) ────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2891-4a1a-9c2a-1d7e5b928901'::uuid,
    'system-security:system:system:portal-defaults',
    'system-security:system',
    'item',
    'Portal Defaults',
    '/system/portal-defaults',
    ARRAY['/system/portal-defaults/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    202,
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
  ('admin.portal_settings.invite_days_default', 'Invitation length (days)', 'How long a new guest''s personal link works by default. Organisations can set their own, up to the longest invitation.', '90', 'Whole days, up to the longest invitation.', NULL, 'admin_system'),
  ('admin.portal_settings.invite_days_max', 'Longest invitation (days)', 'The longest a guest''s personal link may work before it must be renewed. No organisation can go above it.', '365', 'Whole days from 1 to 365.', NULL, 'admin_system'),
  ('admin.portal_settings.code_minutes', 'Code valid for (minutes)', 'How long each emailed 6-digit sign-in code works. Also the most an organisation may set.', '10', 'From 5 to 30 minutes.', NULL, 'admin_system'),
  ('admin.portal_settings.code_tries', 'Code tries', 'Wrong codes allowed before the guest must ask for a new one. Also the most an organisation may set.', '5', 'From 3 to 10.', NULL, 'admin_system'),
  ('admin.portal_settings.visit_hours', 'Visit length (hours)', 'How long a guest stays signed in after entering a code. Also the most an organisation may set.', '8', 'From 1 to 24 hours.', NULL, 'admin_system'),
  ('admin.portal_settings.max_guests', 'Guests per portal', 'The most active guests one portal can have. Also the most an organisation may set.', '25', 'From 1 to 200.', NULL, 'admin_system'),
  ('admin.portal_settings.reminder_working_days', 'Reminder after (working days)', 'Guests are reminded once when a milestone sign-off has waited this many working days.', '5', 'From 1 to 30 working days. Saturdays and Sundays are not counted.', NULL, 'admin_system'),
  ('admin.portal_settings.reason', 'Reason for the change', 'Why the change is made. Kept in the audit log.', 'Shorter visits agreed with the security review', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v289 applied: portal defaults admin RPCs, permissions, ID rules, System › Portal Defaults'; END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('public.portal_evidence_items', 'sim.portal_evidence_items', 'public.portal_signoffs', 'sim.portal_signoffs');
