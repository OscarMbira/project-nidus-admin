/**
 * v287 (monorepo v1369) — Admin › System › Field Capture Defaults. Reads and changes the system defaults for
 * offline site and field capture (projects per device, how long closed records stay offline, storage, photo
 * limits and size, when unused devices are cleared), through the SECURITY DEFINER RPCs in SQL/v287
 * (permissions system.field_capture.view / .edit, reason required, audited). Organisations can set their own
 * values on PMO › Field capture in Platform. The acting admin comes from the session.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

/** The settings, their labels and allowed ranges — same as the table's CHECK constraints (monorepo SQL v1712). */
export const FIELD_CAPTURE_SETTING_FIELDS = [
  { key: 'max_offline_projects', label: 'Projects per device', min: 1, max: 20 },
  { key: 'pack_window_days', label: 'Closed records kept for (days)', min: 7, max: 365 },
  { key: 'storage_cap_mb', label: 'Storage per device (MB)', min: 50, max: 4000 },
  { key: 'photos_per_field', label: 'Photos per field', min: 1, max: 50 },
  { key: 'photos_per_record', label: 'Photos per record', min: 1, max: 100 },
  { key: 'photo_long_side_px', label: 'Photo long side (pixels)', min: 800, max: 3000 },
  { key: 'clear_after_days', label: 'Clear unused devices after (days)', min: 1, max: 365 },
]

export const fetchFieldCaptureDefaults = () => rpc('admin_field_capture_defaults')

export const setFieldCaptureDefaults = (values, reason) => {
  const settings = {}
  FIELD_CAPTURE_SETTING_FIELDS.forEach((f) => { settings[f.key] = Number(values[f.key]) })
  return rpc('admin_field_capture_set_defaults', { p_settings: settings, p_reason: reason })
}

/** Same checks as admin_field_capture_set_defaults. Returns '' when fine. Pure; exported for tests. */
export function validateFieldCaptureDefaults(values = {}) {
  const blank = (v) => v === null || v === undefined || String(v).trim() === ''
  if (FIELD_CAPTURE_SETTING_FIELDS.some((f) => blank(values[f.key]))) return 'Fill in every value.'
  for (const f of FIELD_CAPTURE_SETTING_FIELDS) {
    const n = Number(values[f.key])
    if (!Number.isInteger(n) || n < f.min || n > f.max) return `${f.label} must be a whole number between ${f.min} and ${f.max}.`
  }
  if (Number(values.photos_per_field) > Number(values.photos_per_record)) return 'Photos per field cannot be more than photos per record.'
  return ''
}
