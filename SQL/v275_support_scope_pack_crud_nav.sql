-- =============================================================================
-- v275 — Support scope pack CRUD RPCs, nav, field help, docs (Admin v220 Slice 5–6)
-- Run after v273–v274. Idempotent.
-- =============================================================================

CREATE OR REPLACE FUNCTION admin.admin_list_scope_packs(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_require_scope_manage(p_admin_user_id);
BEGIN
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', p.id,
             'display_id', NULLIF(p.display_id, ''),
             'name', p.name,
             'description', p.description,
             'is_active', p.is_active,
             'created_at', p.created_at,
             'updated_at', p.updated_at,
             'created_by', p.created_by,
             'updated_by', p.updated_by,
             'country_codes', COALESCE((
               SELECT jsonb_agg(c.country_code ORDER BY c.country_code)
                 FROM admin.support_scope_pack_countries c WHERE c.pack_id = p.id), '[]'::jsonb),
             'continents', COALESCE((
               SELECT jsonb_agg(x.continent ORDER BY x.continent)
                 FROM admin.support_scope_pack_continents x WHERE x.pack_id = p.id), '[]'::jsonb),
             'admin_count', (SELECT COUNT(*) FROM admin.support_scope_pack_admins spa WHERE spa.pack_id = p.id),
             'unassigned_org_count', (
               SELECT COUNT(*) FROM public.accounts a
                WHERE COALESCE(a.is_deleted, FALSE) = FALSE
                  AND NULLIF(btrim(a.country_code), '') IS NULL
             )
           ) ORDER BY lower(p.name), p.created_at)
      FROM admin.support_scope_packs p
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_get_scope_pack(p_pack_id UUID, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_require_scope_manage(p_admin_user_id);
  v_p admin.support_scope_packs;
BEGIN
  SELECT * INTO v_p FROM admin.support_scope_packs WHERE id = p_pack_id;
  IF v_p.id IS NULL THEN
    -- resolve by display_id
    SELECT * INTO v_p FROM admin.support_scope_packs WHERE display_id = p_pack_id::text;
  END IF;
  IF v_p.id IS NULL THEN
    SELECT * INTO v_p FROM admin.support_scope_packs WHERE display_id = (SELECT display_id FROM admin.support_scope_packs WHERE id::text = p_pack_id::text LIMIT 1);
  END IF;
  -- Also allow lookup by display_id string passed as uuid cast fail — use text overload below
  IF v_p.id IS NULL THEN RAISE EXCEPTION 'Scope pack not found'; END IF;

  RETURN jsonb_build_object(
    'id', v_p.id,
    'display_id', NULLIF(v_p.display_id, ''),
    'name', v_p.name,
    'description', v_p.description,
    'is_active', v_p.is_active,
    'created_at', v_p.created_at,
    'updated_at', v_p.updated_at,
    'created_by', v_p.created_by,
    'updated_by', v_p.updated_by,
    'country_codes', COALESCE((
      SELECT jsonb_agg(c.country_code ORDER BY c.country_code)
        FROM admin.support_scope_pack_countries c WHERE c.pack_id = v_p.id), '[]'::jsonb),
    'continents', COALESCE((
      SELECT jsonb_agg(x.continent ORDER BY x.continent)
        FROM admin.support_scope_pack_continents x WHERE x.pack_id = v_p.id), '[]'::jsonb),
    'admins', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', au.id, 'email', au.email, 'full_name', au.full_name,
               'role', au.role, 'display_id', au.display_id,
               'assigned_at', spa.assigned_at)
             ORDER BY lower(COALESCE(au.full_name, au.email)))
        FROM admin.support_scope_pack_admins spa
        JOIN admin.admin_users au ON au.id = spa.admin_user_id
       WHERE spa.pack_id = v_p.id), '[]'::jsonb),
    'unassigned_org_count', (
      SELECT COUNT(*) FROM public.accounts a
       WHERE COALESCE(a.is_deleted, FALSE) = FALSE
         AND NULLIF(btrim(a.country_code), '') IS NULL
    )
  );
END;
$$;

-- Text key lookup (display_id or uuid string)
CREATE OR REPLACE FUNCTION admin.admin_get_scope_pack_by_key(p_key TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_id UUID;
BEGIN
  PERFORM admin.admin_require_scope_manage(p_admin_user_id);
  IF p_key ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN
    v_id := p_key::uuid;
  ELSE
    SELECT id INTO v_id FROM admin.support_scope_packs WHERE display_id = p_key LIMIT 1;
  END IF;
  IF v_id IS NULL THEN RAISE EXCEPTION 'Scope pack not found'; END IF;
  RETURN admin.admin_get_scope_pack(v_id, p_admin_user_id);
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_save_scope_pack(
  p_pack_id UUID,
  p_name TEXT,
  p_description TEXT,
  p_is_active BOOLEAN,
  p_country_codes TEXT[],
  p_continents TEXT[],
  p_admin_user_ids UUID[],
  p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = admin, public
AS $$
DECLARE
  v_admin UUID := admin.admin_require_scope_manage(p_admin_user_id);
  v_id UUID := p_pack_id;
  v_prev JSONB;
  v_code TEXT;
  v_cont TEXT;
  v_aid UUID;
BEGIN
  IF COALESCE(btrim(p_name), '') = '' THEN
    RAISE EXCEPTION 'Name is required';
  END IF;

  IF v_id IS NULL THEN
    INSERT INTO admin.support_scope_packs (name, description, is_active, created_by, updated_by)
    VALUES (btrim(p_name), NULLIF(btrim(COALESCE(p_description, '')), ''), COALESCE(p_is_active, TRUE), v_admin, v_admin)
    RETURNING id INTO v_id;
  ELSE
    SELECT to_jsonb(p.*) INTO v_prev FROM admin.support_scope_packs p WHERE p.id = v_id;
    IF v_prev IS NULL THEN RAISE EXCEPTION 'Scope pack not found'; END IF;
    UPDATE admin.support_scope_packs
       SET name = btrim(p_name),
           description = NULLIF(btrim(COALESCE(p_description, '')), ''),
           is_active = COALESCE(p_is_active, TRUE),
           updated_by = v_admin,
           updated_at = NOW()
     WHERE id = v_id;
  END IF;

  DELETE FROM admin.support_scope_pack_countries WHERE pack_id = v_id;
  IF p_country_codes IS NOT NULL THEN
    FOREACH v_code IN ARRAY p_country_codes LOOP
      IF btrim(COALESCE(v_code, '')) <> '' THEN
        INSERT INTO admin.support_scope_pack_countries (pack_id, country_code)
        VALUES (v_id, upper(btrim(v_code)))
        ON CONFLICT DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  DELETE FROM admin.support_scope_pack_continents WHERE pack_id = v_id;
  IF p_continents IS NOT NULL THEN
    FOREACH v_cont IN ARRAY p_continents LOOP
      IF btrim(COALESCE(v_cont, '')) <> '' THEN
        INSERT INTO admin.support_scope_pack_continents (pack_id, continent)
        VALUES (v_id, btrim(v_cont))
        ON CONFLICT DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  DELETE FROM admin.support_scope_pack_admins WHERE pack_id = v_id;
  IF p_admin_user_ids IS NOT NULL THEN
    FOREACH v_aid IN ARRAY p_admin_user_ids LOOP
      IF v_aid IS NOT NULL THEN
        INSERT INTO admin.support_scope_pack_admins (pack_id, admin_user_id, assigned_by)
        VALUES (v_id, v_aid, v_admin)
        ON CONFLICT DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  PERFORM admin.log_admin_action(
    v_admin,
    CASE WHEN p_pack_id IS NULL THEN 'support.scopes.create' ELSE 'support.scopes.update' END,
    'support_scope_pack',
    v_id,
    jsonb_build_object(
      'name', btrim(p_name),
      'countries', COALESCE(p_country_codes, ARRAY[]::TEXT[]),
      'continents', COALESCE(p_continents, ARRAY[]::TEXT[]),
      'admin_ids', COALESCE(p_admin_user_ids, ARRAY[]::UUID[])
    ),
    v_prev,
    admin.admin_get_scope_pack(v_id, v_admin)
  );

  RETURN admin.admin_get_scope_pack(v_id, v_admin);
END;
$$;

CREATE OR REPLACE FUNCTION admin.admin_list_continents(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = admin, public
AS $$
  SELECT COALESCE(jsonb_agg(DISTINCT btrim(c.continent) ORDER BY btrim(c.continent)), '[]'::jsonb)
    FROM public.countries c
   WHERE COALESCE(c.is_active, TRUE) = TRUE
     AND NULLIF(btrim(c.continent), '') IS NOT NULL;
$$;

CREATE OR REPLACE FUNCTION admin.admin_list_active_countries(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = admin, public
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'code', c.code,
           'name', c.name,
           'continent', c.continent
         ) ORDER BY c.name), '[]'::jsonb)
    FROM public.countries c
   WHERE COALESCE(c.is_active, TRUE) = TRUE;
$$;

CREATE OR REPLACE FUNCTION admin.admin_packs_for_admin_user(p_target_admin_id UUID, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = admin, public
AS $$
BEGIN
  -- readable by scope managers or the target viewing self via admin user edit
  IF NOT admin.check_admin_permission(admin.admin_resolve_actor(p_admin_user_id), 'support.scopes.manage')
     AND NOT admin.check_admin_permission(admin.admin_resolve_actor(p_admin_user_id), 'admin.users.view')
     AND NOT admin.admin_is_unrestricted(admin.admin_resolve_actor(p_admin_user_id)) THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', p.id, 'display_id', NULLIF(p.display_id, ''), 'name', p.name, 'is_active', p.is_active)
           ORDER BY lower(p.name))
      FROM admin.support_scope_pack_admins spa
      JOIN admin.support_scope_packs p ON p.id = spa.pack_id
     WHERE spa.admin_user_id = p_target_admin_id
  ), '[]'::jsonb);
END;
$$;

GRANT EXECUTE ON FUNCTION admin.admin_list_scope_packs(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_get_scope_pack(UUID, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_get_scope_pack_by_key(TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_save_scope_pack(UUID, TEXT, TEXT, BOOLEAN, TEXT[], TEXT[], UUID[], UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_list_continents(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_list_active_countries(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin.admin_packs_for_admin_user(UUID, UUID) TO authenticated, service_role;

-- ── Nav ──────────────────────────────────────────────────────────────────────
INSERT INTO admin.nav_nodes (id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge)
VALUES (
  'a1b2c3d4-0220-4e5f-8a9b-0c1d2e3f4a5b'::uuid,
  'support-feedback:support:support:scope-packs',
  'support-feedback:support',
  'item',
  'Scope Packs',
  '/support/scope-packs',
  ARRAY['/support/scope-pack-detail']::text[],
  ARRAY['super_admin', 'system_admin']::text[],
  76,
  TRUE,
  NULL
)
ON CONFLICT (node_key) DO UPDATE SET
  parent_key = EXCLUDED.parent_key, label = EXCLUDED.label, path = EXCLUDED.path,
  active_paths = EXCLUDED.active_paths, roles = EXCLUDED.roles, sort_order = EXCLUDED.sort_order, is_active = EXCLUDED.is_active;

-- ── Field help ───────────────────────────────────────────────────────────────
INSERT INTO admin.field_help (help_key, title, purpose, examples, format_notes, extra_notes, module_code)
VALUES
  ('admin.support_scope_packs.name', 'Pack name',
   'A short name for this geography pack. Support admins assigned to it only see organisations in the chosen countries or continents.',
   E'- EMEA\n- Africa Support\n- APAC',
   NULL, NULL, 'support'),
  ('admin.support_scope_packs.description', 'Description',
   'Optional note for other admins about who this pack is for.',
   E'- Daytime support for European customers',
   NULL, NULL, 'support'),
  ('admin.support_scope_packs.is_active', 'Active',
   'Inactive packs do not grant scope, even if admins are still assigned.',
   'On', NULL, NULL, 'support'),
  ('admin.support_scope_packs.continents', 'Continents',
   'Every active country on these continents is included in the pack (via the countries list).',
   E'- Europe\n- Africa',
   'Matched case-insensitively to countries.continent.', NULL, 'support'),
  ('admin.support_scope_packs.countries', 'Countries',
   'Individual country codes to include, in addition to any continents.',
   E'- GB\n- KE\n- AE',
   'Use ISO codes from the active countries list.', NULL, 'support'),
  ('admin.support_scope_packs.admins', 'Assigned admins',
   'Admin users who receive this pack. An admin may belong to several packs; their scope is the union.',
   E'- support.emea@company.example',
   NULL, 'Super Admins stay unrestricted without packs.', 'support')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

-- ── Documentation guide row ──────────────────────────────────────────────────
INSERT INTO admin.documentation_guides (
  id, guide_id, title, file_name, category, module, description, target_roles, sort_order
)
VALUES (
  'b2c3d4e5-0220-4f6a-9b0c-1d2e3f4a5b6c'::uuid,
  'support-scope-packs-v220',
  'Support Scope Packs',
  'Support_Scope_Packs_v220_Guide.md',
  'Support',
  'support',
  'Reusable geography packs that limit which organisations, users and tickets a support admin can see.',
  ARRAY['super_admin', 'system_admin', 'support_admin']::text[],
  220
)
ON CONFLICT (guide_id) DO UPDATE SET
  title = EXCLUDED.title, file_name = EXCLUDED.file_name, category = EXCLUDED.category,
  module = EXCLUDED.module, description = EXCLUDED.description, target_roles = EXCLUDED.target_roles,
  sort_order = EXCLUDED.sort_order;

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v275_support_scope_pack_crud_nav.sql completed'; END $$;
