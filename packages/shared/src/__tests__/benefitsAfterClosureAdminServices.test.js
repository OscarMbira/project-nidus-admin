/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { validateBenefitsAfterClosureDefaults } from '../benefitsAfterClosureAdminServices.js'

const ok = { review_by_months: '12', lead_days: '7', escalation_days: '14' }

describe('validateBenefitsAfterClosureDefaults', () => {
  it('accepts the shipped defaults', () => {
    expect(validateBenefitsAfterClosureDefaults(ok)).toBe('')
  })
  it('requires every value', () => {
    expect(validateBenefitsAfterClosureDefaults({ ...ok, lead_days: ' ' })).toMatch(/every value/)
  })
  it('checks the review period', () => {
    expect(validateBenefitsAfterClosureDefaults({ ...ok, review_by_months: '0' })).toMatch(/1 and 120/)
    expect(validateBenefitsAfterClosureDefaults({ ...ok, review_by_months: '121' })).toMatch(/1 and 120/)
    expect(validateBenefitsAfterClosureDefaults({ ...ok, review_by_months: '1.5' })).toMatch(/whole number/)
  })
  it('allows a zero lead time but not more than 60 days', () => {
    expect(validateBenefitsAfterClosureDefaults({ ...ok, lead_days: '0' })).toBe('')
    expect(validateBenefitsAfterClosureDefaults({ ...ok, lead_days: '61' })).toMatch(/0 and 60/)
  })
  it('checks the escalation days', () => {
    expect(validateBenefitsAfterClosureDefaults({ ...ok, escalation_days: '0' })).toMatch(/1 and 120/)
  })
})

describe('default nav', () => {
  it('lists Benefits After Closure Defaults under System', async () => {
    const { DEFAULT_NAV_SECTIONS } = await import('../defaultAdminNav.js')
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/benefits-after-closure')
  })
})
