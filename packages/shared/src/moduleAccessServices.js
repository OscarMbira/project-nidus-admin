/**
 * v280 (monorepo v1363 Step 0) — Admin controls for add-on modules: the module's feature flag,
 * which plans include it (with a monthly allowance), and per-organisation early access.
 * Reads/writes go through the SECURITY DEFINER RPCs in SQL/v280 (permissions system.modules.view /
 * .edit, reason required, audited). The acting admin comes from the session — no admin id is sent.
 */
import { getPublicDb } from './supabase.js'

async function rpc(fn, params = {}) {
  const db = getPublicDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc(fn, params)
  return { data, error: error?.message || error || null }
}

export const MODULE_ALLOWANCE_MAX = 1000000
export const MODULE_APP_LABELS = { platform: 'Platform', simulator: 'Simulator', planner: 'Project Planner' }

export const fetchModuleAccessOverview = async () => {
  const { data, error } = await rpc('admin_module_access_overview')
  return { data: data || [], error }
}

export const fetchModuleAccessDetail = async (moduleCode) => {
  const { data, error } = await rpc('admin_module_access_detail', { p_module_code: moduleCode })
  return { data: data || null, error }
}

export const searchOrganisationsForModule = async (search) => {
  const { data, error } = await rpc('admin_module_search_accounts', { p_search: search || '' })
  return { data: data || [], error }
}

export const setModuleFlag = (moduleCode, enabled, reason) =>
  rpc('admin_module_set_flag', { p_module_code: moduleCode, p_enabled: !!enabled, p_reason: reason })

export const setModulePlanSetting = (moduleCode, planKey, included, allowance, reason) =>
  rpc('admin_module_set_plan_setting', {
    p_module_code: moduleCode,
    p_plan_key: planKey,
    p_included: !!included,
    p_monthly_allowance: parseModuleAllowance(allowance),
    p_reason: reason,
  })

export const setModuleOverride = (moduleCode, accountId, enabled, reason) =>
  rpc('admin_module_set_override', { p_module_code: moduleCode, p_account_id: accountId, p_enabled: !!enabled, p_reason: reason })

export const removeModuleOverride = (moduleCode, accountId, reason) =>
  rpc('admin_module_remove_override', { p_module_code: moduleCode, p_account_id: accountId, p_reason: reason })

/** Blank = no limit (null); otherwise the whole number. Pure; exported for tests. */
export function parseModuleAllowance(value) {
  if (value === null || value === undefined || String(value).trim() === '') return null
  return Number(String(value).replace(/,/g, '').trim())
}

/** Blank, or a whole number from 0 to MODULE_ALLOWANCE_MAX. Pure; exported for tests. */
export function isValidModuleAllowance(value) {
  const n = parseModuleAllowance(value)
  return n === null || (Number.isInteger(n) && n >= 0 && n <= MODULE_ALLOWANCE_MAX)
}

/** Apps a module is offered in, as readable labels. Pure; exported for tests. */
export function moduleAppsLabel(apps) {
  return (apps || []).map((a) => MODULE_APP_LABELS[a] || a).join(', ')
}
