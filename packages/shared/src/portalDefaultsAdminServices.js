/**
 * v289 (monorepo v1371) — Admin › System › Portal Defaults. Reads and changes the system defaults and maximums for
 * client / donor portal guests (public.portal_settings, account_id NULL) through the SECURITY DEFINER RPCs in
 * SQL/v289 (permissions system.portal_evidence.view / .edit, reason required, audited). No guest, evidence or
 * portal content is ever returned. The acting admin comes from the session.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

/** Fields, labels and the same ranges as admin_portal_set_defaults (invite_days_default is checked against the max). */
export const PORTAL_DEFAULT_FIELDS = [
  { key: 'invite_days_default', label: 'Invitation length (days)', min: 1, max: 365 },
  { key: 'invite_days_max', label: 'Longest invitation (days)', min: 1, max: 365 },
  { key: 'code_minutes', label: 'Code valid for (minutes)', min: 5, max: 30 },
  { key: 'code_tries', label: 'Code tries', min: 3, max: 10 },
  { key: 'visit_hours', label: 'Visit length (hours)', min: 1, max: 24 },
  { key: 'max_guests', label: 'Guests per portal', min: 1, max: 200 },
  { key: 'reminder_working_days', label: 'Reminder after (working days)', min: 1, max: 30 },
]

export const fetchPortalDefaults = () => rpc('admin_portal_defaults')

export const setPortalDefaults = (values, reason) => {
  const settings = {}
  PORTAL_DEFAULT_FIELDS.forEach((f) => { settings[f.key] = Number(values[f.key]) })
  return rpc('admin_portal_set_defaults', { p_settings: settings, p_reason: reason })
}

/** Same checks as admin_portal_set_defaults. Returns '' when fine. */
export function validatePortalDefaults(values = {}) {
  for (const f of PORTAL_DEFAULT_FIELDS) {
    const raw = String(values[f.key] ?? '').trim()
    const n = Number(raw)
    if (raw === '' || !Number.isInteger(n) || n < f.min || n > f.max) {
      return `${f.label} must be a whole number between ${f.min} and ${f.max}.`
    }
  }
  if (Number(values.invite_days_default) > Number(values.invite_days_max)) {
    return 'Invitation length cannot be longer than the longest invitation.'
  }
  return ''
}
