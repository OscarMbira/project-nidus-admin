-- ============================================================================
-- v271: Activation notes are required when activating an admin
-- ============================================================================
-- Rejecting a pending admin already required a reason; activating did not. admin.activate_admin_user now takes
-- p_notes (required, not blank), saves it on admin.admin_users.activation_notes and in the audit log entry.
-- The old two-argument function is dropped so activation cannot bypass the notes.
-- Idempotent. Adds one nullable column; no other data changes.
-- ============================================================================

ALTER TABLE admin.admin_users ADD COLUMN IF NOT EXISTS activation_notes TEXT;
COMMENT ON COLUMN admin.admin_users.activation_notes IS 'Why the admin was activated: notes the activating admin must give (v271)';

DROP FUNCTION IF EXISTS admin.activate_admin_user(UUID, UUID);

CREATE OR REPLACE FUNCTION admin.activate_admin_user(
    p_admin_user_id UUID,
    p_notes TEXT,
    p_activated_by_id UUID DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
    v_activated_by_id UUID;
    v_prev JSONB;
    v_notes TEXT := btrim(COALESCE(p_notes, ''));
BEGIN
    v_activated_by_id := COALESCE(p_activated_by_id, admin.current_admin_user_id());
    IF v_activated_by_id IS NULL THEN
        RAISE EXCEPTION 'Unable to resolve activating admin user';
    END IF;

    IF NOT admin.check_admin_permission(v_activated_by_id, 'admins.activate') THEN
        RAISE EXCEPTION 'Permission denied: admins.activate required';
    END IF;

    IF v_notes = '' THEN
        RAISE EXCEPTION 'Activation notes are required';
    END IF;

    v_prev := (SELECT to_jsonb(au.*) - 'totp_secret' - 'backup_codes'
                 FROM admin.admin_users au
                WHERE au.id = p_admin_user_id);
    IF v_prev IS NULL THEN
        RAISE EXCEPTION 'Admin user not found: %', p_admin_user_id;
    END IF;

    UPDATE admin.admin_users
    SET activation_status = 'active',
        activated_by = v_activated_by_id,
        activated_at = NOW(),
        activation_notes = v_notes,
        rejection_reason = NULL,
        suspended_reason = NULL,
        updated_at = NOW()
    WHERE id = p_admin_user_id
      AND activation_status IN ('pending_activation', 'invited', 'suspended');

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Admin user cannot be activated from current status';
    END IF;

    PERFORM admin.log_admin_action(
        v_activated_by_id,
        'admins.activate',
        'admin_user',
        p_admin_user_id,
        jsonb_build_object('notes', v_notes),
        v_prev,
        jsonb_build_object('activation_status', 'active', 'activation_notes', v_notes)
    );

    RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION admin.activate_admin_user(UUID, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin.activate_admin_user(UUID, TEXT, UUID) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';

-- ── Check (read-only): admins waiting for activation ─────────────────────────
SELECT au.email, au.full_name, au.activation_status, au.activation_notes
  FROM admin.admin_users au
 WHERE au.activation_status = 'pending_activation'
 ORDER BY au.created_at DESC;
