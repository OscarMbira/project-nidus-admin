-- ============================================================================
-- v281: Allow Admin to add sections on product homepages
-- Monorepo PRD/plan: E:\project-nidus\projectprd\v1364_landing_page_conversion_fixes_PRD.md
--                    E:\project-nidus\projectplan\v1364_landing_page_conversion_fixes_plan.md
-- Admin plan:        E:\project-nidus-admin\projectplans\v221_admin_login_sign_in_plan.md
-- Prerequisites: monorepo SQL v1686, Admin SQL v231. Idempotent.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.admin_add_site_section(
  p_page_slug TEXT, p_section_key TEXT, p_section_type TEXT, p_changes JSONB DEFAULT '{}'::jsonb, p_admin_user_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, admin
AS $$
DECLARE
  v_admin UUID := public.admin_require_public_site_permission('system.public_site.edit', p_admin_user_id);
  v_key TEXT := lower(btrim(COALESCE(p_section_key, '')));
  v_order INT;
  v_id UUID;
BEGIN
  IF p_page_slug <> 'home'
     AND p_page_slug NOT IN ('platform-home', 'simulator-home', 'planner-home')
     AND NOT EXISTS (SELECT 1 FROM public.site_pages WHERE slug = p_page_slug) THEN
    RAISE EXCEPTION 'There is no site page %', p_page_slug;
  END IF;
  IF v_key !~ '^[a-z0-9_-]+$' THEN RAISE EXCEPTION 'Key: use lowercase letters, numbers, - and _'; END IF;
  IF EXISTS (SELECT 1 FROM public.site_sections WHERE page_slug = p_page_slug AND section_key = v_key) THEN
    RAISE EXCEPTION 'This page already has a section with key %', v_key;
  END IF;
  PERFORM public.admin_check_site_section_changes(COALESCE(p_changes, '{}'::jsonb));
  SELECT COALESCE(MAX(GREATEST(sort_order, COALESCE((draft->>'sort_order')::int, sort_order))), 0) + 10 INTO v_order
    FROM public.site_sections WHERE page_slug = p_page_slug;
  INSERT INTO public.site_sections (page_slug, section_key, section_type, sort_order, is_active, draft, created_by, updated_by)
  VALUES (p_page_slug, v_key, p_section_type, v_order, FALSE,
          COALESCE(p_changes, '{}'::jsonb) || jsonb_build_object('is_active', TRUE, 'sort_order', v_order), v_admin, v_admin)
  RETURNING id INTO v_id;
  PERFORM admin.log_admin_action(v_admin, 'site_section.create', 'site_section', v_id,
    jsonb_build_object('page_slug', p_page_slug, 'section_key', v_key, 'section_type', p_section_type), NULL, p_changes);
  RETURN v_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_add_site_section(TEXT, TEXT, TEXT, JSONB, UUID) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
SELECT 'v281 applied' AS status;
