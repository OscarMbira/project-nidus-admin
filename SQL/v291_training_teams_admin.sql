-- ============================================================================
-- v291: Simulator training teams — Admin controls (monorepo PRD/plan v1373, slice 8: T11, T6a)
--
--   * Permissions: system.training_teams.view, system.training_teams.edit
--   * public.admin_training_defaults()                          system defaults row of sim.training_settings + team counts
--   * public.admin_training_set_defaults(settings, reason)      minimum seats, reminders, grace, history, levels, fallback
--   * public.admin_training_teams()                             every team: name, owner email, status, seats, dates,
--                                                               payments (no learner names, no results)
--   * public.admin_training_team_adjust(team, extend_to, add_seats, reason)   support fix: extend the paid-until date and /
--                                                               or add seats, logged in sim.team_payments as admin_adjust
--   * public.admin_sim_competencies()                           competency list for the rubric competency picker
--   * public.admin_sim_ai_upsert_criterion(...)                 now also saves competency_key (T6a)
--   * ID generation rules: sim.training_cohorts (SCOH), sim.training_assignments (SASG)
--   * admin.nav_nodes: System › Training Teams (/system/training-teams), after Donor Reporting Defaults
--   * admin.field_help rows for the page's inputs and the rubric competency field
--
-- Narrow cross-schema exception (documented in both CLAUDE.md files):
-- Admin reads and writes ONLY the system defaults row (team_id IS NULL) of sim.training_settings, reads team summaries
-- (owner email, status, seats, dates, payments) from sim.team_subscriptions / sim.team_payments, changes a team's
-- expires_at / seat_limit through admin_training_team_adjust, reads sim.role_competencies, and sets
-- sim.scenario_rubrics.competency_key — only through these functions, gated by system.training_teams.view / .edit
-- (rubric: ai.simulator.author), reason required, audited in admin.log_admin_action. Learner names, cohorts,
-- assignments and results are never returned.
-- Prerequisites: monorepo SQL v1741–v1742; Admin v225 (admin_require_public_site_permission), v239 (rubric RPCs),
-- v253 (field help). Run after monorepo v1746 and before monorepo v1747 (the demo cohort gets its SCOH reference).
-- Idempotent.
-- ============================================================================

INSERT INTO admin.admin_permissions (permission_key, permission_name, category, description)
VALUES
  ('system.training_teams.view', 'View Training Teams', 'system', 'See Simulator training teams (no learner details) and the training defaults'),
  ('system.training_teams.edit', 'Edit Training Teams', 'system', 'Change the training defaults and extend or add seats to a team (reason required, audited)')
ON CONFLICT (permission_key) DO UPDATE SET
  permission_name = EXCLUDED.permission_name, category = EXCLUDED.category, description = EXCLUDED.description;

INSERT INTO admin.role_permissions (role, permission_key)
VALUES
  ('super_admin', 'system.training_teams.view'),
  ('super_admin', 'system.training_teams.edit'),
  ('system_admin', 'system.training_teams.view')
ON CONFLICT (role, permission_key) DO NOTHING;

-- ── Defaults: read ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_training_defaults(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
DECLARE
  v_defaults JSONB;
BEGIN
  PERFORM public.admin_require_public_site_permission('system.training_teams.view', p_admin_user_id);
  v_defaults := (SELECT jsonb_build_object(
                   'min_seats', s.min_seats, 'remind_days_before', s.remind_days_before,
                   'renewal_remind_days', to_jsonb(s.renewal_remind_days), 'grace_days', s.grace_days,
                   'history_months', s.history_months, 'level_developing', s.level_developing,
                   'level_competent', s.level_competent, 'level_advanced', s.level_advanced,
                   'score_fallback_pct', s.score_fallback_pct, 'updated_at', s.updated_at,
                   'updated_by_name', (SELECT COALESCE(NULLIF(btrim(au.full_name), ''), au.email) FROM admin.admin_users au WHERE au.id = s.updated_by_admin))
                   FROM sim.training_settings s WHERE s.team_id IS NULL LIMIT 1);
  RETURN jsonb_build_object(
    'defaults', v_defaults,
    'teams', jsonb_build_object(
      'active', (SELECT count(*) FROM sim.team_subscriptions t WHERE t.status = 'active'),
      'grace',  (SELECT count(*) FROM sim.team_subscriptions t WHERE t.status = 'grace'),
      'ended',  (SELECT count(*) FROM sim.team_subscriptions t WHERE t.status IN ('ended', 'cancelled', 'expired'))));
END;
$$;

-- ── Defaults: write ──────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_training_set_defaults(p_settings JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
DECLARE
  v_admin   UUID := public.admin_require_public_site_permission('system.training_teams.edit', p_admin_user_id);
  v_min     INT := (p_settings ->> 'min_seats')::INT;
  v_remind  INT := (p_settings ->> 'remind_days_before')::INT;
  v_renew   INT[];
  v_grace   INT := (p_settings ->> 'grace_days')::INT;
  v_hist    INT := (p_settings ->> 'history_months')::INT;
  v_dev     NUMERIC := (p_settings ->> 'level_developing')::NUMERIC;
  v_comp    NUMERIC := (p_settings ->> 'level_competent')::NUMERIC;
  v_adv     NUMERIC := (p_settings ->> 'level_advanced')::NUMERIC;
  v_fall    INT := (p_settings ->> 'score_fallback_pct')::INT;
  v_before  JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF jsonb_typeof(p_settings -> 'renewal_remind_days') = 'array' THEN
    v_renew := ARRAY(SELECT DISTINCT x::INT FROM jsonb_array_elements_text(p_settings -> 'renewal_remind_days') x ORDER BY 1 DESC);
  END IF;
  IF v_min IS NULL OR v_min < 1 OR v_min > 500 THEN RAISE EXCEPTION 'Minimum seats must be between 1 and 500'; END IF;
  IF v_remind IS NULL OR v_remind < 1 OR v_remind > 30 THEN RAISE EXCEPTION 'Assignment reminder must be between 1 and 30 days'; END IF;
  IF v_renew IS NULL OR cardinality(v_renew) = 0 OR cardinality(v_renew) > 5
     OR EXISTS (SELECT 1 FROM unnest(v_renew) d WHERE d < 1 OR d > 60) THEN
    RAISE EXCEPTION 'Renewal reminders: one to five days between 1 and 60';
  END IF;
  IF v_grace IS NULL OR v_grace < 0 OR v_grace > 60 THEN RAISE EXCEPTION 'Read-only period must be between 0 and 60 days'; END IF;
  IF v_hist IS NULL OR v_hist < 1 OR v_hist > 60 THEN RAISE EXCEPTION 'History must be kept between 1 and 60 months'; END IF;
  IF v_dev IS NULL OR v_comp IS NULL OR v_adv IS NULL OR v_dev < 1 OR v_adv > 4 OR v_dev > v_comp OR v_comp > v_adv THEN
    RAISE EXCEPTION 'Level thresholds must be between 1 and 4, with Developing ≤ Competent ≤ Advanced';
  END IF;
  IF v_fall IS NULL OR v_fall < 1 OR v_fall > 100 THEN RAISE EXCEPTION 'Score fallback must be between 1 and 100 percent'; END IF;

  v_before := (SELECT to_jsonb(s) - 'id' - 'team_id' - 'updated_at' - 'updated_by_admin' FROM sim.training_settings s WHERE s.team_id IS NULL LIMIT 1);
  IF v_before IS NULL THEN
    INSERT INTO sim.training_settings (team_id, min_seats, remind_days_before, renewal_remind_days, grace_days, history_months,
                                       level_developing, level_competent, level_advanced, score_fallback_pct, updated_by_admin)
    VALUES (NULL, v_min, v_remind, v_renew, v_grace, v_hist, v_dev, v_comp, v_adv, v_fall, v_admin);
  ELSE
    UPDATE sim.training_settings
       SET min_seats = v_min, remind_days_before = v_remind, renewal_remind_days = v_renew, grace_days = v_grace,
           history_months = v_hist, level_developing = v_dev, level_competent = v_comp, level_advanced = v_adv,
           score_fallback_pct = v_fall, updated_by_admin = v_admin, updated_at = NOW()
     WHERE team_id IS NULL;
  END IF;
  PERFORM admin.log_admin_action(v_admin, 'training_teams.defaults_updated', 'sim_training_settings', NULL,
                                 jsonb_build_object('reason', p_reason), v_before,
                                 (SELECT to_jsonb(s) - 'id' - 'team_id' - 'updated_at' - 'updated_by_admin' FROM sim.training_settings s WHERE s.team_id IS NULL LIMIT 1));
  RETURN public.admin_training_defaults(p_admin_user_id);
END;
$$;

-- ── Teams: list (no learner details) ─────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_training_teams(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('system.training_teams.view', p_admin_user_id);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', t.id, 'name', COALESCE(NULLIF(t.team_name, ''), 'Training team'),
             'owner_email', (SELECT u.email FROM auth.users u WHERE u.id = t.owner_user_id),
             'status', t.status, 'billing_cycle', t.billing_cycle, 'seat_limit', t.seat_limit,
             'seats_used', (SELECT count(*) FROM sim.team_subscription_seats s WHERE s.team_subscription_id = t.id AND s.status <> 'revoked'),
             'cohorts', (SELECT count(*) FROM sim.training_cohorts c WHERE c.team_id = t.id AND NOT c.is_deleted),
             'started_at', t.started_at, 'expires_at', t.expires_at, 'grace_until', t.grace_until, 'history_until', t.history_until,
             'created_at', t.created_at,
             'payments', COALESCE((SELECT jsonb_agg(jsonb_build_object('action', p.action, 'seats', p.seats, 'amount', p.amount,
                                                                       'currency', p.currency, 'reference', p.reference,
                                                                       'period_end', p.period_end, 'created_at', p.created_at, 'note', p.note)
                                                    ORDER BY p.created_at DESC)
                                     FROM sim.team_payments p WHERE p.team_id = t.id), '[]'::jsonb))
           ORDER BY lower(COALESCE(t.team_name, '')), t.created_at)
      FROM sim.team_subscriptions t), '[]'::jsonb);
END;
$$;

-- ── Teams: support adjustment ────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_training_team_adjust(p_team UUID, p_extend_to DATE, p_add_seats INT, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
DECLARE
  v_admin  UUID := public.admin_require_public_site_permission('system.training_teams.edit', p_admin_user_id);
  v_t      sim.team_subscriptions;
  v_add    INT := COALESCE(p_add_seats, 0);
  v_until  TIMESTAMPTZ;
  v_before JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  v_t := (SELECT t FROM sim.team_subscriptions t WHERE t.id = p_team FOR UPDATE);
  IF v_t.id IS NULL THEN RAISE EXCEPTION 'Team not found'; END IF;
  IF p_extend_to IS NULL AND v_add = 0 THEN RAISE EXCEPTION 'Choose a new paid-until date or seats to add'; END IF;
  IF v_add < 0 OR v_add > 1000 THEN RAISE EXCEPTION 'Seats to add must be between 0 and 1000'; END IF;
  IF p_extend_to IS NOT NULL AND p_extend_to <= CURRENT_DATE THEN RAISE EXCEPTION 'The new paid-until date must be in the future'; END IF;
  IF p_extend_to IS NOT NULL AND v_t.expires_at IS NOT NULL AND p_extend_to::TIMESTAMPTZ <= v_t.expires_at THEN
    RAISE EXCEPTION 'The new paid-until date must be after the current one';
  END IF;

  v_before := jsonb_build_object('status', v_t.status, 'expires_at', v_t.expires_at, 'seat_limit', v_t.seat_limit);
  v_until := CASE WHEN p_extend_to IS NULL THEN v_t.expires_at ELSE (p_extend_to::TIMESTAMP + INTERVAL '23 hours 59 minutes')::TIMESTAMPTZ END;
  UPDATE sim.team_subscriptions
     SET expires_at = v_until,
         seat_limit = seat_limit + v_add,
         status = CASE WHEN p_extend_to IS NOT NULL THEN 'active' ELSE status END,
         grace_until = CASE WHEN p_extend_to IS NOT NULL THEN NULL ELSE grace_until END,
         ended_at = CASE WHEN p_extend_to IS NOT NULL THEN NULL ELSE ended_at END,
         history_until = CASE WHEN p_extend_to IS NOT NULL THEN NULL ELSE history_until END,
         updated_at = NOW()
   WHERE id = p_team;
  INSERT INTO sim.team_payments (team_id, reference, paynow_reference, action, seats, billing_cycle, amount, currency, period_start, period_end, note)
  VALUES (p_team, 'ADMIN-' || to_char(NOW(), 'YYYYMMDDHH24MISS'), 'admin:' || gen_random_uuid()::TEXT, 'admin_adjust', v_add,
          v_t.billing_cycle, 0, COALESCE(v_t.currency, 'USD'), NOW(), v_until, left(btrim(p_reason), 500));
  PERFORM admin.log_admin_action(v_admin, 'training_teams.team_adjusted', 'sim_team_subscription', p_team,
                                 jsonb_build_object('reason', p_reason, 'add_seats', v_add, 'extend_to', p_extend_to), v_before,
                                 (SELECT jsonb_build_object('status', t.status, 'expires_at', t.expires_at, 'seat_limit', t.seat_limit)
                                    FROM sim.team_subscriptions t WHERE t.id = p_team));
  RETURN jsonb_build_object('id', p_team);
END;
$$;

-- ── Competencies for the rubric picker (T6a) ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_sim_competencies(p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
BEGIN
  PERFORM public.admin_require_public_site_permission('ai.simulator.author', p_admin_user_id);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('key', x.competency_key, 'label', x.competency_label) ORDER BY lower(x.competency_label))
      FROM (SELECT DISTINCT ON (rc.competency_key) rc.competency_key, rc.competency_label
              FROM sim.role_competencies rc WHERE rc.is_active ORDER BY rc.competency_key, rc.sort_order) x), '[]'::jsonb);
END;
$$;

-- ── Rubric criterion: now saves competency_key (T6a) ─────────────────────────
CREATE OR REPLACE FUNCTION public.admin_sim_ai_upsert_criterion(p_scenario_id UUID, p_criterion JSONB, p_reason TEXT, p_admin_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, sim, admin SET row_security = off
AS $$
DECLARE
  v_admin UUID := public.admin_require_public_site_permission('ai.simulator.author', p_admin_user_id);
  v_key TEXT := p_criterion ->> 'criterion_key';
  v_comp TEXT := NULLIF(btrim(COALESCE(p_criterion ->> 'competency_key', '')), '');
  v_before JSONB; v_after JSONB;
BEGIN
  IF COALESCE(btrim(p_reason), '') = '' THEN RAISE EXCEPTION 'A reason is required'; END IF;
  IF NOT EXISTS (SELECT 1 FROM sim.scenarios WHERE id = p_scenario_id) THEN RAISE EXCEPTION 'Scenario not found'; END IF;
  IF v_key IS NULL OR v_key !~ '^[a-z][a-z0-9_]{1,40}$' THEN RAISE EXCEPTION 'Criterion key must be lower_snake_case'; END IF;
  IF COALESCE(btrim(p_criterion ->> 'title'), '') = '' THEN RAISE EXCEPTION 'A title is required'; END IF;
  IF COALESCE((p_criterion ->> 'weight')::numeric, 0) <= 0 THEN RAISE EXCEPTION 'Weight must be more than 0'; END IF;
  IF jsonb_typeof(p_criterion -> 'levels') <> 'array' OR jsonb_array_length(p_criterion -> 'levels') <> 4
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(p_criterion -> 'levels') l
                 WHERE (l ->> 'level')::int NOT BETWEEN 1 AND 4 OR COALESCE(btrim(l ->> 'descriptor'), '') = '') THEN
    RAISE EXCEPTION 'Describe each of the four levels';
  END IF;
  IF COALESCE(p_criterion ->> 'applies_to', 'both') NOT IN ('decision', 'run_end', 'both') THEN RAISE EXCEPTION 'Unknown assessment point'; END IF;
  IF v_comp IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sim.role_competencies rc WHERE rc.competency_key = v_comp AND rc.is_active) THEN
    RAISE EXCEPTION 'Unknown competency';
  END IF;

  SELECT to_jsonb(r) INTO v_before FROM sim.scenario_rubrics r WHERE r.scenario_id = p_scenario_id AND r.criterion_key = v_key;
  INSERT INTO sim.scenario_rubrics (scenario_id, criterion_key, title, description, weight, levels, applies_to, sort_order, is_active,
                                    competency_key, updated_by_admin)
  VALUES (p_scenario_id, v_key, btrim(p_criterion ->> 'title'), NULLIF(btrim(p_criterion ->> 'description'), ''), (p_criterion ->> 'weight')::numeric,
          p_criterion -> 'levels', COALESCE(p_criterion ->> 'applies_to', 'both'), COALESCE((p_criterion ->> 'sort_order')::int, 100),
          COALESCE((p_criterion ->> 'is_active')::boolean, TRUE), v_comp, v_admin)
  ON CONFLICT (scenario_id, criterion_key) DO UPDATE SET
    title = EXCLUDED.title, description = EXCLUDED.description, weight = EXCLUDED.weight, levels = EXCLUDED.levels,
    applies_to = EXCLUDED.applies_to, sort_order = EXCLUDED.sort_order, is_active = EXCLUDED.is_active,
    competency_key = EXCLUDED.competency_key, updated_at = NOW(), updated_by_admin = EXCLUDED.updated_by_admin;
  SELECT to_jsonb(r) INTO v_after FROM sim.scenario_rubrics r WHERE r.scenario_id = p_scenario_id AND r.criterion_key = v_key;
  PERFORM admin.log_admin_action(v_admin, 'ai.sim_rubric_upsert', 'sim_scenario', p_scenario_id,
    jsonb_build_object('reason', p_reason, 'criterion', v_key), v_before, v_after);
  RETURN v_after;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_training_defaults(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_training_set_defaults(JSONB, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_training_teams(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_training_team_adjust(UUID, DATE, INT, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_sim_competencies(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_training_defaults(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_training_set_defaults(JSONB, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_training_teams(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_training_team_adjust(UUID, DATE, INT, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_sim_competencies(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_sim_ai_upsert_criterion(UUID, JSONB, TEXT, UUID) TO authenticated, service_role;

-- ── ID generation rules (rule 16.2) ──────────────────────────────────────────
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('sim.training_cohorts', 'SCOH', 'STCH', 'Simulator training team cohorts'),
      ('sim.training_assignments', 'SASG', 'STAS', 'Simulator training team assignments')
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
      RAISE NOTICE 'v291: % rule skipped (table missing or rule already exists)', r.target;
    END IF;
  END LOOP;
END $$;

-- ── Navigation: System › Training Teams (after Donor Reporting Defaults) ──────
INSERT INTO admin.nav_nodes (
    id, node_key, parent_key, node_type, label, path, active_paths, roles, sort_order, is_active, badge
)
VALUES (
    'a1b2c3d4-2911-4a1a-9c2a-1d7e5b929101'::uuid,
    'system-security:system:system:training-teams',
    'system-security:system',
    'item',
    'Training Teams',
    '/system/training-teams',
    ARRAY['/system/training-teams/']::text[],
    ARRAY['super_admin', 'system_admin']::text[],
    204,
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
  ('admin.training_settings.min_seats', 'Minimum seats', 'The fewest seats a new training team can be bought with.', '5', 'Whole number from 1 to 500.', 'Adding seats to an existing team has no minimum.', 'admin_system'),
  ('admin.training_settings.remind_days_before', 'Assignment reminder (days)', 'How many days before an assignment is due learners who have not finished it are reminded.', '3', 'Whole days from 1 to 30.', NULL, 'admin_system'),
  ('admin.training_settings.renewal_remind_days', 'Renewal reminders (days before)', 'On which days before the paid period ends the team owner is reminded to renew.', '14, 3', 'One to five whole days from 1 to 60, separated by commas.', NULL, 'admin_system'),
  ('admin.training_settings.grace_days', 'Read-only period (days)', 'How long a team stays readable after its paid period ends, before it ends. Learners keep their seats and access to results during it.', '14', 'Whole days from 0 to 60.', NULL, 'admin_system'),
  ('admin.training_settings.history_months', 'Keep history (months)', 'How long an ended team''s owner and instructors can still see its results.', '12', 'Whole months from 1 to 60.', 'Learners always keep their own certificates.', 'admin_system'),
  ('admin.training_settings.level_developing', 'Developing from', 'The average AI Assessor level (1–4) from which a competency counts as Developing. Below it is Beginning.', '2', 'From 1 to 4, one decimal.', NULL, 'admin_system'),
  ('admin.training_settings.level_competent', 'Competent from', 'The average AI Assessor level from which a competency counts as Competent. Certificates need every rated competency at this level.', '3', 'From 1 to 4, one decimal.', NULL, 'admin_system'),
  ('admin.training_settings.level_advanced', 'Advanced from', 'The average AI Assessor level from which a competency counts as Advanced.', '3.6', 'From 1 to 4, one decimal.', NULL, 'admin_system'),
  ('admin.training_settings.score_fallback_pct', 'Score fallback (%)', 'When a learner has no AI Assessor ratings yet, the run score that counts as competent and as passing a scenario assignment without its own pass mark.', '70', 'From 1 to 100 percent.', NULL, 'admin_system'),
  ('admin.training_settings.reason', 'Reason for the change', 'Why the change is made. Kept in the audit log.', 'Customers asked for a longer read-only period', NULL, NULL, 'admin_system'),
  ('admin.training_teams.extend_to', 'New paid-until date', 'Moves the team''s paid-until date later, for example after a payment problem was fixed outside Paynow. A team in its read-only period or ended becomes active again.', '{example_date}', 'Must be after the current paid-until date.', NULL, 'admin_system'),
  ('admin.training_teams.add_seats', 'Seats to add', 'Free seats added to the team as a support fix. Nothing is charged.', '2', 'Whole number from 0 to 1000.', NULL, 'admin_system'),
  ('admin.training_teams.reason', 'Reason for the change', 'Why the team is changed. Kept in the audit log and on the team''s payment history.', 'Paid by bank transfer, reference EXAMPLE-123', NULL, NULL, 'admin_system'),
  ('admin.sim_scenario_rubrics.competency_key', 'Competency', 'The competency this criterion''s ratings count towards on training teams and certificates. Leave empty if it does not measure one.', 'Risk management', NULL, 'Criteria without a competency still count in the run''s AI Assessor score.', 'admin_rest')
ON CONFLICT (help_key, form_key, locale) DO UPDATE SET
  title = EXCLUDED.title, purpose = EXCLUDED.purpose, examples = EXCLUDED.examples,
  format_notes = EXCLUDED.format_notes, extra_notes = EXCLUDED.extra_notes,
  module_code = EXCLUDED.module_code, is_active = TRUE, updated_at = NOW();

NOTIFY pgrst, 'reload schema';
DO $$ BEGIN RAISE NOTICE 'v291 applied: training teams admin RPCs, permissions, rubric competency, ID rules, System › Training Teams'; END $$;

SELECT target_table, table_abbreviation, generation_mode, is_active
  FROM admin.id_generation_rules
 WHERE target_table IN ('sim.training_cohorts', 'sim.training_assignments');
