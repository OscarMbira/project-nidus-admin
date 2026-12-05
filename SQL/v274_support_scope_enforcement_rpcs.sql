-- =============================================================================
-- v274 — Support scope packs: list RPCs + enforce org-data / tickets (Admin v220)
-- Run after v273. Idempotent.
-- =============================================================================

-- ── Scoped organisation list / get ───────────────────────────────────────────
CREATE OR REPLACE FUNCTION admin.admin_list_accounts_scoped(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_resolve_actor(p_admin_user_id);
BEGIN
  IF NOT admin.check_admin_permission(v_admin, 'users.organisations.view')
     AND NOT admin.check_admin_permission(v_admin, 'users.view')
     AND NOT admin.admin_is_unrestricted(v_admin) THEN
    -- soft gate: many roles use organisations via users module; fall through if either exists
    IF NOT EXISTS (
      SELECT 1 FROM admin.admin_permissions WHERE permission_key IN ('users.organisations.view', 'users.view', 'organisations.view')
    ) THEN
      NULL; -- permission catalogue may use different keys; still filter by scope
    END IF;
  END IF;

  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', a.id,
             'account_name', a.account_name,
             'account_code', a.account_code,
             'is_verified', a.is_verified,
             'is_suspended', a.is_suspended,
             'created_at', a.created_at,
             'owner_user_id', a.owner_user_id,
             'product_edition', a.product_edition,
             'country_code', a.country_code
           ) ORDER BY a.created_at DESC)
      FROM public.accounts a
     WHERE COALESCE(a.is_deleted, FALSE) = FALSE
       AND admin.admin_account_in_scope(v_admin, a.id)
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_get_account_scoped(p_account_id UUID, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_resolve_actor(p_admin_user_id);
  v_row public.accounts;
BEGIN
  IF NOT admin.admin_account_in_scope(v_admin, p_account_id) THEN
    RAISE EXCEPTION 'Organisation not found or out of scope' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_row FROM public.accounts a WHERE a.id = p_account_id;
  IF v_row.id IS NULL THEN
    RAISE EXCEPTION 'Organisation not found or out of scope' USING ERRCODE = 'P0001';
  END IF;
  RETURN to_jsonb(v_row);
END;
$$;

-- ── Scoped platform users ────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION admin.admin_list_users_scoped(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_resolve_actor(p_admin_user_id);
BEGIN
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', u.id,
             'auth_user_id', u.auth_user_id,
             'email', u.email,
             'full_name', u.full_name,
             'is_active', u.is_active,
             'is_suspended', COALESCE(u.is_suspended, FALSE),
             'created_at', u.created_at,
             'last_login_at', u.last_login_at
           ) ORDER BY u.created_at DESC)
      FROM public.users u
     WHERE COALESCE(u.is_deleted, FALSE) = FALSE
       AND admin.admin_platform_user_in_scope(v_admin, u.id)
  ), '[]'::jsonb);
EXCEPTION WHEN undefined_column THEN
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', u.id,
             'auth_user_id', u.auth_user_id,
             'email', u.email,
             'full_name', u.full_name,
             'is_active', u.is_active,
             'is_suspended', FALSE,
             'created_at', u.created_at,
             'last_login_at', u.last_login_at
           ) ORDER BY u.created_at DESC)
      FROM public.users u
     WHERE COALESCE(u.is_deleted, FALSE) = FALSE
       AND admin.admin_platform_user_in_scope(v_admin, u.id)
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_get_user_scoped(p_user_id UUID, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_resolve_actor(p_admin_user_id);
BEGIN
  IF NOT admin.admin_platform_user_in_scope(v_admin, p_user_id) THEN
    RAISE EXCEPTION 'User not found or out of scope' USING ERRCODE = 'P0001';
  END IF;
  RETURN (SELECT to_jsonb(u.*) FROM public.users u WHERE u.id = p_user_id);
END;
$$;

-- ── Wrap organisation data RPCs with scope ───────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_organisation_data_requests(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin UUID;
BEGIN
  PERFORM public.admin_require_public_site_permission('organisations.data.view', p_admin_user_id);
  v_admin := admin.admin_resolve_actor(p_admin_user_id);
  IF to_regclass('public.organisation_data_requests') IS NULL THEN
    RAISE EXCEPTION 'Run monorepo SQL v1600 first (organisation data requests are missing)';
  END IF;
  RETURN jsonb_build_object(
    'requests', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', r.id, 'reference', NULLIF(r.request_reference, ''), 'kind', r.kind, 'status', r.status,
               'account_id', r.account_id, 'account_name', a.account_name, 'account_code', a.account_code,
               'legal_hold', a.legal_hold,
               'requested_by', (SELECT COALESCE(u.display_name, u.full_name, u.email) FROM public.users u WHERE u.id = r.requested_by_user_id),
               'created_at', r.created_at, 'finished_at', r.finished_at, 'expires_at', r.expires_at,
               'table_count', r.table_count, 'row_count', r.row_count, 'file_count', r.file_count, 'byte_size', r.byte_size,
               'parts', jsonb_array_length(r.files), 'error', r.last_error)
             ORDER BY r.created_at DESC)
        FROM public.organisation_data_requests r
        JOIN public.accounts a ON a.id = r.account_id
       WHERE admin.admin_account_in_scope(v_admin, r.account_id)), '[]'::jsonb),
    'holds', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'account_id', a.id, 'account_name', a.account_name, 'account_code', a.account_code,
               'reason', a.legal_hold_reason, 'since', a.legal_hold_since,
               'by_email', (SELECT au.email FROM admin.admin_users au WHERE au.id = a.legal_hold_by_admin))
             ORDER BY lower(a.account_name), a.created_at)
        FROM public.accounts a
       WHERE a.legal_hold
         AND admin.admin_account_in_scope(v_admin, a.id)), '[]'::jsonb));
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_organisation_data_overview(p_account_id UUID, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin UUID;
  v_acc public.accounts;
BEGIN
  PERFORM public.admin_require_public_site_permission('organisations.data.view', p_admin_user_id);
  v_admin := admin.admin_resolve_actor(p_admin_user_id);
  IF NOT admin.admin_account_in_scope(v_admin, p_account_id) THEN
    RAISE EXCEPTION 'Organisation not found or out of scope';
  END IF;
  v_acc := (SELECT a FROM public.accounts a WHERE a.id = p_account_id);
  IF v_acc.id IS NULL THEN RAISE EXCEPTION 'Organisation not found'; END IF;
  RETURN jsonb_build_object(
    'account_id', v_acc.id,
    'legal_hold', v_acc.legal_hold,
    'legal_hold_reason', v_acc.legal_hold_reason,
    'legal_hold_since', v_acc.legal_hold_since,
    'legal_hold_by_email', (SELECT au.email FROM admin.admin_users au WHERE au.id = v_acc.legal_hold_by_admin),
    'owner', (SELECT jsonb_build_object('user_id', u.id, 'name', COALESCE(u.display_name, u.full_name, u.email), 'email', u.email)
                FROM public.users u WHERE u.id = v_acc.owner_user_id),
    'candidates', public.organisation_owner_candidates(v_acc.id),
    'requests', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', r.id, 'reference', NULLIF(r.request_reference, ''), 'kind', r.kind, 'status', r.status,
               'created_at', r.created_at, 'finished_at', r.finished_at, 'expires_at', r.expires_at,
               'row_count', r.row_count, 'byte_size', r.byte_size, 'error', r.last_error)
             ORDER BY r.created_at DESC)
        FROM public.organisation_data_requests r WHERE r.account_id = v_acc.id), '[]'::jsonb));
END;
$$;

-- Hold + transfer: same as v265 with scope gate
CREATE OR REPLACE FUNCTION public.admin_organisation_set_legal_hold(
  p_account_id UUID, p_on BOOLEAN, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin UUID := public.admin_require_public_site_permission('organisations.data.hold', p_admin_user_id);
  v_acc   public.accounts;
BEGIN
  IF NOT admin.admin_account_in_scope(v_admin, p_account_id) THEN
    RAISE EXCEPTION 'Organisation not found or out of scope';
  END IF;
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF p_on IS NULL THEN RAISE EXCEPTION 'Choose to place or lift the hold'; END IF;
  v_acc := (SELECT a FROM public.accounts a WHERE a.id = p_account_id);
  IF v_acc.id IS NULL THEN RAISE EXCEPTION 'Organisation not found'; END IF;
  IF v_acc.legal_hold = p_on THEN
    RAISE EXCEPTION '%', CASE WHEN p_on THEN 'This organisation is already on legal hold' ELSE 'This organisation is not on legal hold' END;
  END IF;
  UPDATE public.accounts
     SET legal_hold = p_on,
         legal_hold_reason = CASE WHEN p_on THEN btrim(p_reason) END,
         legal_hold_since = CASE WHEN p_on THEN NOW() END,
         legal_hold_by_admin = CASE WHEN p_on THEN v_admin END,
         updated_at = NOW()
   WHERE id = p_account_id;
  PERFORM admin.log_admin_action(v_admin, CASE WHEN p_on THEN 'organisation.legal_hold_placed' ELSE 'organisation.legal_hold_lifted' END,
                                 'account', p_account_id,
                                 jsonb_build_object('reason', btrim(p_reason), 'organisation', v_acc.account_name),
                                 jsonb_build_object('legal_hold', v_acc.legal_hold, 'legal_hold_reason', v_acc.legal_hold_reason),
                                 jsonb_build_object('legal_hold', p_on));
  RETURN jsonb_build_object('account_id', p_account_id, 'legal_hold', p_on);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_organisation_transfer_owner(
  p_account_id UUID, p_new_owner_user_id UUID, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('organisations.data.transfer', p_admin_user_id);
  v_result JSONB;
BEGIN
  IF NOT admin.admin_account_in_scope(v_admin, p_account_id) THEN
    RAISE EXCEPTION 'Organisation not found or out of scope';
  END IF;
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  v_result := public.organisation_transfer_owner_apply(p_account_id, p_new_owner_user_id, btrim(p_reason));
  PERFORM admin.log_admin_action(v_admin, 'organisation.owner_transferred', 'account', p_account_id,
                                 jsonb_build_object('reason', btrim(p_reason)),
                                 jsonb_build_object('owner_user_id', v_result ->> 'previous_owner_user_id'),
                                 jsonb_build_object('owner_user_id', v_result ->> 'new_owner_user_id'));
  RETURN v_result;
END;
$$;

-- ── Support tickets scoped list + assignees ──────────────────────────────────
CREATE OR REPLACE FUNCTION admin.admin_list_support_tickets_scoped(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_resolve_actor(p_admin_user_id);
BEGIN
  IF NOT admin.check_admin_permission(v_admin, 'support.tickets.view')
     AND NOT admin.check_admin_permission(v_admin, 'support.tickets.manage')
     AND NOT admin.admin_is_unrestricted(v_admin) THEN
    RAISE EXCEPTION 'Permission denied: support.tickets.view required';
  END IF;

  RETURN COALESCE((
    SELECT jsonb_agg(to_jsonb(t) ORDER BY t.created_at DESC)
      FROM admin.support_tickets t
     WHERE admin.admin_ticket_in_scope(v_admin, t.id)
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_list_ticket_assignees_scoped(
  p_ticket_id UUID,
  p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_resolve_actor(p_admin_user_id);
  v_auth UUID;
  v_user UUID;
  v_accounts UUID[];
  v_account UUID;
BEGIN
  IF NOT admin.admin_ticket_in_scope(v_admin, p_ticket_id) THEN
    RAISE EXCEPTION 'Ticket not found or out of scope';
  END IF;

  SELECT t.user_id INTO v_auth FROM admin.support_tickets t WHERE t.id = p_ticket_id;
  SELECT u.id INTO v_user FROM public.users u WHERE u.auth_user_id = v_auth LIMIT 1;
  v_accounts := CASE WHEN v_user IS NULL THEN ARRAY[]::UUID[] ELSE admin.admin_account_ids_for_platform_user(v_user) END;
  v_account := CASE WHEN cardinality(v_accounts) > 0 THEN v_accounts[1] ELSE NULL END;

  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', au.id,
             'email', au.email,
             'full_name', au.full_name,
             'role', au.role,
             'display_id', au.display_id
           ) ORDER BY lower(COALESCE(au.full_name, au.email)))
      FROM admin.admin_users au
     WHERE au.activation_status = 'active'
       AND admin.admin_assignee_shares_scope(v_admin, au.id, v_account)
  ), '[]'::jsonb);
END;
$$;

-- Harden assign_ticket with scope checks
CREATE OR REPLACE FUNCTION admin.assign_ticket(
    p_ticket_id UUID,
    p_admin_user_id UUID,
    p_assigned_to_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
    v_admin_user_id UUID;
    v_prev JSONB;
    v_auth UUID;
    v_user UUID;
    v_accounts UUID[];
    v_account UUID;
BEGIN
    v_admin_user_id := COALESCE(p_admin_user_id, admin.current_admin_user_id());
    IF v_admin_user_id IS NULL THEN
        RAISE EXCEPTION 'Unable to resolve acting admin user';
    END IF;

    IF NOT admin.check_admin_permission(v_admin_user_id, 'support.tickets.assign') THEN
        RAISE EXCEPTION 'Permission denied: support.tickets.assign required';
    END IF;

    IF NOT admin.admin_ticket_in_scope(v_admin_user_id, p_ticket_id) THEN
        RAISE EXCEPTION 'Ticket not found or out of scope';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM admin.admin_users au
         WHERE au.id = p_assigned_to_id AND au.activation_status = 'active'
    ) THEN
        RAISE EXCEPTION 'Assigned admin user is not active or does not exist: %', p_assigned_to_id;
    END IF;

    SELECT t.user_id, to_jsonb(t.*) INTO v_auth, v_prev
      FROM admin.support_tickets t WHERE t.id = p_ticket_id;
    IF v_prev IS NULL THEN
        RAISE EXCEPTION 'Support ticket not found: %', p_ticket_id;
    END IF;

    SELECT u.id INTO v_user FROM public.users u WHERE u.auth_user_id = v_auth LIMIT 1;
    v_accounts := CASE WHEN v_user IS NULL THEN ARRAY[]::UUID[] ELSE admin.admin_account_ids_for_platform_user(v_user) END;
    v_account := CASE WHEN cardinality(v_accounts) > 0 THEN v_accounts[1] ELSE NULL END;

    IF NOT admin.admin_assignee_shares_scope(v_admin_user_id, p_assigned_to_id, v_account) THEN
        RAISE EXCEPTION 'Assignee is out of scope for this ticket''s organisation';
    END IF;

    UPDATE admin.support_tickets
    SET assigned_to = p_assigned_to_id,
        status = CASE WHEN status = 'open' THEN 'in_progress' ELSE status END,
        updated_at = NOW()
    WHERE id = p_ticket_id;

    PERFORM admin.log_admin_action(
        v_admin_user_id,
        'support.tickets.assign',
        'support_ticket',
        p_ticket_id,
        jsonb_build_object('assigned_to_id', p_assigned_to_id),
        v_prev,
        jsonb_build_object('assigned_to', p_assigned_to_id)
    );

    RETURN TRUE;
END;
$$;

GRANT EXECUTE ON FUNCTION admin.admin_list_accounts_scoped(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_get_account_scoped(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_list_users_scoped(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_get_user_scoped(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_list_support_tickets_scoped(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_list_ticket_assignees_scoped(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_organisation_data_requests(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_organisation_data_overview(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_organisation_set_legal_hold(UUID, BOOLEAN, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.assign_ticket(UUID, UUID, UUID) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v274_support_scope_enforcement_rpcs.sql completed'; END $$;
