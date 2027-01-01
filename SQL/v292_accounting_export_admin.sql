-- ============================================================================
-- v292: Accounting export — Admin controls (monorepo PRD/plan v1374, A12)
--
--   * Permissions: system.accounting_export.view, system.accounting_export.edit
--   * public.admin_accounting_defaults()                     system defaults row of public.accounting_settings
--                                                            (+ how many organisations set their own read times)
--   * public.admin_accounting_set_defaults(settings, reason) payment read hours, spend read hour, max retries
--   * public.admin_accounting_health()                       per organisation: connections by ledger and status, failed /
--                                                            waiting record counts, last reads — no tokens, no clients,
--                                                            no amounts; plus Simulator practice-ledger totals
--   * ID generation rules: public.ledger_connections (LCON), sim.ledger_connections (SLCN),
--                          public.accounting_export_batches (AEXB), sim.accounting_export_batches (SAEB)
--   * admin.nav_nodes: System › Accounting Export (/system/accounting-export), after Training Teams
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files):
-- Admin reads and changes ONLY the system defaults row (account_id IS NULL) of public.accounting_settings, and reads
-- counts and read times from public.ledger_connections / public.accounting_records and totals from the sim equivalents,
-- only through these functions, gated by system.accounting_export.view / .edit, reason required, audited in
-- admin.log_admin_action. Tokens (public.ledger_connection_tokens), client names, documents and amounts are never returned.
-- Prerequisites: monorepo SQL v1750–v1751; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Run after monorepo v1754 and before monorepo v1755 (the seed connection gets its LCON reference).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.accounting_export.view', 'View Accounting Export', 'system', 'See the accounting export defaults and the ledger connection health list (no tokens, clients or amounts)'),
  ('system.accounting_export.edit', 'Edit Accounting Export', 'system', 'Change the accounting export system defaults (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.accounting_export.view'),
  ('super_admin', 'system.accounting_export.edit'),
  ('system_admin', 'system.accounting_export.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Defaults: read ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_accounting_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin SET row_security = off
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.accounting_export.view', p_admin_user_id);
  RETURN jsonb_build_object(
    'defaults', (SELECT jsonb_build_object(
                   'payment_read_hours', s.payment_read_hours, 'spend_read_hour', s.spend_read_hour,
                   'max_retries', s.max_retries, 'updated_at', s.updated_at,
                   'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
                   FROM public.accounting_settings s WHERE s.account_id IS NULL LIMIT 1),
    'organisations_with_own', (SELECT count(*) FROM public.accounting_settings s WHERE s.account_id IS NOT NULL));
END;
$$;

-- ── Defaults: write ──────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_accounting_set_defaults(p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin SET row_security = off
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.accounting_export.edit', p_admin_user_id);
  v_hours  INT := (p_settings ->> 'payment_read_hours')::INT;
  v_hour   INT := (p_settings ->> 'spend_read_hour')::INT;
  v_tries  INT := (p_settings ->> 'max_retries')::INT;
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF v_hours IS NULL OR v_hours NOT BETWEEN 1 AND 24 THEN RAISE EXCEPTION 'Payments can be read every 1 to 24 hours'; END IF;
  IF v_hour IS NULL OR v_hour NOT BETWEEN 0 AND 23 THEN RAISE EXCEPTION 'The spend read hour must be between 0 and 23'; END IF;
  IF v_tries IS NULL OR v_tries NOT BETWEEN 1 AND 10 THEN RAISE EXCEPTION 'Retries must be between 1 and 10'; END IF;

  v_before := (SELECT to_jsonb(s) - 'id' - 'account_id' - 'updated_at' - 'updated_by' - 'updated_by_admin' - 'created_at'
                 FROM public.accounting_settings s WHERE s.account_id IS NULL LIMIT 1);
  IF v_before IS NULL THEN
    INSERT INTO public.accounting_settings (account_id, payment_read_hours, spend_read_hour, max_retries, updated_by_admin)
    VALUES (NULL, v_hours, v_hour, v_tries, v_admin);
  ELSE
    UPDATE public.accounting_settings
       SET payment_read_hours = v_hours, spend_read_hour = v_hour, max_retries = v_tries, updated_by_admin = v_admin, updated_at = NOW()
     WHERE account_id IS NULL;
  END IF;
  -- Retries apply to every organisation (organisations set only their read times).
  UPDATE public.accounting_settings SET max_retries = v_tries, updated_at = NOW() WHERE account_id IS NOT NULL AND max_retries <> v_tries;
  PERFORM admin.log_admin_action(v_admin, 'accounting_export.defaults_updated', 'accounting_settings', NULL,
                                 jsonb_build_object('reason', p_reason), v_before,
                                 (SELECT to_jsonb(s) - 'id' - 'account_id' - 'updated_at' - 'updated_by' - 'updated_by_admin' - 'created_at'
                                    FROM public.accounting_settings s WHERE s.account_id IS NULL LIMIT 1));
  RETURN public.admin_accounting_defaults(p_admin_user_id);
END;
$$;

-- ── Health list (no tokens, clients or amounts) ──────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_accounting_health(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.accounting_export.view', p_admin_user_id);
  RETURN jsonb_build_object(
    'organisations', COALESCE((
      SELECT jsonb_agg(r ORDER BY lower(r ->> 'account_name'), r ->> 'account_id')
        FROM (
          SELECT jsonb_build_object(
                   'account_id', a.id,
                   'account_name', COALESCE(a.account_display_name, a.account_name, a.company_name),
                   'connections', count(c.id),
                   'xero', count(c.id) FILTER (WHERE c.provider = 'xero'),
                   'sage_bca', count(c.id) FILTER (WHERE c.provider = 'sage_bca'),
                   'file', count(c.id) FILTER (WHERE c.provider = 'file'),
                   'needs_reconnect', count(c.id) FILTER (WHERE c.status = 'needs_reconnect'),
                   'not_signed_in', count(c.id) FILTER (WHERE c.status = 'pending'),
                   'failed', (SELECT count(*) FROM public.accounting_records x WHERE x.scope_id = a.id AND x.status = 'failed'),
                   'waiting', (SELECT count(*) FROM public.accounting_records x WHERE x.scope_id = a.id AND x.status = 'waiting'),
                   'sent_30_days', (SELECT count(*) FROM public.accounting_records x WHERE x.scope_id = a.id AND x.status = 'sent'
                                                                                      AND x.sent_at > NOW() - INTERVAL '30 days'),
                   'last_payment_read_at', max(c.last_payment_read_at),
                   'last_spend_read_at', max(c.last_spend_read_at)) AS r
            FROM public.accounts a
            JOIN public.ledger_connections c ON c.scope_id = a.id AND c.status <> 'removed'
           GROUP BY a.id) q), '[]'::jsonb),
    'simulator', jsonb_build_object(
      'learners', (SELECT count(DISTINCT c.scope_id) FROM sim.ledger_connections c WHERE c.status <> 'removed'),
      'sent', (SELECT count(*) FROM sim.accounting_records x WHERE x.status = 'sent'),
      'failed', (SELECT count(*) FROM sim.accounting_records x WHERE x.status = 'failed')));
END;
$$;

REVOKE ALL ON FUNCTION public.admin_accounting_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_accounting_set_defaults(JSONB, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_accounting_health(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_accounting_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_accounting_set_defaults(JSONB, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_accounting_health(UUID) TO authenticated, service_role;

-- ── ID generation rules (rule 16.2) ──────────────────────────────────────────
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('public.ledger_connections', 'LCON', 'LDGC', 'Accounting ledger connections'),
      ('sim.ledger_connections', 'SLCN', 'SLDC', 'Simulator practice ledger connections'),
      ('public.accounting_export_batches', 'AEXB', 'ACXB', 'Accounting export files'),
      ('sim.accounting_export_batches', 'SAEB', 'SAXB', 'Simulator accounting export files')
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
      RAISE NOTICE 'v292: % rule skipped (table missing or rule already exists)', r.target;
    END IF;
  END LOOP;
END $$;

-- ── Navigation: System › Accounting Export (after Training Teams) ─────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2921-4a1a-9c2a-1d7e5b929201'::uuid,
    'system-security:system:system:accounting-export',
    'system-security:system',
    'item',
    'Accounting Export',
    '/system/accounting-export',
    ARRAY['/system/accounting-export/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    205,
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
  ('admin.accounting_settings.payment_read_hours', 'Read payments every (hours)', 'How often client payments are read back from each ledger for invoices that were sent there.', '4', 'Whole hours from 1 to 24.', 'Organisations can set their own value on their Accounting page.', 'admin_system'),
  ('admin.accounting_settings.spend_read_hour', 'Read spend daily at (hour)', 'The hour of the day, in each organisation''s own time zone, when project spend is read from the ledger and added to Actual costs.', '2', 'Whole hour from 0 to 23.', 'Organisations can set their own value on their Accounting page.', 'admin_system'),
  ('admin.accounting_settings.max_retries', 'Tries before a record fails', 'How many times a record is sent again, with growing waits, before it is marked Failed for someone to look at.', '5', 'Whole number from 1 to 10.', 'Applies to every organisation.', 'admin_system'),
  ('admin.accounting_settings.reason', 'Reason for the change', 'Why the change is made. Kept in the audit log.', 'The ledger asked us to read less often', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v292 applied: accounting export admin RPCs, permissions, ID rules, System › Accounting Export'; END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('public.ledger_connections', 'sim.ledger_connections', 'public.accounting_export_batches', 'sim.accounting_export_batches');
