/**
 * v293 (monorepo v1375) — Admin › System › Tracker Sync. The system defaults (public.tracker_settings: backup check
 * minutes, token reminder days, tries before a send fails, items read per check) and a health list per organisation
 * (connections by tracker and status, linked projects / tasks, failed / waiting sends, last check — never tokens or
 * task names). All through the SECURITY DEFINER RPCs in SQL/v293 (system.tracker_sync.view / .edit), reason required,
 * audited.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

export const TRACKER_CHECK_MINUTES = [15, 30, 60]

/** Whole-number fields, labels and the same ranges as admin_tracker_set_defaults (check minutes is a choice). */
export const TRACKER_NUMBER_FIELDS = [
  { key: 'max_tries', label: 'Tries before a send fails', min: 1, max: 10 },
  { key: 'items_per_check', label: 'Items read per check', min: 50, max: 2000 },
]

/** "14, 3" → [14, 3] (largest first, no repeats); null when it is not one to three whole numbers from 1 to 60. */
export function parseReminderDays(text) {
  const parts = String(text ?? '').split(',').map((s) => s.trim()).filter(Boolean)
  if (parts.length < 1 || parts.length > 3) return null
  const days = []
  for (const p of parts) {
    const n = Number(p)
    if (!Number.isInteger(n) || n < 1 || n > 60) return null
    if (!days.includes(n)) days.push(n)
  }
  return days.sort((a, b) => b - a)
}

/** Same checks as admin_tracker_set_defaults. Returns '' when fine. */
export function validateTrackerDefaults(values = {}) {
  if (!TRACKER_CHECK_MINUTES.includes(Number(values.check_minutes))) return 'Choose a backup check of 15, 30 or 60 minutes.'
  if (!parseReminderDays(values.pat_reminder_days)) return 'Token reminder days must be one to three whole numbers from 1 to 60, separated by commas.'
  for (const f of TRACKER_NUMBER_FIELDS) {
    const raw = String(values[f.key] ?? '').trim()
    const n = Number(raw)
    if (raw === '' || !Number.isInteger(n) || n < f.min || n > f.max) return `${f.label} must be a whole number between ${f.min} and ${f.max}.`
  }
  return ''
}

/** The health row's short state: what needs attention first. */
export function trackerHealthState(row = {}) {
  if (Number(row.needs_attention) > 0) return { variant: 'failed', label: 'Needs attention' }
  if (Number(row.failed) > 0) return { variant: 'pending', label: 'Failed sends' }
  if (Number(row.not_connected) > 0) return { variant: 'pending', label: 'Not connected' }
  if (Number(row.paused) > 0 && Number(row.connected) === 0) return { variant: 'pending', label: 'Paused' }
  return { variant: 'active', label: 'Healthy' }
}

export const fetchTrackerDefaults = () => rpc('admin_tracker_defaults')

export const setTrackerDefaults = (values, reason) => rpc('admin_tracker_set_defaults', {
  p_settings: {
    check_minutes: Number(values.check_minutes),
    pat_reminder_days: parseReminderDays(values.pat_reminder_days) || [],
    max_tries: Number(values.max_tries),
    items_per_check: Number(values.items_per_check),
  },
  p_reason: reason,
})

export const fetchTrackerHealth = () => rpc('admin_tracker_health')
