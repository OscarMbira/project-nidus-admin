/**
 * v283 (monorepo v1365) — Admin › System › Early Warning Defaults. Reads the signal catalogue and
 * changes a signal's system defaults (on / off, Watch value, At-risk value) through the SECURITY DEFINER
 * RPCs in SQL/v283 (permissions system.early_warning.view / .edit, reason required, audited).
 * Organisations and projects can set their own values in Platform / Simulator; switching a signal off
 * here stops it everywhere. The acting admin comes from the session — no admin id is sent.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

export const EARLY_WARNING_GROUP_LABELS = { schedule: 'Schedule', risk: 'Risk', cost: 'Cost', activity: 'Activity' }
export const EARLY_WARNING_UNIT_LABELS = { days: 'Days', percent: 'Percent', count: 'Count', ratio: 'Ratio', flag: 'Yes / no' }
const APP_LABELS = { platform: 'Platform', simulator: 'Simulator', planner: 'Project Planner' }

export const fetchEarlyWarningSignals = async () => {
  const { data, error } = await rpc('admin_early_warning_signals')
  return { data: Array.isArray(data) ? data : [], error }
}

export const setEarlyWarningSignal = (signalCode, { enabled, watch, atRisk }, reason) =>
  rpc('admin_early_warning_set_signal', {
    p_signal_code: signalCode,
    p_enabled: !!enabled,
    p_watch: parseThresholdValue(watch),
    p_at_risk: parseThresholdValue(atRisk),
    p_reason: reason,
  })

/** Blank → null; otherwise a number (commas ignored). NaN when not a number. Pure; exported for tests. */
export function parseThresholdValue(value) {
  if (value === null || value === undefined || String(value).trim() === '') return null
  return Number(String(value).replace(/,/g, '').trim())
}

/** Same checks as admin_early_warning_set_signal. Returns '' when fine. Pure; exported for tests. */
export function validateEarlyWarningDefaults(signal, watch, atRisk) {
  const w = parseThresholdValue(watch)
  const a = parseThresholdValue(atRisk)
  if (w === null) return 'A Watch value is required.'
  if (Number.isNaN(w) || (a !== null && Number.isNaN(a))) return 'Enter a number.'
  if (['count', 'percent', 'ratio'].includes(signal?.unit) && (w < 0 || (a !== null && a < 0))) return 'Values cannot be negative.'
  if (a !== null && signal?.comparison === 'gte' && a < w) return 'At risk must be the same as or higher than Watch for this signal.'
  if (a !== null && ['lte', 'lt'].includes(signal?.comparison) && a > w) return 'At risk must be the same as or lower than Watch for this signal.'
  return ''
}

/** "Lower is worse" / "Higher is worse" for the signal's comparison. Pure. */
export function earlyWarningDirectionLabel(comparison) {
  return ['lte', 'lt'].includes(comparison) ? 'Lower is worse' : 'Higher is worse'
}

/** Platform, Simulator, Project Planner. Pure. */
export function earlyWarningAppsLabel(apps) {
  return (apps || []).map((a) => APP_LABELS[a] || a).join(', ')
}
