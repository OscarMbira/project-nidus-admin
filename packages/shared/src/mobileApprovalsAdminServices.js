/**
 * v288 (monorepo v1370) — Admin › System › Messaging & Approvals. Reads and changes the system reminder default,
 * the message provider settings (sender ids, WhatsApp template ids, test mode — never secrets), shows WhatsApp / SMS
 * counts per organisation (no numbers, no message text) and tops up an organisation's month, through the SECURITY
 * DEFINER RPCs in SQL/v288 (permissions system.mobile_approvals.view / .edit, reason required, audited).
 * The acting admin comes from the session.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

/** Provider fields, labels and the same format checks as admin_mobile_approvals_set_provider. */
export const MESSAGING_PROVIDER_FIELDS = [
  { key: 'whatsapp_from', label: 'WhatsApp sender', pattern: /^\+[1-9][0-9]{6,14}$/, hint: 'a number with its country code, for example +442079460100' },
  { key: 'sms_from', label: 'SMS sender', pattern: /^(\+[1-9][0-9]{6,14}|[A-Za-z0-9]{1,11}|MG[0-9a-fA-F]{32})$/, hint: 'a number with its country code, a sender name of up to 11 letters or digits, or an id starting MG' },
  { key: 'template_waiting', label: 'Approval waiting template', pattern: /^HX[0-9a-fA-F]{32}$/, hint: 'HX followed by 32 letters or digits' },
  { key: 'template_reminder', label: 'Reminder template', pattern: /^HX[0-9a-fA-F]{32}$/, hint: 'HX followed by 32 letters or digits' },
  { key: 'template_code', label: 'Number code template', pattern: /^HX[0-9a-fA-F]{32}$/, hint: 'HX followed by 32 letters or digits' },
  { key: 'status_callback_url', label: 'Delivery status address', pattern: /^https:\/\//, hint: 'an address starting with https://' },
]

export const fetchMessagingOverview = () => rpc('admin_mobile_approvals_overview')

export const setMessagingDefaults = (reminderDays, reason) =>
  rpc('admin_mobile_approvals_set_defaults', { p_settings: { reminder_working_days: Number(reminderDays) }, p_reason: reason })

export const setMessagingProvider = (values, reason) => {
  const settings = { test_mode: !!values.test_mode }
  MESSAGING_PROVIDER_FIELDS.forEach((f) => { settings[f.key] = String(values[f.key] ?? '').trim() })
  return rpc('admin_mobile_approvals_set_provider', { p_settings: settings, p_reason: reason })
}

export async function fetchMessagingUsage(month) {
  const { data, error } = await rpc('admin_mobile_approvals_usage', month ? { p_month: month } : {})
  return { data: data ? { month: data.month, organisations: Array.isArray(data.organisations) ? data.organisations : [] } : null, error }
}

export const topUpMessaging = (accountId, amount, reason) =>
  rpc('admin_mobile_approvals_topup', { p_account_id: accountId, p_amount: Number(amount), p_reason: reason })

/** Same check as admin_mobile_approvals_set_defaults. Returns '' when fine. */
export function validateReminderDays(value) {
  const n = Number(value)
  if (String(value ?? '').trim() === '' || !Number.isInteger(n) || n < 1 || n > 20) return 'Remind after must be a whole number between 1 and 20 working days.'
  return ''
}

/** Same checks as admin_mobile_approvals_set_provider. Returns '' when fine. */
export function validateMessagingProvider(values = {}) {
  for (const f of MESSAGING_PROVIDER_FIELDS) {
    const v = String(values[f.key] ?? '').trim()
    if (v && !f.pattern.test(v)) return `${f.label} must be ${f.hint}.`
  }
  if (!values.test_mode && !String(values.whatsapp_from ?? '').trim() && !String(values.sms_from ?? '').trim()) {
    return 'Set a WhatsApp or SMS sender before switching test mode off.'
  }
  return ''
}

/** Same check as admin_mobile_approvals_topup. Returns '' when fine. */
export function validateTopUp(accountId, amount) {
  if (!accountId) return 'Choose an organisation.'
  const n = Number(amount)
  if (String(amount ?? '').trim() === '' || !Number.isInteger(n) || n < 1 || n > 100000) return 'Messages to add must be a whole number between 1 and 100000.'
  return ''
}
