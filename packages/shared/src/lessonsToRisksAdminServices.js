/**
 * v284 (monorepo v1367) — Admin › System › Lessons to Risks Defaults. Reads and changes the system defaults
 * used to suggest risks from earlier lessons, through the SECURITY DEFINER RPCs in SQL/v284
 * (permissions system.lessons_to_risks.view / .edit, reason required, audited). Organisations can set their
 * own values on the Lesson Reuse page in Platform / Simulator. The acting admin comes from the session.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

export const fetchLessonsToRisksDefaults = () => rpc('admin_lessons_to_risks_defaults')

export const setLessonsToRisksDefaults = (values, reason) =>
  rpc('admin_lessons_to_risks_set_defaults', {
    p_max: Number(values.max_suggestions),
    p_min: Number(values.min_score),
    p_threshold: Number(values.promote_threshold),
    p_prompt: !!values.prompt_after_create,
    p_reason: reason,
  })

/** Same checks as admin_lessons_to_risks_set_defaults. Returns '' when fine. Pure; exported for tests. */
export function validateLessonsToRisksDefaults({ max_suggestions, min_score, promote_threshold }) {
  const blank = (v) => v === null || v === undefined || String(v).trim() === ''
  if (blank(max_suggestions) || blank(min_score) || blank(promote_threshold)) return 'Fill in every value.'
  const max = Number(max_suggestions)
  const min = Number(min_score)
  const thr = Number(promote_threshold)
  if (!Number.isInteger(max) || max < 1 || max > 50) return 'Number of suggestions must be a whole number between 1 and 50.'
  if (!Number.isFinite(min) || min < 0 || min > 1) return 'Minimum match must be between 0 and 1.'
  if (!Number.isInteger(thr) || thr < 1 || thr > 100) return 'Suggest promoting after must be a whole number between 1 and 100.'
  return ''
}
