-- ============================================================================
-- v287: Offline Field Capture defaults — Admin controls (monorepo PRD/plan v1369, F11)
--
--   * Permissions: system.field_capture.view, system.field_capture.edit
--   * public.admin_field_capture_defaults()                       the system defaults + organisation override count
--   * public.admin_field_capture_set_defaults(settings, reason)   change the system defaults
--   * admin.nav_nodes: System › Field Capture Defaults (/system/field-capture)
--   * admin.field_help rows for the page's inputs
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files, like v285):
-- Admin writes ONLY the defaults row (account_id IS NULL) of public.field_capture_settings, ONLY through
-- admin_field_capture_set_defaults, gated by system.field_capture.edit, reason required, audited in
-- admin.log_admin_action. Organisation rows stay with each organisation's PMO admin in Platform
-- (PMO › Field capture). Admin never reads captured records, photos or device content.
-- Prerequisites: monorepo SQL v1712; Admin v225 (admin_require_public_site_permission), v253 (field help).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.field_capture.view', 'View Field Capture Defaults', 'system', 'See the system defaults for offline site and field capture'),
  ('system.field_capture.edit', 'Edit Field Capture Defaults', 'system', 'Change the system defaults for offline site and field capture (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.field_capture.view'),
  ('super_admin', 'system.field_capture.edit'),
  ('system_admin', 'system.field_capture.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Read ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_field_capture_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_row JSONB;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.field_capture.view', p_admin_user_id);
  v_row := (SELECT jsonb_build_object(
              'max_offline_projects', s.max_offline_projects,
              'pack_window_days', s.pack_window_days,
              'storage_cap_mb', s.storage_cap_mb,
              'photos_per_field', s.photos_per_field,
              'photos_per_record', s.photos_per_record,
              'photo_long_side_px', s.photo_long_side_px,
              'clear_after_days', s.clear_after_days,
              'created_at', s.created_at,
              'updated_at', s.updated_at,
              'updated_by_admin', s.updated_by_admin,
              'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
              FROM public.field_capture_settings s WHERE s.account_id IS NULL LIMIT 1);
  RETURN COALESCE(v_row, jsonb_build_object('max_offline_projects', 5, 'pack_window_days', 90, 'storage_cap_mb', 500,
                                            'photos_per_field', 10, 'photos_per_record', 20, 'photo_long_side_px', 1600,
                                            'clear_after_days', 30))
         || jsonb_build_object('organisation_overrides',
              (SELECT count(*) FROM public.field_capture_settings s WHERE s.account_id IS NOT NULL));
END;
$$;

-- ── Write ────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_field_capture_set_defaults(
  p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.field_capture.edit', p_admin_user_id);
  v_before JSONB;
  v_max    INT := (p_settings ->> 'max_offline_projects')::INT;
  v_window INT := (p_settings ->> 'pack_window_days')::INT;
  v_cap    INT := (p_settings ->> 'storage_cap_mb')::INT;
  v_field  INT := (p_settings ->> 'photos_per_field')::INT;
  v_record INT := (p_settings ->> 'photos_per_record')::INT;
  v_px     INT := (p_settings ->> 'photo_long_side_px')::INT;
  v_clear  INT := (p_settings ->> 'clear_after_days')::INT;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF v_max IS NULL OR v_max < 1 OR v_max > 20 THEN RAISE EXCEPTION 'Projects per device must be between 1 and 20'; END IF;
  IF v_window IS NULL OR v_window < 7 OR v_window > 365 THEN RAISE EXCEPTION 'Closed records kept for must be between 7 and 365 days'; END IF;
  IF v_cap IS NULL OR v_cap < 50 OR v_cap > 4000 THEN RAISE EXCEPTION 'Storage per device must be between 50 and 4000 MB'; END IF;
  IF v_field IS NULL OR v_field < 1 OR v_field > 50 THEN RAISE EXCEPTION 'Photos per field must be between 1 and 50'; END IF;
  IF v_record IS NULL OR v_record < 1 OR v_record > 100 THEN RAISE EXCEPTION 'Photos per record must be between 1 and 100'; END IF;
  IF v_field > v_record THEN RAISE EXCEPTION 'Photos per field cannot be more than photos per record'; END IF;
  IF v_px IS NULL OR v_px < 800 OR v_px > 3000 THEN RAISE EXCEPTION 'Photo long side must be between 800 and 3000 pixels'; END IF;
  IF v_clear IS NULL OR v_clear < 1 OR v_clear > 365 THEN RAISE EXCEPTION 'Clear unused devices after must be between 1 and 365 days'; END IF;

  v_before := (SELECT jsonb_build_object('max_offline_projects', s.max_offline_projects, 'pack_window_days', s.pack_window_days,
                                         'storage_cap_mb', s.storage_cap_mb, 'photos_per_field', s.photos_per_field,
                                         'photos_per_record', s.photos_per_record, 'photo_long_side_px', s.photo_long_side_px,
                                         'clear_after_days', s.clear_after_days)
                 FROM public.field_capture_settings s WHERE s.account_id IS NULL LIMIT 1);

  IF v_before IS NULL THEN
    INSERT INTO public.field_capture_settings (account_id, max_offline_projects, pack_window_days, storage_cap_mb, photos_per_field,
                                               photos_per_record, photo_long_side_px, clear_after_days, updated_by_admin)
    VALUES (NULL, v_max, v_window, v_cap, v_field, v_record, v_px, v_clear, v_admin);
  ELSE
    UPDATE public.field_capture_settings
       SET max_offline_projects = v_max, pack_window_days = v_window, storage_cap_mb = v_cap, photos_per_field = v_field,
           photos_per_record = v_record, photo_long_side_px = v_px, clear_after_days = v_clear,
           updated_by = NULL, updated_by_admin = v_admin, updated_at = NOW()
     WHERE account_id IS NULL;
  END IF;

  PERFORM admin.log_admin_action(v_admin, 'field_capture.defaults_updated', 'field_capture_settings', NULL,
                                 jsonb_build_object('reason', p_reason),
                                 v_before,
                                 jsonb_build_object('max_offline_projects', v_max, 'pack_window_days', v_window,
                                                    'storage_cap_mb', v_cap, 'photos_per_field', v_field,
                                                    'photos_per_record', v_record, 'photo_long_side_px', v_px,
                                                    'clear_after_days', v_clear));
  RETURN public.admin_field_capture_defaults(p_admin_user_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_field_capture_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_field_capture_set_defaults(JSONB, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_field_capture_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_field_capture_set_defaults(JSONB, TEXT, UUID) TO authenticated, service_role;

-- ── Navigation: System › Field Capture Defaults ──────────────────────────────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2871-4a1a-9c2a-1d7e5b928701'::uuid,
    'system-security:system:system:field-capture',
    'system-security:system',
    'item',
    'Field Capture Defaults',
    '/system/field-capture',
    ARRAY['/system/field-capture/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    200,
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
  ('admin.field_capture_settings.max_offline_projects', 'Projects per device', 'The system default for how many projects one person can keep on one device for working offline. Organisations can set their own.', '5', 'A whole number from 1 to 20.', NULL, 'admin_system'),
  ('admin.field_capture_settings.pack_window_days', 'Closed records kept for (days)', 'The system default for how long closed records stay in a device''s offline copy after they last changed. Open records are always kept.', '90', 'A whole number from 7 to 365.', NULL, 'admin_system'),
  ('admin.field_capture_settings.storage_cap_mb', 'Storage per device (MB)', 'The system default for the most offline data and waiting photos one device keeps. People are told to sync at 80%.', '500', 'A whole number from 50 to 4000.', NULL, 'admin_system'),
  ('admin.field_capture_settings.photos_per_field', 'Photos per field', 'The system default for the most photos one Photos field can hold.', '10', 'A whole number from 1 to 50, not more than photos per record.', NULL, 'admin_system'),
  ('admin.field_capture_settings.photos_per_record', 'Photos per record', 'The system default for the most photos one record can hold across its Photos fields.', '20', 'A whole number from 1 to 100.', NULL, 'admin_system'),
  ('admin.field_capture_settings.photo_long_side_px', 'Photo long side (pixels)', 'The system default size photos are made smaller to on the phone before they upload.', '1600', 'A whole number from 800 to 3000.', NULL, 'admin_system'),
  ('admin.field_capture_settings.clear_after_days', 'Clear unused devices after (days)', 'The system default for how long a device can go unopened before its offline copy is cleared. Changes not yet synced are kept.', '30', 'A whole number from 1 to 365.', NULL, 'admin_system'),
  ('admin.field_capture_settings.reason', 'Reason for the change', 'Why the defaults change. Kept in the audit log.', 'Raised the storage limit after the site tablet pilot', NULL, NULL, 'admin_system')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v287 applied: field capture defaults admin RPCs, permissions, System › Field Capture Defaults'; END $$;

SELECT max_offline_projects, pack_window_days, storage_cap_mb, photos_per_field, photos_per_record, photo_long_side_px, clear_after_days
  FROM public.field_capture_settings WHERE account_id IS NULL;
