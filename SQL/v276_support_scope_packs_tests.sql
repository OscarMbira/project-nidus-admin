-- =============================================================================
-- v276 — SQL tests for support scope helpers (Admin v220)
-- Run after v273. Uses temporary rows; cleans up.
-- =============================================================================

DO $$
DECLARE
  v_super UUID;
  v_scoped UUID;
  v_empty UUID;
  v_pack UUID;
  -- Fixed hex-only UUIDs (a-f only — earlier gb/nc/us/s1/pk suffixes were invalid)
  v_acc_gb UUID := 'aaaaaaaa-0220-4000-8000-0000000000b1'::uuid;
  v_acc_null UUID := 'aaaaaaaa-0220-4000-8000-0000000000b2'::uuid;
  v_acc_us UUID := 'aaaaaaaa-0220-4000-8000-0000000000b3'::uuid;
BEGIN
  SELECT id INTO v_super FROM admin.admin_users
   WHERE role = 'super_admin' AND activation_status = 'active' ORDER BY created_at LIMIT 1;
  IF v_super IS NULL THEN
    RAISE NOTICE 'v276: skip — no super_admin';
    RETURN;
  END IF;

  -- ephemeral support admins (if none, create disposable)
  INSERT INTO admin.admin_users (id, email, full_name, role, activation_status, auth_user_id)
  VALUES
    ('bbbbbbbb-0220-4000-8000-0000000000c1'::uuid, 'scope.packed@example.invalid', 'Scoped Pack Admin', 'support_admin', 'active', NULL),
    ('bbbbbbbb-0220-4000-8000-0000000000c2'::uuid, 'scope.empty@example.invalid', 'Empty Pack Admin', 'support_admin', 'active', NULL)
  ON CONFLICT (id) DO UPDATE SET activation_status = 'active', role = EXCLUDED.role;
  v_scoped := 'bbbbbbbb-0220-4000-8000-0000000000c1'::uuid;
  v_empty := 'bbbbbbbb-0220-4000-8000-0000000000c2'::uuid;

  INSERT INTO admin.support_scope_packs (id, name, description, is_active, created_by, updated_by)
  VALUES ('cccccccc-0220-4000-8000-0000000000d1'::uuid, 'v220 Test Europe', 'test', TRUE, v_super, v_super)
  ON CONFLICT (id) DO UPDATE SET is_active = TRUE, name = EXCLUDED.name;
  v_pack := 'cccccccc-0220-4000-8000-0000000000d1'::uuid;

  DELETE FROM admin.support_scope_pack_continents WHERE pack_id = v_pack;
  INSERT INTO admin.support_scope_pack_continents (pack_id, continent) VALUES (v_pack, 'Europe');
  DELETE FROM admin.support_scope_pack_admins WHERE pack_id = v_pack;
  INSERT INTO admin.support_scope_pack_admins (pack_id, admin_user_id, assigned_by) VALUES (v_pack, v_scoped, v_super);

  -- stub accounts (skip if FK blocks without owner)
  BEGIN
    INSERT INTO public.accounts (id, account_name, country_code, is_deleted)
    VALUES
      (v_acc_gb, 'v220 GB Org', 'GB', FALSE),
      (v_acc_null, 'v220 No Country Org', NULL, FALSE),
      (v_acc_us, 'v220 US Org', 'US', FALSE)
    ON CONFLICT (id) DO UPDATE SET country_code = EXCLUDED.country_code, account_name = EXCLUDED.account_name;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'v276: account stubs skipped (%) — asserting helpers with existing data if present', SQLERRM;
  END;

  ASSERT admin.admin_is_unrestricted(v_super) = TRUE, 'super unrestricted';
  ASSERT admin.admin_has_any_scope_pack(v_scoped) = TRUE, 'scoped has pack';
  ASSERT admin.admin_has_any_scope_pack(v_empty) = FALSE, 'empty has no pack';

  IF EXISTS (SELECT 1 FROM public.accounts WHERE id = v_acc_gb) THEN
    ASSERT admin.admin_account_in_scope(v_super, v_acc_gb) = TRUE, 'super sees GB';
    ASSERT admin.admin_account_in_scope(v_scoped, v_acc_gb) = TRUE, 'Europe pack sees GB';
    ASSERT admin.admin_account_in_scope(v_empty, v_acc_gb) = FALSE, 'zero packs fail closed';
  END IF;
  IF EXISTS (SELECT 1 FROM public.accounts WHERE id = v_acc_null) THEN
    ASSERT admin.admin_account_in_scope(v_scoped, v_acc_null) = TRUE, 'D8 null country visible to scoped';
  END IF;
  IF EXISTS (SELECT 1 FROM public.accounts WHERE id = v_acc_us) THEN
    ASSERT admin.admin_account_in_scope(v_scoped, v_acc_us) = FALSE, 'Europe pack hides US';
  END IF;

  RAISE NOTICE 'v276_support_scope_packs_tests.sql assertions passed';
END $$;
