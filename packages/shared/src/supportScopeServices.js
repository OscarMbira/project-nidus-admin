/**
 * Admin v220 — Support scope packs + scoped list helpers.
 */
import { getAdminDb } from './supabase.js'
import { getCurrentAdminUserId } from './adminContext.jsx'

async function adminId() {
  return getCurrentAdminUserId()
}

function asRows(data) {
  if (Array.isArray(data)) return data
  if (data == null) return []
  return data
}

export async function listScopePacks() {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_list_scope_packs', { p_admin_user_id: await adminId() })
  return { data: asRows(data), error: error?.message || null }
}

export async function getScopePack(key) {
  const db = getAdminDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_get_scope_pack_by_key', {
    p_key: String(key),
    p_admin_user_id: await adminId(),
  })
  return { data: data || null, error: error?.message || null }
}

export async function saveScopePack(payload) {
  const db = getAdminDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_save_scope_pack', {
    p_pack_id: payload.id || null,
    p_name: payload.name,
    p_description: payload.description || null,
    p_is_active: payload.is_active !== false,
    p_country_codes: payload.country_codes || [],
    p_continents: payload.continents || [],
    p_admin_user_ids: payload.admin_user_ids || [],
    p_admin_user_id: await adminId(),
  })
  return { data: data || null, error: error?.message || null }
}

export async function listContinentsForScope() {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_list_continents', { p_admin_user_id: await adminId() })
  return { data: asRows(data), error: error?.message || null }
}

export async function listCountriesForScope() {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_list_active_countries', { p_admin_user_id: await adminId() })
  return { data: asRows(data), error: error?.message || null }
}

export async function listPacksForAdminUser(adminUserId) {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_packs_for_admin_user', {
    p_target_admin_id: adminUserId,
    p_admin_user_id: await adminId(),
  })
  return { data: asRows(data), error: error?.message || null }
}

export async function fetchAccountsScoped() {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_list_accounts_scoped', { p_admin_user_id: await adminId() })
  return { data: asRows(data), error: error?.message || null }
}

export async function fetchAccountScoped(accountId) {
  const db = getAdminDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_get_account_scoped', {
    p_account_id: accountId,
    p_admin_user_id: await adminId(),
  })
  return { data: data || null, error: error?.message || null }
}

export async function fetchUsersScoped() {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_list_users_scoped', { p_admin_user_id: await adminId() })
  return { data: asRows(data), error: error?.message || null }
}

export async function fetchUserScoped(userId) {
  const db = getAdminDb()
  if (!db) return { data: null, error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_get_user_scoped', {
    p_user_id: userId,
    p_admin_user_id: await adminId(),
  })
  return { data: data || null, error: error?.message || null }
}

export async function fetchSupportTicketsScoped() {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_list_support_tickets_scoped', { p_admin_user_id: await adminId() })
  return { data: asRows(data), error: error?.message || null }
}

export async function fetchTicketAssigneesScoped(ticketId) {
  const db = getAdminDb()
  if (!db) return { data: [], error: 'Database not configured' }
  const { data, error } = await db.rpc('admin_list_ticket_assignees_scoped', {
    p_ticket_id: ticketId,
    p_admin_user_id: await adminId(),
  })
  return { data: asRows(data), error: error?.message || null }
}
