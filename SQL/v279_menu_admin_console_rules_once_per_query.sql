-- =============================================================================
-- Admin v279 — Admin console read rules on the menu tables: check once per query
-- (monorepo v1360 F76 / SQL v1682)
-- =============================================================================
-- v34 added read rules so the Admin console can read public.menu_items,
-- public.role_menu_items and public.roles. Postgres combines a table's read rules
-- with OR, so admin.can_view_content_menus() was also run for every row a
-- Platform or Simulator user reads at sign-in (monorepo SQL v1681: 8,770 buffer
-- reads for 1,300 role_menu_items rows).
--
-- The check does not depend on the row, so wrapping it in a sub-select makes
-- Postgres run it once per query. Who can read what is unchanged.
--
-- Safe to run more than once.
-- =============================================================================

DROP POLICY IF EXISTS menu_items_admin_console_select ON public.menu_items;
CREATE POLICY menu_items_admin_console_select
    ON public.menu_items
    FOR SELECT TO authenticated
    USING ((SELECT admin.can_view_content_menus()) AND COALESCE(is_deleted, FALSE) = FALSE);

DROP POLICY IF EXISTS role_menu_items_admin_console_select ON public.role_menu_items;
CREATE POLICY role_menu_items_admin_console_select
    ON public.role_menu_items
    FOR SELECT TO authenticated
    USING ((SELECT admin.can_view_content_menus()) AND COALESCE(is_deleted, FALSE) = FALSE);

DROP POLICY IF EXISTS roles_admin_console_select ON public.roles;
CREATE POLICY roles_admin_console_select
    ON public.roles
    FOR SELECT TO authenticated
    USING ((SELECT admin.can_view_content_menus()));

-- Check: each rule now wraps the check in a sub-select.
SELECT tablename, policyname, qual
FROM pg_policies
WHERE schemaname = 'public'
  AND policyname IN ('menu_items_admin_console_select', 'role_menu_items_admin_console_select', 'roles_admin_console_select')
ORDER BY tablename;
