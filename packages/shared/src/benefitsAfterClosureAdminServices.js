/**
 * v285 (monorepo v1368) — Admin › System › Benefits After Closure Defaults. Reads and changes the system
 * defaults for tracking benefits after a project closes (review period, reminder lead time, PMO escalation),
 * through the SECURITY DEFINER RPCs in SQL/v285 (permissions system.benefits_after_closure.view / .edit,
 * reason required, audited). Organisations can set their own values on the Benefits After Closure page in
 * Platform. The acting admin comes from the session.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

export const fetchBenefitsAfterClosureDefaults = () => rpc('admin_benefits_after_closure_defaults')

export const setBenefitsAfterClosureDefaults = (values, reason) =>
  rpc('admin_benefits_after_closure_set_defaults', {
    p_review_by_months: Number(values.review_by_months),
    p_lead_days: Number(values.lead_days),
    p_escalation_days: Number(values.escalation_days),
    p_reason: reason,
  })

/** Same checks as admin_benefits_after_closure_set_defaults. Returns '' when fine. Pure; exported for tests. */
export function validateBenefitsAfterClosureDefaults({ review_by_months, lead_days, escalation_days }) {
  const blank = (v) => v === null || v === undefined || String(v).trim() === ''
  if (blank(review_by_months) || blank(lead_days) || blank(escalation_days)) return 'Fill in every value.'
  const months = Number(review_by_months)
  const lead = Number(lead_days)
  const esc = Number(escalation_days)
  if (!Number.isInteger(months) || months < 1 || months > 120) return 'Review tracking after must be a whole number between 1 and 120 months.'
  if (!Number.isInteger(lead) || lead < 0 || lead > 60) return 'Remind owners before must be a whole number between 0 and 60 days.'
  if (!Number.isInteger(esc) || esc < 1 || esc > 120) return 'Tell the PMO after must be a whole number between 1 and 120 days.'
  return ''
}
