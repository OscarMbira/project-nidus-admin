-- =============================================================================
-- v273 — Support scope packs: tables, helpers, permission (Admin v220 / PRD D1–D8)
-- Plan: projectplans/v220_admin_support_scope_packs_plan.md
-- Idempotent. Next: v274 enforcement RPCs.
-- =============================================================================

-- ── Permission ───────────────────────────────────────────────────────────────
INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES (
  'support.scopes.manage',
  'Manage Support Scope Packs',
  'support',
  'Create and edit geography support scope packs and assign Admin users (v220)'
)
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name,
  category = EXCLUDED.category,
  description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'support.scopes.manage'),
  ('system_admin', 'support.scopes.manage')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Tables ───────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS admin.support_scope_packs (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  display_id      TEXT NOT NULL DEFAULT '',
  name            TEXT NOT NULL,
  description     TEXT,
  is_active       BOOLEAN NOT NULL DEFAULT TRUE,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_by      UUID REFERENCES admin.admin_users(id) ON DELETE SET NULL,
  updated_by      UUID REFERENCES admin.admin_users(id) ON DELETE SET NULL,
  CONSTRAINT support_scope_packs_name_nonblank CHECK (btrim(name) <> '')
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_support_scope_packs_name_ci
  ON admin.support_scope_packs (lower(btrim(name)))
  WHERE is_active = TRUE;

CREATE TABLE IF NOT EXISTS admin.support_scope_pack_countries (
  pack_id       UUID NOT NULL REFERENCES admin.support_scope_packs(id) ON DELETE CASCADE,
  country_code  TEXT NOT NULL,
  PRIMARY KEY (pack_id, country_code),
  CONSTRAINT support_scope_pack_countries_code_chk CHECK (country_code ~ '^[A-Za-z]{2,3}$')
);

CREATE TABLE IF NOT EXISTS admin.support_scope_pack_continents (
  pack_id    UUID NOT NULL REFERENCES admin.support_scope_packs(id) ON DELETE CASCADE,
  continent  TEXT NOT NULL,
  PRIMARY KEY (pack_id, continent),
  CONSTRAINT support_scope_pack_continents_nonblank CHECK (btrim(continent) <> '')
);

CREATE TABLE IF NOT EXISTS admin.support_scope_pack_admins (
  pack_id        UUID NOT NULL REFERENCES admin.support_scope_packs(id) ON DELETE CASCADE,
  admin_user_id  UUID NOT NULL REFERENCES admin.admin_users(id) ON DELETE CASCADE,
  assigned_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  assigned_by    UUID REFERENCES admin.admin_users(id) ON DELETE SET NULL,
  PRIMARY KEY (pack_id, admin_user_id)
);

CREATE INDEX IF NOT EXISTS idx_scope_pack_admins_admin ON admin.support_scope_pack_admins (admin_user_id);
CREATE INDEX IF NOT EXISTS idx_scope_pack_countries_code ON admin.support_scope_pack_countries (upper(country_code));

ALTER TABLE admin.support_scope_packs ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin.support_scope_pack_countries ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin.support_scope_pack_continents ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin.support_scope_pack_admins ENABLE ROW LEVEL SECURITY;

-- Admin app uses service role / SECURITY DEFINER RPCs; no direct client policies beyond service_role
GRANT ALL ON admin.support_scope_packs TO service_role;
GRANT ALL ON admin.support_scope_pack_countries TO service_role;
GRANT ALL ON admin.support_scope_pack_continents TO service_role;
GRANT ALL ON admin.support_scope_pack_admins TO service_role;

-- Display ID trigger when helper exists
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'trg_apply_admin_display_id'
  ) THEN
    DROP TRIGGER IF EXISTS trg_support_scope_packs_display_id ON admin.support_scope_packs;
    CREATE TRIGGER trg_support_scope_packs_display_id
      AFTER INSERT ON admin.support_scope_packs
      FOR EACH ROW EXECUTE FUNCTION public.trg_apply_admin_display_id('admin.support_scope_packs', 'display_id');
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'v273: display_id trigger skipped (%)', SQLERRM;
END $$;

-- ID generation rule
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE target_table = 'admin.support_scope_packs') THEN
    PERFORM admin.create_id_generation_rule(
      'admin.support_scope_packs',
      CASE WHEN EXISTS (SELECT 1 FROM admin.id_generation_rules WHERE table_abbreviation = 'SSP' AND is_active = TRUE) THEN 'SSPK' ELSE 'SSP' END,
      'Support scope pack identifiers (Admin v220)',
      '-', '', 'uppercase', 'numeric', 0, 3, '', 1, TRUE,
      (SELECT id FROM admin.admin_users WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1),
      'sequential', FALSE, NULL, NULL
    );
  END IF;
END $$;

-- ── Helpers ──────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION admin.admin_is_unrestricted(p_admin_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM admin.admin_users au
     WHERE au.id = p_admin_user_id
       AND au.role = 'super_admin'
       AND au.activation_status = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION admin.admin_has_any_scope_pack(p_admin_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM admin.support_scope_pack_admins spa
      JOIN admin.support_scope_packs p ON p.id = spa.pack_id
     WHERE spa.admin_user_id = p_admin_user_id
       AND p.is_active = TRUE
  );
$$;

CREATE OR REPLACE FUNCTION admin.admin_effective_country_codes(p_admin_user_id UUID)
RETURNS TEXT[]
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_codes TEXT[];
BEGIN
  IF admin.admin_is_unrestricted(p_admin_user_id) THEN
    RETURN NULL; -- NULL = unrestricted (all countries)
  END IF;

  SELECT ARRAY(
    SELECT DISTINCT upper(btrim(x.code))
      FROM (
        SELECT c.country_code AS code
          FROM admin.support_scope_pack_admins spa
          JOIN admin.support_scope_packs p ON p.id = spa.pack_id AND p.is_active
          JOIN admin.support_scope_pack_countries c ON c.pack_id = p.id
         WHERE spa.admin_user_id = p_admin_user_id
        UNION
        SELECT co.code
          FROM admin.support_scope_pack_admins spa
          JOIN admin.support_scope_packs p ON p.id = spa.pack_id AND p.is_active
          JOIN admin.support_scope_pack_continents pc ON pc.pack_id = p.id
          JOIN public.countries co ON lower(btrim(co.continent)) = lower(btrim(pc.continent))
           AND COALESCE(co.is_active, TRUE) = TRUE
         WHERE spa.admin_user_id = p_admin_user_id
      ) x
     WHERE btrim(COALESCE(x.code, '')) <> ''
     ORDER BY 1
  ) INTO v_codes;

  RETURN COALESCE(v_codes, ARRAY[]::TEXT[]);
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_account_in_scope(p_admin_user_id UUID, p_account_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_cc TEXT;
  v_codes TEXT[];
BEGIN
  IF p_admin_user_id IS NULL OR p_account_id IS NULL THEN
    RETURN FALSE;
  END IF;
  IF admin.admin_is_unrestricted(p_admin_user_id) THEN
    RETURN TRUE;
  END IF;
  IF NOT admin.admin_has_any_scope_pack(p_admin_user_id) THEN
    RETURN FALSE; -- D7 fail closed
  END IF;

  SELECT NULLIF(upper(btrim(a.country_code)), '') INTO v_cc
    FROM public.accounts a WHERE a.id = p_account_id;
  IF NOT FOUND THEN
    RETURN FALSE;
  END IF;

  -- D8: null/blank country visible to any scoped admin
  IF v_cc IS NULL THEN
    RETURN TRUE;
  END IF;

  v_codes := admin.admin_effective_country_codes(p_admin_user_id);
  RETURN v_cc = ANY (v_codes);
END;
$$;

-- Resolve acting admin (current session or explicit id)
CREATE OR REPLACE FUNCTION admin.admin_resolve_actor(p_admin_user_id UUID DEFAULT NULL)
RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_id UUID := COALESCE(p_admin_user_id, admin.current_admin_user_id());
BEGIN
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'Unable to resolve acting admin user';
  END IF;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_require_scope_manage(p_admin_user_id UUID DEFAULT NULL)
RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_id UUID := admin.admin_resolve_actor(p_admin_user_id);
BEGIN
  IF NOT admin.check_admin_permission(v_id, 'support.scopes.manage') THEN
    RAISE EXCEPTION 'Permission denied: support.scopes.manage required';
  END IF;
  RETURN v_id;
END;
$$;

-- Platform user → candidate account ids (owner + project memberships)
CREATE OR REPLACE FUNCTION admin.admin_account_ids_for_platform_user(p_user_id UUID)
RETURNS UUID[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
  SELECT COALESCE(ARRAY(
    SELECT DISTINCT x.account_id FROM (
      SELECT a.id AS account_id
        FROM public.accounts a
       WHERE a.owner_user_id = p_user_id
         AND COALESCE(a.is_deleted, FALSE) = FALSE
      UNION
      SELECT p.account_id
        FROM public.user_roles ur
        JOIN public.projects p ON p.id = ur.project_id
       WHERE ur.user_id = p_user_id
         AND p.account_id IS NOT NULL
         AND COALESCE(p.is_deleted, FALSE) = FALSE
         AND COALESCE(ur.is_deleted, FALSE) = FALSE
    ) x
  ), ARRAY[]::UUID[]);
$$;

CREATE OR REPLACE FUNCTION admin.admin_platform_user_in_scope(p_admin_user_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_accounts UUID[];
  v_acc UUID;
BEGIN
  IF admin.admin_is_unrestricted(p_admin_user_id) THEN
    RETURN TRUE;
  END IF;
  IF NOT admin.admin_has_any_scope_pack(p_admin_user_id) THEN
    RETURN FALSE;
  END IF;
  v_accounts := admin.admin_account_ids_for_platform_user(p_user_id);
  IF cardinality(v_accounts) = 0 THEN
    -- No org link → treat like D8 (visible to scoped admins)
    RETURN TRUE;
  END IF;
  FOREACH v_acc IN ARRAY v_accounts LOOP
    IF admin.admin_account_in_scope(p_admin_user_id, v_acc) THEN
      RETURN TRUE;
    END IF;
  END LOOP;
  RETURN FALSE;
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_ticket_in_scope(p_admin_user_id UUID, p_ticket_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_auth UUID;
  v_user UUID;
BEGIN
  IF admin.admin_is_unrestricted(p_admin_user_id) THEN
    RETURN TRUE;
  END IF;
  IF NOT admin.admin_has_any_scope_pack(p_admin_user_id) THEN
    RETURN FALSE;
  END IF;
  SELECT t.user_id INTO v_auth FROM admin.support_tickets t WHERE t.id = p_ticket_id;
  IF v_auth IS NULL THEN
    RETURN FALSE;
  END IF;
  SELECT u.id INTO v_user FROM public.users u WHERE u.auth_user_id = v_auth AND COALESCE(u.is_deleted, FALSE) = FALSE LIMIT 1;
  IF v_user IS NULL THEN
    RETURN TRUE; -- orphan auth user → D8-like
  END IF;
  RETURN admin.admin_platform_user_in_scope(p_admin_user_id, v_user);
END;
$$;

-- Assignees who may take a ticket for an account (or null account)
CREATE OR REPLACE FUNCTION admin.admin_assignee_shares_scope(
  p_actor_admin_id UUID,
  p_assignee_admin_id UUID,
  p_account_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_cc TEXT;
  v_actor_codes TEXT[];
  v_assignee_codes TEXT[];
BEGIN
  IF p_assignee_admin_id IS NULL THEN RETURN FALSE; END IF;
  IF admin.admin_is_unrestricted(p_assignee_admin_id) THEN RETURN TRUE; END IF;
  IF NOT admin.admin_has_any_scope_pack(p_assignee_admin_id) THEN RETURN FALSE; END IF;

  IF p_account_id IS NULL THEN
    RETURN TRUE; -- D8-like
  END IF;
  SELECT NULLIF(upper(btrim(a.country_code)), '') INTO v_cc FROM public.accounts a WHERE a.id = p_account_id;
  IF v_cc IS NULL THEN
    RETURN TRUE; -- D8
  END IF;

  v_assignee_codes := admin.admin_effective_country_codes(p_assignee_admin_id);
  RETURN v_cc = ANY (v_assignee_codes);
END;
$$;

REVOKE ALL ON FUNCTION admin.admin_is_unrestricted(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin.admin_has_any_scope_pack(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin.admin_effective_country_codes(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin.admin_account_in_scope(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin.admin_platform_user_in_scope(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin.admin_ticket_in_scope(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin.admin_is_unrestricted(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_has_any_scope_pack(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_effective_country_codes(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_account_in_scope(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_platform_user_in_scope(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_ticket_in_scope(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_require_scope_manage(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_resolve_actor(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_account_ids_for_platform_user(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_assignee_shares_scope(UUID, UUID, UUID) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v273_support_scope_packs_schema.sql completed'; END $$;
