-- ============================================================================
-- v293: Tracker sync — Admin controls (monorepo PRD/plan v1375, T11)
--
--   * Permissions: system.tracker_sync.view, system.tracker_sync.edit
--   * public.admin_tracker_defaults()                     the single row of public.tracker_settings
--   * public.admin_tracker_set_defaults(settings, reason) backup check minutes (15 / 30 / 60), token reminder days,
--                                                         tries before a send fails, items read per check
--   * public.admin_tracker_health()                       per organisation: connections by tracker and status, linked
--                                                         projects / tasks, failed / waiting sends, last check and
--                                                         success, nearest token expiry — no tokens, no task or item
--                                                         names; plus Simulator practice-tracker totals
--   * ID generation rules: public.tracker_connections (TCON), sim.tracker_connections (STCN)
--   * admin.nav_nodes: System › Tracker Sync (/system/tracker-sync), after Accounting Export
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files):
-- Admin reads and changes ONLY the single row of public.tracker_settings, and reads counts, statuses and times from
-- public.tracker_connections / public.tracker_project_links / public.tracker_item_links and totals from the sim
-- equivalents, only through these functions, gated by system.tracker_sync.view / .edit, reason required, audited in
-- admin.log_admin_action. Tokens (public.tracker_connection_tokens), webhook secrets, task and item names are never
-- returned.
-- Prerequisites: monorepo SQL v1760–v1761; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Run after monorepo v1764 and before monorepo v1765 (the seed connection gets its TCON reference).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.tracker_sync.view', 'View Tracker Sync', 'system', 'See the tracker sync defaults and the connection health list (no tokens or task names)'),
  ('system.tracker_sync.edit', 'Edit Tracker Sync', 'system', 'Change the tracker sync system defaults (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.tracker_sync.view'),
  ('super_admin', 'system.tracker_sync.edit'),
  ('system_admin', 'system.tracker_sync.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Defaults: read ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_tracker_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin SET row_security = off
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.tracker_sync.view', p_admin_user_id);
  RETURN jsonb_build_object(
    'defaults', (SELECT jsonb_build_object(
                   'check_minutes', s.check_minutes, 'pat_reminder_days', to_jsonb(s.pat_reminder_days),
                   'max_tries', s.max_tries, 'items_per_check', s.items_per_check, 'updated_at', s.updated_at,
                   'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
                   FROM public.tracker_settings s ORDER BY s.created_at LIMIT 1));
END;
$$;

-- ── Defaults: write ──────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_tracker_set_defaults(p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin SET row_security = off
AS $$
DECLARE
  v_admin   UUID := public.admin_require_public_site_permission('system.tracker_sync.edit', p_admin_user_id);
  v_minutes INT := (p_settings ->> 'check_minutes')::INT;
  v_tries   INT := (p_settings ->> 'max_tries')::INT;
  v_items   INT := (p_settings ->> 'items_per_check')::INT;
  v_days    INT[];
  v_before  JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF v_minutes IS NULL OR v_minutes NOT IN (15, 30, 60) THEN RAISE EXCEPTION 'The backup check runs every 15, 30 or 60 minutes'; END IF;
  IF v_tries IS NULL OR v_tries NOT BETWEEN 1 AND 10 THEN RAISE EXCEPTION 'Tries must be between 1 and 10'; END IF;
  IF v_items IS NULL OR v_items NOT BETWEEN 50 AND 2000 THEN RAISE EXCEPTION 'Items per check must be between 50 and 2000'; END IF;
  IF jsonb_typeof(p_settings -> 'pat_reminder_days') <> 'array' THEN RAISE EXCEPTION 'Give the reminder days as a list'; END IF;
  v_days := ARRAY(SELECT DISTINCT (d #>> '{}')::INT FROM jsonb_array_elements(p_settings -> 'pat_reminder_days') d ORDER BY 1 DESC);
  IF cardinality(v_days) NOT BETWEEN 1 AND 3 OR EXISTS (SELECT 1 FROM unnest(v_days) x WHERE x NOT BETWEEN 1 AND 60) THEN
    RAISE EXCEPTION 'Give one to three reminder days, each from 1 to 60';
  END IF;

  v_before := (SELECT to_jsonb(s) - 'id' - 'is_system' - 'updated_at' - 'updated_by_admin' - 'created_at'
                 FROM public.tracker_settings s ORDER BY s.created_at LIMIT 1);
  IF v_before IS NULL THEN
    INSERT INTO public.tracker_settings (is_system, check_minutes, pat_reminder_days, max_tries, items_per_check, updated_by_admin)
    VALUES (TRUE, v_minutes, v_days, v_tries, v_items, v_admin);
  ELSE
    UPDATE public.tracker_settings
       SET check_minutes = v_minutes, pat_reminder_days = v_days, max_tries = v_tries, items_per_check = v_items,
           updated_by_admin = v_admin, updated_at = NOW();
  END IF;
  PERFORM admin.log_admin_action(v_admin, 'tracker_sync.defaults_updated', 'tracker_settings', NULL,
                                 jsonb_build_object('reason', p_reason), v_before,
                                 (SELECT to_jsonb(s) - 'id' - 'is_system' - 'updated_at' - 'updated_by_admin' - 'created_at'
                                    FROM public.tracker_settings s ORDER BY s.created_at LIMIT 1));
  RETURN public.admin_tracker_defaults(p_admin_user_id);
END;
$$;

-- ── Health list (no tokens or names) ─────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_tracker_health(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.tracker_sync.view', p_admin_user_id);
  RETURN jsonb_build_object(
    'organisations', COALESCE((
      SELECT jsonb_agg(r ORDER BY lower(r ->> 'account_name'), r ->> 'account_id')
        FROM (
          SELECT jsonb_build_object(
                   'account_id', a.id,
                   'account_name', COALESCE(a.account_display_name, a.account_name, a.company_name),
                   'connections', count(c.id),
                   'jira_cloud', count(c.id) FILTER (WHERE c.provider = 'jira_cloud'),
                   'azure_devops', count(c.id) FILTER (WHERE c.provider = 'azure_devops'),
                   'connected', count(c.id) FILTER (WHERE c.status = 'connected'),
                   'needs_attention', count(c.id) FILTER (WHERE c.status IN ('needs_attention', 'needs_token')),
                   'not_connected', count(c.id) FILTER (WHERE c.status = 'pending'),
                   'paused', count(c.id) FILTER (WHERE c.status = 'paused'),
                   'projects', (SELECT count(*) FROM public.tracker_project_links l JOIN public.tracker_connections x ON x.id = l.connection_id
                                 WHERE x.scope_id = a.id),
                   'linked_tasks', (SELECT count(*) FROM public.tracker_item_links i WHERE i.scope_id = a.id AND i.state = 'linked'),
                   'waiting', (SELECT count(*) FROM public.tracker_item_links i WHERE i.scope_id = a.id AND i.state <> 'unlinked' AND i.send_state = 'waiting'),
                   'failed', (SELECT count(*) FROM public.tracker_item_links i WHERE i.scope_id = a.id AND i.state <> 'unlinked' AND i.send_state = 'failed'),
                   'last_check_at', max(c.last_check_at),
                   'last_success_at', max(c.last_success_at),
                   'next_token_expiry', min(c.pat_expires_on) FILTER (WHERE c.provider = 'azure_devops')) AS r
            FROM public.accounts a
            JOIN public.tracker_connections c ON c.scope_id = a.id AND c.status <> 'removed'
           GROUP BY a.id) q), '[]'::jsonb),
    'simulator', jsonb_build_object(
      'learners', (SELECT count(DISTINCT c.scope_id) FROM sim.tracker_connections c WHERE c.status <> 'removed'),
      'projects', (SELECT count(*) FROM sim.tracker_project_links),
      'linked_tasks', (SELECT count(*) FROM sim.tracker_item_links i WHERE i.state = 'linked')));
END;
$$;

REVOKE ALL ON FUNCTION public.admin_tracker_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_tracker_set_defaults(JSONB, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_tracker_health(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_tracker_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_tracker_set_defaults(JSONB, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_tracker_health(UUID) TO authenticated, service_role;

-- ── ID generation rules (rule 16.2) ──────────────────────────────────────────
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('public.tracker_connections', 'TCON', 'TRKC', 'Tracker sync connections (Jira / Azure DevOps)'),
      ('sim.tracker_connections', 'STCN', 'STRK', 'Simulator practice tracker connections')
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
      RAISE NOTICE 'v293: % rule skipped (table missing or rule already exists)', r.target;
    END IF;
  END LOOP;
END $$;

-- ── Navigation: System › Tracker Sync (after Accounting Export) ──────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2931-4a1a-9c2a-1d7e5b929301'::uuid,
    'system-security:system:system:tracker-sync',
    'system-security:system',
    'item',
    'Tracker Sync',
    '/system/tracker-sync',
    ARRAY['/system/tracker-sync/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    206,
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
  ('admin.tracker_settings.check_minutes', 'Backup check every (minutes)', 'How often each tracker is asked for changes, in case a live update (webhook) was missed or could not be set up.', '15', 'Choose 15, 30 or 60 minutes.', 'Shorter checks mean fresher progress but more requests to each tracker.', 'admin_system'),
  ('admin.tracker_settings.pat_reminder_days', 'Token reminder days', 'How many days before an Azure DevOps token expires its organisation''s admins are reminded.', '14, 3', 'One to three whole numbers from 1 to 60, separated by commas.', NULL, 'admin_system'),
  ('admin.tracker_settings.max_tries', 'Tries before a send fails', 'How many times a task is sent again, with growing waits, before it is marked Failed for the project manager to look at.', '5', 'Whole number from 1 to 10.', 'Applies to every organisation.', 'admin_system'),
  ('admin.tracker_settings.items_per_check', 'Items read per check', 'The most changed items read from one tracker in one backup check. More are read at the next check.', '500', 'Whole number from 50 to 2000.', NULL, 'admin_system'),
  ('admin.tracker_settings.reason', 'Reason for the change', 'Why the change is made. Kept in the audit log.', 'Teams asked for fresher progress', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v293 applied: tracker sync admin RPCs, permissions, ID rules, System › Tracker Sync'; END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('public.tracker_connections', 'sim.tracker_connections');
