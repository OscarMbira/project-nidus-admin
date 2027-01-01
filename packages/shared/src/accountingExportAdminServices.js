/**
 * v292 (monorepo v1374) — Admin › System › Accounting Export. The system defaults (public.accounting_settings,
 * account_id NULL: payment read hours, spend read hour, tries before a record fails) and a health list per organisation
 * (connections by ledger and status, failed / waiting counts, last reads — never tokens, clients or amounts).
 * All through the SECURITY DEFINER RPCs in SQL/v292 (system.accounting_export.view / .edit), reason required, audited.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

/** Whole-number fields, labels and the same ranges as admin_accounting_set_defaults. */
export const ACCOUNTING_DEFAULT_FIELDS = [
  { key: 'payment_read_hours', label: 'Read payments every (hours)', min: 1, max: 24 },
  { key: 'spend_read_hour', label: 'Read spend daily at (hour)', min: 0, max: 23 },
  { key: 'max_retries', label: 'Tries before a record fails', min: 1, max: 10 },
]

/** Same checks as admin_accounting_set_defaults. Returns '' when fine. */
export function validateAccountingDefaults(values = {}) {
  for (const f of ACCOUNTING_DEFAULT_FIELDS) {
    const raw = String(values[f.key] ?? '').trim()
    const n = Number(raw)
    if (raw === '' || !Number.isInteger(n) || n < f.min || n > f.max) return `${f.label} must be a whole number between ${f.min} and ${f.max}.`
  }
  return ''
}

/** The health row's short state: what needs attention first. */
export function accountingHealthState(row = {}) {
  if (Number(row.needs_reconnect) > 0) return { variant: 'failed', label: 'Needs reconnecting' }
  if (Number(row.failed) > 0) return { variant: 'pending', label: 'Failed records' }
  if (Number(row.not_signed_in) > 0) return { variant: 'pending', label: 'Not signed in' }
  return { variant: 'active', label: 'Healthy' }
}

export const fetchAccountingDefaults = () => rpc('admin_accounting_defaults')

export const setAccountingDefaults = (values, reason) => {
  const settings = Object.fromEntries(ACCOUNTING_DEFAULT_FIELDS.map((f) => [f.key, Number(values[f.key])]))
  return rpc('admin_accounting_set_defaults', { p_settings: settings, p_reason: reason })
}

export const fetchAccountingHealth = () => rpc('admin_accounting_health')
