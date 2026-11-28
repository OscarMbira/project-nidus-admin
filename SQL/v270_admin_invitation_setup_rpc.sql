-- ============================================================================
-- v270: Admin account setup from an invitation link (fixes "This link is no longer valid")
-- ============================================================================
-- The /setup/<token> page read admin.admin_invitations directly, but RLS lets only ACTIVE admins read that table, so
-- every invitee (not signed in) saw "This link is no longer valid." even for a current invitation. "Complete setup"
-- also inserted a new admin.admin_users row from the browser, which RLS refuses and which clashes with the row that
-- admin.invite_admin_user already created for the same (unique) email.
--
-- Two SECURITY DEFINER functions replace those direct table calls. Both need the invitation token (64 random hex
-- characters, only sent to the invitee), so they may be called before the invitee has a session:
--   admin.admin_invitation_preview(p_token)            → email / role of a pending, unexpired invitation, or NULL
--   admin.complete_admin_invitation(p_token, ...)      → links the invitee's sign-in account to the invited admin
--                                                         record, stores the 2FA secret and hashed recovery codes,
--                                                         moves it to pending_activation and marks the invite used
-- admin.invite_admin_user is also replaced so an email whose invitation expired can be invited again.
-- Idempotent. No data changes on its own.
-- ============================================================================

CREATE OR REPLACE FUNCTION admin.admin_invitation_preview(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_row admin.admin_invitations;
BEGIN
  IF COALESCE(btrim(p_token), '') = '' THEN RETURN NULL; END IF;
  v_row := (SELECT ai FROM admin.admin_invitations ai
             WHERE ai.token = btrim(p_token) AND ai.status = 'pending' AND ai.expires_at > NOW()
             LIMIT 1);
  IF v_row.id IS NULL THEN RETURN NULL; END IF;
  RETURN jsonb_build_object(
    'email', v_row.email,
    'role', v_row.target_role,
    'role_label', COALESCE((SELECT ar.role_name FROM admin.admin_roles ar WHERE ar.role_key = v_row.target_role LIMIT 1),
                           initcap(replace(v_row.target_role, '_', ' '))),
    'expires_at', v_row.expires_at);
END;
$$;

CREATE OR REPLACE FUNCTION admin.complete_admin_invitation(
  p_token        TEXT,
  p_full_name    TEXT,
  p_totp_secret  TEXT,
  p_backup_codes JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_inv      admin.admin_invitations;
  v_email    TEXT;
  v_auth_id  UUID;
  v_admin_id UUID;
BEGIN
  v_inv := (SELECT ai FROM admin.admin_invitations ai
             WHERE ai.token = btrim(COALESCE(p_token, '')) AND ai.status = 'pending' AND ai.expires_at > NOW()
             LIMIT 1
             FOR UPDATE);
  IF v_inv.id IS NULL THEN RAISE EXCEPTION 'This invitation is no longer valid'; END IF;
  v_email := lower(v_inv.email);

  IF COALESCE(btrim(p_full_name), '') = '' THEN RAISE EXCEPTION 'Full name is required'; END IF;
  IF COALESCE(p_totp_secret, '') !~ '^[A-Z2-7]{16,64}$' THEN RAISE EXCEPTION 'Two-factor setup is incomplete'; END IF;
  IF p_backup_codes IS NULL OR jsonb_typeof(p_backup_codes) <> 'array' OR jsonb_array_length(p_backup_codes) = 0 THEN
    RAISE EXCEPTION 'Recovery codes are required';
  END IF;

  -- The sign-in account: the caller's session when there is one (it must be the invited email), otherwise the
  -- account just registered for that email (sign-up may wait for email confirmation and so return no session).
  IF auth.uid() IS NOT NULL THEN
    v_auth_id := (SELECT u.id FROM auth.users u WHERE u.id = auth.uid() AND lower(u.email) = v_email);
    IF v_auth_id IS NULL THEN RAISE EXCEPTION 'You are signed in as a different user than the one invited'; END IF;
  ELSE
    v_auth_id := (SELECT u.id FROM auth.users u WHERE lower(u.email) = v_email ORDER BY u.created_at DESC LIMIT 1);
    IF v_auth_id IS NULL THEN RAISE EXCEPTION 'No sign-in account exists for %', v_email; END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM admin.admin_users au WHERE au.auth_user_id = v_auth_id AND lower(au.email) <> v_email) THEN
    RAISE EXCEPTION 'This sign-in account already belongs to another admin';
  END IF;

  UPDATE admin.admin_users au
     SET auth_user_id      = v_auth_id,
         full_name         = btrim(p_full_name),
         role              = v_inv.target_role,
         activation_status = 'pending_activation',
         is_2fa_configured = TRUE,
         totp_secret       = p_totp_secret,
         backup_codes      = p_backup_codes,
         updated_at        = NOW()
   WHERE lower(au.email) = v_email
     AND au.activation_status = 'invited'
  RETURNING au.id INTO v_admin_id;

  IF v_admin_id IS NULL THEN
    IF EXISTS (SELECT 1 FROM admin.admin_users au WHERE lower(au.email) = v_email) THEN
      RAISE EXCEPTION 'This admin account has already been set up';
    END IF;
    INSERT INTO admin.admin_users (auth_user_id, email, full_name, role, activation_status, created_by,
                                   is_2fa_configured, totp_secret, backup_codes)
    VALUES (v_auth_id, v_email, btrim(p_full_name), v_inv.target_role, 'pending_activation', v_inv.invited_by,
            TRUE, p_totp_secret, p_backup_codes)
    RETURNING id INTO v_admin_id;
  END IF;

  UPDATE admin.admin_invitations SET status = 'used', used_at = NOW() WHERE id = v_inv.id;

  PERFORM admin.log_admin_action(
    v_admin_id, 'admins.setup_completed', 'admin_user', v_admin_id,
    jsonb_build_object('email', v_email, 'invitation_id', v_inv.id),
    jsonb_build_object('activation_status', 'invited'),
    jsonb_build_object('activation_status', 'pending_activation'));

  RETURN v_admin_id;
END;
$$;

REVOKE ALL ON FUNCTION admin.admin_invitation_preview(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin.complete_admin_invitation(TEXT, TEXT, TEXT, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin.admin_invitation_preview(TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.complete_admin_invitation(TEXT, TEXT, TEXT, JSONB) TO anon, authenticated, service_role;

-- ── Re-inviting after an invitation expired ──────────────────────────────────
-- admin.invite_admin_user refused with "Admin user already exists" once an invitation had expired, because the
-- 'invited' admin record it created stays behind. It now reuses that record (only while it is still 'invited').
CREATE OR REPLACE FUNCTION admin.invite_admin_user(
    p_email TEXT,
    p_role TEXT,
    p_message TEXT DEFAULT NULL,
    p_expiry_hours INTEGER DEFAULT NULL,
    p_invited_by_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = admin, public, extensions
AS $$
DECLARE
    v_invited_by_id UUID;
    v_normalized_email TEXT;
    v_expiry_hours INTEGER;
    v_max_expiry_hours INTEGER;
    v_role_can_be_invited BOOLEAN;
    v_token TEXT;
    v_invitation_id UUID;
    v_admin_user_id UUID;
    v_default_name TEXT;
BEGIN
    v_invited_by_id := COALESCE(p_invited_by_id, admin.current_admin_user_id());
    IF v_invited_by_id IS NULL THEN
        RAISE EXCEPTION 'Unable to resolve inviting admin user';
    END IF;

    IF NOT admin.check_admin_permission(v_invited_by_id, 'admins.invite') THEN
        RAISE EXCEPTION 'Permission denied: admins.invite required';
    END IF;

    v_normalized_email := lower(trim(p_email));
    IF v_normalized_email IS NULL OR v_normalized_email = '' THEN
        RAISE EXCEPTION 'Email is required';
    END IF;

    IF p_role IS NULL OR trim(p_role) = '' THEN
        RAISE EXCEPTION 'Target role is required';
    END IF;

    IF p_role = 'super_admin' THEN
        RAISE EXCEPTION 'Role super_admin cannot be invited';
    END IF;

    v_role_can_be_invited := (
        SELECT ar.can_be_invited
          FROM admin.admin_roles ar
         WHERE ar.role_key = p_role
           AND ar.is_active = TRUE
         LIMIT 1);

    IF COALESCE(v_role_can_be_invited, FALSE) = FALSE THEN
        RAISE EXCEPTION 'Invalid or non-invitable role: %', p_role;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM admin.admin_users au
        WHERE lower(au.email) = v_normalized_email
          AND au.activation_status <> 'invited'
    ) THEN
        RAISE EXCEPTION 'Admin user already exists for email: %', v_normalized_email;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM admin.admin_invitations ai
        WHERE lower(ai.email) = v_normalized_email
          AND ai.status = 'pending'
          AND ai.expires_at > NOW()
    ) THEN
        RAISE EXCEPTION 'A pending invitation already exists for email: %', v_normalized_email;
    END IF;

    v_expiry_hours := COALESCE(
        p_expiry_hours,
        COALESCE(admin.get_system_setting('invite.expiry_hours', '48')::INTEGER, 48)
    );
    v_max_expiry_hours := COALESCE(admin.get_system_setting('invite.max_expiry_hours', '72')::INTEGER, 72);

    IF v_expiry_hours <= 0 THEN
        RAISE EXCEPTION 'expiry_hours must be greater than 0';
    END IF;
    IF v_expiry_hours > v_max_expiry_hours THEN
        RAISE EXCEPTION 'expiry_hours exceeds configured maximum (% hours)', v_max_expiry_hours;
    END IF;

    v_token := encode(gen_random_bytes(32), 'hex');
    v_default_name := split_part(v_normalized_email, '@', 1);

    -- v270: an earlier invitation that expired left its 'invited' record behind; reuse it for the new invitation.
    UPDATE admin.admin_users au
       SET role = p_role, updated_at = NOW()
     WHERE lower(au.email) = v_normalized_email
       AND au.activation_status = 'invited'
    RETURNING au.id INTO v_admin_user_id;

    IF v_admin_user_id IS NULL THEN
        INSERT INTO admin.admin_users (
            email,
            full_name,
            role,
            activation_status,
            created_by
        )
        VALUES (
            v_normalized_email,
            v_default_name,
            p_role,
            'invited',
            v_invited_by_id
        )
        RETURNING id INTO v_admin_user_id;
    END IF;

    -- v270: an expired pending invitation is marked expired, so only one invitation per email is ever pending.
    UPDATE admin.admin_invitations ai
       SET status = 'expired'
     WHERE lower(ai.email) = v_normalized_email
       AND ai.status = 'pending'
       AND ai.expires_at <= NOW();

    INSERT INTO admin.admin_invitations (
        token,
        email,
        target_role,
        custom_message,
        status,
        invited_by,
        expires_at
    )
    VALUES (
        v_token,
        v_normalized_email,
        p_role,
        p_message,
        'pending',
        v_invited_by_id,
        NOW() + make_interval(hours => v_expiry_hours)
    )
    RETURNING id INTO v_invitation_id;

    PERFORM admin.log_admin_action(
        v_invited_by_id,
        'admins.invite',
        'admin_user',
        v_admin_user_id,
        jsonb_build_object(
            'email', v_normalized_email,
            'role', p_role,
            'invitation_id', v_invitation_id,
            'expiry_hours', v_expiry_hours
        ),
        NULL,
        jsonb_build_object(
            'activation_status', 'invited',
            'role', p_role
        )
    );

    RETURN v_invitation_id;
END;
$$;

NOTIFY pgrst, 'reload schema';

-- ── Check (read-only): pending invitations and their admin records ──────────
SELECT ai.email, ai.status, ai.expires_at, au.activation_status, au.auth_user_id IS NOT NULL AS linked
  FROM admin.admin_invitations ai
  LEFT JOIN admin.admin_users au ON lower(au.email) = lower(ai.email)
 WHERE ai.status = 'pending'
 ORDER BY ai.created_at DESC;
