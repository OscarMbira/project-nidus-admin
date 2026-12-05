/**
 * loadAdminFieldHelp — no request before sign-in (v1360 gate: the sign-in page's help requests failed with 401).
 */
import { describe, it, expect, vi, beforeEach } from 'vitest'

vi.mock('@nidus-admin/shared', () => ({ getAdminDb: () => ({}) }))

import { loadAdminFieldHelp, resetAdminFieldHelpCacheForTests } from '../fieldHelp/adminFieldHelp.js'

function makeDb(session) {
  const rows = [{ help_key: 'admin.admin_sign_in.email', form_key: '', title: 'Email', purpose: 'Your Admin email.' }]
  const builder = {
    select: vi.fn(() => builder), order: vi.fn(() => builder), in: vi.fn(() => builder), eq: vi.fn(() => builder),
    limit: vi.fn(() => Promise.resolve({ data: [{ updated_at: '2026-12-05' }], error: null })),
    then: (resolve) => resolve({ data: rows, error: null }),
  }
  return {
    auth: { getSession: vi.fn(() => Promise.resolve({ data: { session } })) },
    from: vi.fn(() => builder),
  }
}

describe('loadAdminFieldHelp before and after sign-in', () => {
  beforeEach(() => resetAdminFieldHelpCacheForTests())

  it('asks nothing and returns no help when nobody is signed in', async () => {
    const db = makeDb(null)
    expect(await loadAdminFieldHelp(['admin.admin_sign_in.email'], { db })).toEqual({})
    expect(db.from).not.toHaveBeenCalled()
  })

  it('loads help when signed in', async () => {
    const db = makeDb({ access_token: 't' })
    const help = await loadAdminFieldHelp(['admin.admin_sign_in.email'], { db })
    expect(help['admin.admin_sign_in.email']?.purpose).toBe('Your Admin email.')
    expect(db.from).toHaveBeenCalledWith('field_help')
  })
})
