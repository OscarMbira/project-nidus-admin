/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { PORTAL_DEFAULT_FIELDS, validatePortalDefaults } from '../portalDefaultsAdminServices.js'

const GOOD = { invite_days_default: 90, invite_days_max: 365, code_minutes: 10, code_tries: 5, visit_hours: 8, max_guests: 25, reminder_working_days: 5 }

describe('validatePortalDefaults', () => {
  it('accepts the system defaults', () => {
    expect(validatePortalDefaults(GOOD)).toBe('')
    expect(validatePortalDefaults({ ...GOOD, invite_days_default: '365', invite_days_max: '365' })).toBe('')
  })
  it('refuses blanks, fractions and values out of range for every field', () => {
    for (const f of PORTAL_DEFAULT_FIELDS) {
      expect(validatePortalDefaults({ ...GOOD, [f.key]: '' })).toContain(f.label)
      expect(validatePortalDefaults({ ...GOOD, [f.key]: f.max + 1 })).toMatch(/between/)
      expect(validatePortalDefaults({ ...GOOD, [f.key]: f.min - 1 })).toMatch(/between/)
    }
    expect(validatePortalDefaults({ ...GOOD, code_tries: 4.5 })).toMatch(/whole number/)
  })
  it('keeps the invitation length within the longest invitation', () => {
    expect(validatePortalDefaults({ ...GOOD, invite_days_default: 120, invite_days_max: 90 })).toMatch(/cannot be longer/)
  })
})

describe('default nav', () => {
  it('lists Portal Defaults under System', async () => {
    const { DEFAULT_NAV_SECTIONS } = await import('../defaultAdminNav.js')
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/portal-defaults')
  })
})
