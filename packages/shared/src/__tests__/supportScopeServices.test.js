/**
 * Admin v220 — support scope pack service RPC wiring
 */
import { describe, it, expect, vi, beforeEach } from 'vitest'

const rpc = vi.fn()
vi.mock('../supabase.js', () => ({ getAdminDb: () => ({ rpc }) }))
vi.mock('../adminContext.jsx', () => ({ getCurrentAdminUserId: async () => 'admin-1' }))

import {
  fetchAccountsScoped,
  fetchTicketAssigneesScoped,
  fetchUsersScoped,
  getScopePack,
  listContinentsForScope,
  listPacksForAdminUser,
  listScopePacks,
  saveScopePack,
} from '../supportScopeServices.js'

beforeEach(() => {
  rpc.mockReset()
})

describe('supportScopeServices', () => {
  it('lists packs via admin_list_scope_packs', async () => {
    rpc.mockResolvedValueOnce({ data: [{ id: 'p1', name: 'EMEA' }], error: null })
    const res = await listScopePacks()
    expect(rpc).toHaveBeenCalledWith('admin_list_scope_packs', { p_admin_user_id: 'admin-1' })
    expect(res.data).toEqual([{ id: 'p1', name: 'EMEA' }])
    expect(res.error).toBeNull()
  })

  it('loads a pack by display key', async () => {
    rpc.mockResolvedValueOnce({ data: { id: 'p1', display_id: 'SSP-001' }, error: null })
    const res = await getScopePack('SSP-001')
    expect(rpc).toHaveBeenCalledWith('admin_get_scope_pack_by_key', {
      p_key: 'SSP-001',
      p_admin_user_id: 'admin-1',
    })
    expect(res.data.display_id).toBe('SSP-001')
  })

  it('saves a pack with geography and admin assignments', async () => {
    rpc.mockResolvedValueOnce({ data: { id: 'p1', name: 'EMEA' }, error: null })
    const res = await saveScopePack({
      id: null,
      name: 'EMEA',
      description: 'Europe',
      is_active: true,
      country_codes: ['GB'],
      continents: ['Europe'],
      admin_user_ids: ['u1'],
    })
    expect(rpc).toHaveBeenCalledWith('admin_save_scope_pack', {
      p_pack_id: null,
      p_name: 'EMEA',
      p_description: 'Europe',
      p_is_active: true,
      p_country_codes: ['GB'],
      p_continents: ['Europe'],
      p_admin_user_ids: ['u1'],
      p_admin_user_id: 'admin-1',
    })
    expect(res.error).toBeNull()
  })

  it('lists continents and packs for an admin user', async () => {
    rpc
      .mockResolvedValueOnce({ data: ['Europe', 'Africa'], error: null })
      .mockResolvedValueOnce({ data: [{ id: 'p1', name: 'EMEA' }], error: null })
    await listContinentsForScope()
    await listPacksForAdminUser('target-1')
    expect(rpc).toHaveBeenNthCalledWith(1, 'admin_list_continents', { p_admin_user_id: 'admin-1' })
    expect(rpc).toHaveBeenNthCalledWith(2, 'admin_packs_for_admin_user', {
      p_target_admin_id: 'target-1',
      p_admin_user_id: 'admin-1',
    })
  })

  it('uses scoped RPCs for accounts, users and ticket assignees', async () => {
    rpc.mockResolvedValue({ data: [], error: null })
    await fetchAccountsScoped()
    await fetchUsersScoped()
    await fetchTicketAssigneesScoped('ticket-1')
    expect(rpc).toHaveBeenCalledWith('admin_list_accounts_scoped', { p_admin_user_id: 'admin-1' })
    expect(rpc).toHaveBeenCalledWith('admin_list_users_scoped', { p_admin_user_id: 'admin-1' })
    expect(rpc).toHaveBeenCalledWith('admin_list_ticket_assignees_scoped', {
      p_ticket_id: 'ticket-1',
      p_admin_user_id: 'admin-1',
    })
  })

  it('surfaces RPC errors as text', async () => {
    rpc.mockResolvedValueOnce({ data: null, error: { message: 'Permission denied' } })
    const res = await listScopePacks()
    expect(res.error).toBe('Permission denied')
    expect(res.data).toEqual([])
  })
})
