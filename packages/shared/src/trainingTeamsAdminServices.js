/**
 * v291 (monorepo v1373) — Admin › System › Training Teams. Simulator training teams: the system defaults
 * (sim.training_settings, team_id NULL), the list of teams (owner email, status, seats, dates, payments — never learner
 * names or results) and a support adjustment (later paid-until date and / or free seats), plus the competency list
 * for the AI Assessor rubric picker. All through the SECURITY DEFINER RPCs in SQL/v291 (system.training_teams.view /
 * .edit; rubric: ai.simulator.author), reason required, audited. The acting admin comes from the session.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

/** Number fields, labels and the same ranges as admin_training_set_defaults. */
export const TRAINING_DEFAULT_FIELDS = [
  { key: 'min_seats', label: 'Minimum seats', min: 1, max: 500, step: 1 },
  { key: 'remind_days_before', label: 'Assignment reminder (days)', min: 1, max: 30, step: 1 },
  { key: 'grace_days', label: 'Read-only period (days)', min: 0, max: 60, step: 1 },
  { key: 'history_months', label: 'Keep history (months)', min: 1, max: 60, step: 1 },
  { key: 'level_developing', label: 'Developing from', min: 1, max: 4, step: 0.1 },
  { key: 'level_competent', label: 'Competent from', min: 1, max: 4, step: 0.1 },
  { key: 'level_advanced', label: 'Advanced from', min: 1, max: 4, step: 0.1 },
  { key: 'score_fallback_pct', label: 'Score fallback (%)', min: 1, max: 100, step: 1 },
]

export const TRAINING_TEAM_STATUS = { active: 'Active', grace: 'Read-only', ended: 'Ended', cancelled: 'Cancelled', expired: 'Expired', past_due: 'Payment due' }

/** "14, 3" → [14, 3] (unique, largest first); null when any part is not a whole number. */
export function parseRenewalDays(text) {
  const parts = String(text ?? '').split(/[,;\s]+/).map((s) => s.trim()).filter(Boolean)
  if (!parts.length || parts.some((p) => !/^\d+$/.test(p))) return null
  return [...new Set(parts.map(Number))].sort((a, b) => b - a)
}

/** Same checks as admin_training_set_defaults. Returns '' when fine. */
export function validateTrainingDefaults(values = {}) {
  for (const f of TRAINING_DEFAULT_FIELDS) {
    const raw = String(values[f.key] ?? '').trim()
    const n = Number(raw)
    const whole = f.step === 1
    if (raw === '' || !Number.isFinite(n) || (whole && !Number.isInteger(n)) || n < f.min || n > f.max) {
      return `${f.label} must be ${whole ? 'a whole number' : 'a number'} between ${f.min} and ${f.max}.`
    }
  }
  const days = parseRenewalDays(values.renewal_remind_days)
  if (!days || days.length > 5 || days.some((d) => d < 1 || d > 60)) return 'Renewal reminders: one to five whole days between 1 and 60, separated by commas.'
  const dev = Number(values.level_developing)
  const comp = Number(values.level_competent)
  const adv = Number(values.level_advanced)
  if (!(dev <= comp && comp <= adv)) return 'Levels must go up: Developing ≤ Competent ≤ Advanced.'
  return ''
}

/** Same checks as admin_training_team_adjust (reason is asked by the confirm dialog). Returns '' when fine. */
export function validateTeamAdjust({ extendTo = '', addSeats = '' } = {}, team = {}, today = new Date().toISOString().slice(0, 10)) {
  const seats = String(addSeats).trim() === '' ? 0 : Number(addSeats)
  if (!Number.isInteger(seats) || seats < 0 || seats > 1000) return 'Seats to add must be a whole number between 0 and 1000.'
  if (!extendTo && seats === 0) return 'Choose a new paid-until date or seats to add.'
  if (extendTo && extendTo <= today) return 'The new paid-until date must be in the future.'
  if (extendTo && team.expires_at && extendTo <= String(team.expires_at).slice(0, 10)) return 'The new paid-until date must be after the current one.'
  return ''
}

export const fetchTrainingDefaults = () => rpc('admin_training_defaults')

export const setTrainingDefaults = (values, reason) => {
  const settings = { renewal_remind_days: parseRenewalDays(values.renewal_remind_days) }
  TRAINING_DEFAULT_FIELDS.forEach((f) => { settings[f.key] = Number(values[f.key]) })
  return rpc('admin_training_set_defaults', { p_settings: settings, p_reason: reason })
}

export const fetchTrainingTeams = () => rpc('admin_training_teams')

export const adjustTrainingTeam = (teamId, { extendTo, addSeats }, reason) =>
  rpc('admin_training_team_adjust', {
    p_team: teamId,
    p_extend_to: extendTo || null,
    p_add_seats: String(addSeats ?? '').trim() === '' ? 0 : Number(addSeats),
    p_reason: reason,
  })

export const fetchSimCompetencies = () => rpc('admin_sim_competencies')
