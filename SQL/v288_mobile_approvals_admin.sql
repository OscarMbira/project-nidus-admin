-- ============================================================================
-- v288: Approvals and updates on the move — Admin controls (monorepo PRD/plan v1370, M4, M7)
--
--   * Permissions: system.mobile_approvals.view, system.mobile_approvals.edit
--   * public.admin_mobile_approvals_overview()                      system defaults + provider settings (no secrets)
--   * public.admin_mobile_approvals_set_defaults(settings, reason)  system reminder working days
--   * public.admin_mobile_approvals_set_provider(settings, reason)  sender ids, WhatsApp template ids, test mode
--   * public.admin_mobile_approvals_usage(month)                    WhatsApp / SMS counts per organisation (no numbers,
--                                                                   no message text)
--   * public.admin_mobile_approvals_topup(account, amount, reason)  add messages to one organisation's month
--   * ID generation rules: public.project_status_updates (STU), sim.practice_project_status_updates (SSTU)
--   * admin.nav_nodes: System › Messaging & Approvals (/system/messaging-approvals)
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files):
-- Admin writes ONLY the defaults row (account_id IS NULL) of public.mobile_approvals_settings, the single row of
-- public.mobile_approvals_provider and top-up rows (kind 'topup') of public.mobile_approvals_ledger, and reads
-- message counts per organisation from public.mobile_approvals_messages / _ledger — only through these functions,
-- gated by system.mobile_approvals.view / .edit, reason required, audited in admin.log_admin_action. Phone numbers,
-- message text and record details are never returned. Provider secrets (Twilio account id and token) are Edge Function
-- secrets and never stored in the database.
-- Prerequisites: monorepo SQL v1717–v1720; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.mobile_approvals.view', 'View Messaging & Approvals', 'system', 'See approval message defaults, provider settings and WhatsApp / SMS usage per organisation'),
  ('system.mobile_approvals.edit', 'Edit Messaging & Approvals', 'system', 'Change approval message defaults and provider settings, and top up an organisation''s WhatsApp / SMS allowance (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.mobile_approvals.view'),
  ('super_admin', 'system.mobile_approvals.edit'),
  ('system_admin', 'system.mobile_approvals.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Read: defaults + provider ────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_mobile_approvals_overview(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_defaults JSONB;
  v_provider JSONB;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.mobile_approvals.view', p_admin_user_id);
  v_defaults := (SELECT jsonb_build_object(
                   'reminder_working_days', s.reminder_working_days,
                   'created_at', s.created_at,
                   'updated_at', s.updated_at,
                   'updated_by_admin', s.updated_by_admin,
                   'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
                   FROM public.mobile_approvals_settings s WHERE s.account_id IS NULL LIMIT 1);
  v_provider := (SELECT jsonb_build_object(
                   'provider', p.provider, 'test_mode', p.test_mode,
                   'whatsapp_from', p.whatsapp_from, 'sms_from', p.sms_from,
                   'template_waiting', p.template_waiting, 'template_reminder', p.template_reminder,
                   'template_code', p.template_code, 'status_callback_url', p.status_callback_url,
                   'created_at', p.created_at, 'updated_at', p.updated_at, 'updated_by_admin', p.updated_by_admin,
                   'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = p.updated_by_admin))
                   FROM public.mobile_approvals_provider p WHERE p.id = 1);
  RETURN jsonb_build_object(
    'defaults', COALESCE(v_defaults, jsonb_build_object('reminder_working_days', 2)),
    'provider', COALESCE(v_provider, jsonb_build_object('provider', 'twilio', 'test_mode', TRUE)),
    'organisations_messaging_on', (SELECT count(*) FROM public.mobile_approvals_settings s WHERE s.account_id IS NOT NULL AND s.messaging_enabled),
    'organisation_overrides', (SELECT count(*) FROM public.mobile_approvals_settings s WHERE s.account_id IS NOT NULL));
END;
$$;

-- ── Write: system defaults ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_mobile_approvals_set_defaults(
  p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.mobile_approvals.edit', p_admin_user_id);
  v_days   INT := (p_settings ->> 'reminder_working_days')::INT;
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF v_days IS NULL OR v_days < 1 OR v_days > 20 THEN RAISE EXCEPTION 'Remind after must be between 1 and 20 working days'; END IF;
  v_before := (SELECT jsonb_build_object('reminder_working_days', s.reminder_working_days)
                 FROM public.mobile_approvals_settings s WHERE s.account_id IS NULL LIMIT 1);
  IF v_before IS NULL THEN
    INSERT INTO public.mobile_approvals_settings (account_id, reminder_working_days, updated_by_admin)
    VALUES (NULL, v_days, v_admin);
  ELSE
    UPDATE public.mobile_approvals_settings
       SET reminder_working_days = v_days, updated_by = NULL, updated_by_admin = v_admin, updated_at = NOW()
     WHERE account_id IS NULL;
  END IF;
  PERFORM admin.log_admin_action(v_admin, 'mobile_approvals.defaults_updated', 'mobile_approvals_settings', NULL,
                                 jsonb_build_object('reason', p_reason), v_before,
                                 jsonb_build_object('reminder_working_days', v_days));
  RETURN public.admin_mobile_approvals_overview(p_admin_user_id);
END;
$$;

-- ── Write: provider settings (no secrets) ────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_mobile_approvals_set_provider(
  p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin    UUID := public.admin_require_public_site_permission('system.mobile_approvals.edit', p_admin_user_id);
  v_test     BOOLEAN := COALESCE((p_settings ->> 'test_mode')::BOOLEAN, TRUE);
  v_wa       TEXT := NULLIF(btrim(COALESCE(p_settings ->> 'whatsapp_from', '')), '');
  v_sms      TEXT := NULLIF(btrim(COALESCE(p_settings ->> 'sms_from', '')), '');
  v_t_wait   TEXT := NULLIF(btrim(COALESCE(p_settings ->> 'template_waiting', '')), '');
  v_t_rem    TEXT := NULLIF(btrim(COALESCE(p_settings ->> 'template_reminder', '')), '');
  v_t_code   TEXT := NULLIF(btrim(COALESCE(p_settings ->> 'template_code', '')), '');
  v_callback TEXT := NULLIF(btrim(COALESCE(p_settings ->> 'status_callback_url', '')), '');
  v_before   JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF v_wa IS NOT NULL AND v_wa !~ '^\+[1-9][0-9]{6,14}$' THEN
    RAISE EXCEPTION 'WhatsApp sender must be a number with its country code, for example +442079460100';
  END IF;
  IF v_sms IS NOT NULL AND v_sms !~ '^(\+[1-9][0-9]{6,14}|[A-Za-z0-9]{1,11}|MG[0-9a-fA-F]{32})$' THEN
    RAISE EXCEPTION 'SMS sender must be a number with its country code, a sender name of up to 11 letters or digits, or a messaging service id';
  END IF;
  IF v_t_wait IS NOT NULL AND v_t_wait !~ '^HX[0-9a-fA-F]{32}$' THEN RAISE EXCEPTION 'Waiting template id must look like HX followed by 32 letters or digits'; END IF;
  IF v_t_rem IS NOT NULL AND v_t_rem !~ '^HX[0-9a-fA-F]{32}$' THEN RAISE EXCEPTION 'Reminder template id must look like HX followed by 32 letters or digits'; END IF;
  IF v_t_code IS NOT NULL AND v_t_code !~ '^HX[0-9a-fA-F]{32}$' THEN RAISE EXCEPTION 'Code template id must look like HX followed by 32 letters or digits'; END IF;
  IF v_callback IS NOT NULL AND v_callback !~ '^https://' THEN RAISE EXCEPTION 'Status callback address must start with https://'; END IF;
  IF NOT v_test AND v_wa IS NULL AND v_sms IS NULL THEN
    RAISE EXCEPTION 'Set a WhatsApp or SMS sender before switching test mode off';
  END IF;

  v_before := (SELECT jsonb_build_object('test_mode', p.test_mode, 'whatsapp_from', p.whatsapp_from, 'sms_from', p.sms_from,
                                         'template_waiting', p.template_waiting, 'template_reminder', p.template_reminder,
                                         'template_code', p.template_code, 'status_callback_url', p.status_callback_url)
                 FROM public.mobile_approvals_provider p WHERE p.id = 1);
  INSERT INTO public.mobile_approvals_provider (id, provider, test_mode, whatsapp_from, sms_from, template_waiting,
                                                template_reminder, template_code, status_callback_url, updated_by_admin)
  VALUES (1, 'twilio', v_test, v_wa, v_sms, v_t_wait, v_t_rem, v_t_code, v_callback, v_admin)
  ON CONFLICT (id) DO UPDATE SET
    test_mode = EXCLUDED.test_mode, whatsapp_from = EXCLUDED.whatsapp_from, sms_from = EXCLUDED.sms_from,
    template_waiting = EXCLUDED.template_waiting, template_reminder = EXCLUDED.template_reminder,
    template_code = EXCLUDED.template_code, status_callback_url = EXCLUDED.status_callback_url,
    updated_by_admin = EXCLUDED.updated_by_admin, updated_at = NOW();
  PERFORM admin.log_admin_action(v_admin, 'mobile_approvals.provider_updated', 'mobile_approvals_provider', NULL,
                                 jsonb_build_object('reason', p_reason), v_before,
                                 jsonb_build_object('test_mode', v_test, 'whatsapp_from', v_wa, 'sms_from', v_sms,
                                                    'template_waiting', v_t_wait, 'template_reminder', v_t_rem,
                                                    'template_code', v_t_code, 'status_callback_url', v_callback));
  RETURN public.admin_mobile_approvals_overview(p_admin_user_id);
END;
$$;

-- ── Read: usage per organisation (counts only) ───────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_mobile_approvals_usage(p_month DATE DEFAULT NULL, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_month DATE := date_trunc('month', COALESCE(p_month, NOW()::DATE))::DATE;
  v_now   DATE := date_trunc('month', NOW())::DATE;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.mobile_approvals.view', p_admin_user_id);
  RETURN jsonb_build_object(
    'month', v_month,
    'organisations', COALESCE((
      SELECT jsonb_agg(r ORDER BY lower(r ->> 'account_name'), r ->> 'account_id')
        FROM (
          SELECT jsonb_build_object(
                   'account_id', a.id,
                   'account_name', COALESCE(a.account_display_name, a.account_name, a.company_name),
                   'messaging_enabled', COALESCE(s.messaging_enabled, FALSE),
                   -- The plan allowance is today's; earlier months show the top-ups and use recorded then.
                   'monthly', CASE WHEN v_month = v_now THEN (public.ma_allowance(a.id) ->> 'monthly')::INT END,
                   'topups', COALESCE((SELECT SUM(l.delta) FROM public.mobile_approvals_ledger l
                                        WHERE l.account_id = a.id AND l.month = v_month AND l.kind = 'topup'), 0),
                   'used', COALESCE((SELECT COUNT(*) FROM public.mobile_approvals_ledger l
                                      WHERE l.account_id = a.id AND l.month = v_month AND l.kind = 'message'), 0),
                   'left', CASE WHEN v_month = v_now THEN (public.ma_allowance(a.id) ->> 'left')::INT END,
                   'whatsapp', (SELECT COUNT(*) FROM public.mobile_approvals_messages m
                                 WHERE m.account_id = a.id AND m.channel = 'whatsapp' AND date_trunc('month', m.created_at)::DATE = v_month),
                   'sms', (SELECT COUNT(*) FROM public.mobile_approvals_messages m
                            WHERE m.account_id = a.id AND m.channel = 'sms' AND date_trunc('month', m.created_at)::DATE = v_month),
                   'failed', (SELECT COUNT(*) FROM public.mobile_approvals_messages m
                               WHERE m.account_id = a.id AND m.status = 'failed' AND date_trunc('month', m.created_at)::DATE = v_month),
                   'delivered', (SELECT COUNT(*) FROM public.mobile_approvals_messages m
                                  WHERE m.account_id = a.id AND m.status = 'delivered' AND date_trunc('month', m.created_at)::DATE = v_month)) AS r
            FROM public.accounts a
            LEFT JOIN public.mobile_approvals_settings s ON s.account_id = a.id
           WHERE COALESCE(s.messaging_enabled, FALSE)
              OR EXISTS (SELECT 1 FROM public.mobile_approvals_ledger l WHERE l.account_id = a.id AND l.month = v_month)
        ) x), '[]'::jsonb));
END;
$$;

-- ── Write: top-up (M7) ───────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_mobile_approvals_topup(
  p_account_id UUID, p_amount INT, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.mobile_approvals.edit', p_admin_user_id);
  v_month  DATE := date_trunc('month', NOW())::DATE;
  v_before JSONB;
  v_id     UUID := gen_random_uuid();
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_amount IS NULL OR p_amount < 1 OR p_amount > 100000 THEN RAISE EXCEPTION 'Messages to add must be between 1 and 100000'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.accounts a WHERE a.id = p_account_id) THEN RAISE EXCEPTION 'Organisation not found'; END IF;
  v_before := public.ma_allowance(p_account_id);
  INSERT INTO public.mobile_approvals_ledger (id, account_id, month, kind, delta, reason, admin_id)
  VALUES (v_id, p_account_id, v_month, 'topup', p_amount, left(btrim(p_reason), 500), v_admin);
  PERFORM admin.log_admin_action(v_admin, 'mobile_approvals.topup', 'mobile_approvals_ledger', v_id,
                                 jsonb_build_object('reason', p_reason, 'account_id', p_account_id, 'amount', p_amount),
                                 v_before, public.ma_allowance(p_account_id));
  RETURN public.ma_allowance(p_account_id) || jsonb_build_object('account_id', p_account_id, 'ledger_id', v_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_mobile_approvals_overview(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_mobile_approvals_set_defaults(JSONB, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_mobile_approvals_set_provider(JSONB, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_mobile_approvals_usage(DATE, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_mobile_approvals_topup(UUID, INT, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_mobile_approvals_overview(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_mobile_approvals_set_defaults(JSONB, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_mobile_approvals_set_provider(JSONB, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_mobile_approvals_usage(DATE, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_mobile_approvals_topup(UUID, INT, TEXT, UUID) TO authenticated, service_role;

-- ── ID generation rules (rule 16.2) ──────────────────────────────────────────
DO $$
BEGIN
  IF to_regclass('public.project_status_updates') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'public.project_status_updates') THEN
    PERFORM admin.create_id_generation_rule(
      'public.project_status_updates',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'STU' AND is_active = TRUE) THEN 'PSU' ELSE 'STU' END,
      'Project status updates (quick RAG + note from the phone)',
      '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  ELSE
    RAISE NOTICE 'v288: public.project_status_updates rule skipped (table missing or rule already exists)';
  END IF;

  IF to_regclass('sim.practice_project_status_updates') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'sim.practice_project_status_updates') THEN
    PERFORM admin.create_id_generation_rule(
      'sim.practice_project_status_updates',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'SSTU' AND is_active = TRUE) THEN 'SPSU' ELSE 'SSTU' END,
      'Simulator practice project status updates',
      '-', '', 'uppercase', 'numeric', 0, 4, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  ELSE
    RAISE NOTICE 'v288: sim.practice_project_status_updates rule skipped (table missing or rule already exists)';
  END IF;
END $$;

-- ── Navigation: System › Messaging & Approvals ───────────────────────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2881-4a1a-9c2a-1d7e5b928801'::uuid,
    'system-security:system:system:messaging-approvals',
    'system-security:system',
    'item',
    'Messaging & Approvals',
    '/system/messaging-approvals',
    ARRAY['/system/messaging-approvals/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    201,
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
  ('admin.mobile_approvals_settings.reminder_working_days', 'Remind after (working days)', 'The system default for how many working days an approval waits before the approver gets one reminder. After twice this, the requester is told it is still waiting. Organisations can set their own.', '2', 'A whole number from 1 to 20. Saturdays and Sundays are not counted.', NULL, 'admin_system'),
  ('admin.mobile_approvals_provider.test_mode', 'Test mode', 'While on, WhatsApp and SMS messages are recorded as sent but nothing leaves the system. Switch it off only when the senders and templates are ready.', 'On while testing', NULL, NULL, 'admin_system'),
  ('admin.mobile_approvals_provider.whatsapp_from', 'WhatsApp sender', 'The WhatsApp business number approval messages come from.', '+442079460100', 'The number with its country code, digits only after the +.', NULL, 'admin_system'),
  ('admin.mobile_approvals_provider.sms_from', 'SMS sender', 'Who SMS messages come from: a number, a sender name, or a messaging service id.', '+442079460101', 'A number with its country code, a sender name of up to 11 letters or digits, or an id starting MG.', NULL, 'admin_system'),
  ('admin.mobile_approvals_provider.template_waiting', 'Approval waiting template', 'The approved WhatsApp template used when an approval starts waiting.', 'HX0123456789abcdef0123456789abcdef', 'HX followed by 32 letters or digits. Leave empty to send plain text.', NULL, 'admin_system'),
  ('admin.mobile_approvals_provider.template_reminder', 'Reminder template', 'The approved WhatsApp template used for the reminder.', 'HX0123456789abcdef0123456789abcdef', 'HX followed by 32 letters or digits. Leave empty to send plain text.', NULL, 'admin_system'),
  ('admin.mobile_approvals_provider.template_code', 'Number code template', 'The approved WhatsApp template that sends the one-time code when a person confirms their number.', 'HX0123456789abcdef0123456789abcdef', 'HX followed by 32 letters or digits. Leave empty to send plain text.', NULL, 'admin_system'),
  ('admin.mobile_approvals_provider.status_callback_url', 'Delivery status address', 'Where the provider reports whether each message was delivered. Use the address of the messaging-status function.', 'https://example.supabase.co/functions/v1/messaging-status', 'Starts with https://.', NULL, 'admin_system'),
  ('admin.mobile_approvals_ledger.account_id', 'Organisation', 'The organisation that gets the extra messages.', 'Example Freight Ltd', NULL, NULL, 'admin_system'),
  ('admin.mobile_approvals_ledger.delta', 'Messages to add', 'How many WhatsApp or SMS messages to add to the organisation for this month only.', '200', 'A whole number from 1 to 100000.', NULL, 'admin_system'),
  ('admin.mobile_approvals_settings.reason', 'Reason for the change', 'Why the change is made. Kept in the audit log.', 'Agreed a larger allowance for the month-end approvals', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v288 applied: messaging & approvals admin RPCs, permissions, ID rules, System › Messaging & Approvals'; END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('public.project_status_updates', 'sim.practice_project_status_updates');
