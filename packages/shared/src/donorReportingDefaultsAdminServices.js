/**
 * v290 (monorepo v1372) — Admin › System › Donor Reporting Defaults. Reads and changes the system defaults for donor
 * and grant reporting (public.donor_reporting_settings, account_id NULL) through the SECURITY DEFINER RPCs in
 * SQL/v290 (permissions system.donor_reporting.view / .edit, reason required, audited). No grant, report, figure or
 * sign-off is ever returned. The acting admin comes from the session.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

/** Fields, labels and the same ranges as admin_donor_reporting_set_defaults. */
export const DONOR_REPORTING_DEFAULT_FIELDS = [
  { key: 'reminder_days_before', label: 'Remind before due (days)', min: 1, max: 60, step: 1 },
  { key: 'variance_threshold_pct', label: 'Variance threshold (%)', min: 1, max: 100, step: 0.01 },
  { key: 'due_days_after_period', label: 'Days to submit', min: 1, max: 120, step: 1 },
]

export const fetchDonorReportingDefaults = () => rpc('admin_donor_reporting_defaults')

export const setDonorReportingDefaults = (values, reason) => {
  const settings = {}
  DONOR_REPORTING_DEFAULT_FIELDS.forEach((f) => { settings[f.key] = Number(values[f.key]) })
  return rpc('admin_donor_reporting_set_defaults', { p_settings: settings, p_reason: reason })
}

/** Same checks as admin_donor_reporting_set_defaults. Returns '' when fine. */
export function validateDonorReportingDefaults(values = {}) {
  for (const f of DONOR_REPORTING_DEFAULT_FIELDS) {
    const raw = String(values[f.key] ?? '').trim()
    const n = Number(raw)
    const whole = f.step === 1
    if (raw === '' || !Number.isFinite(n) || (whole && !Number.isInteger(n)) || n < f.min || n > f.max) {
      return `${f.label} must be ${whole ? 'a whole number' : 'a number'} between ${f.min} and ${f.max}.`
    }
  }
  return ''
}
