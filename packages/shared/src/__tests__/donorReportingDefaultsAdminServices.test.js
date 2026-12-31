/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { DONOR_REPORTING_DEFAULT_FIELDS, validateDonorReportingDefaults } from '../donorReportingDefaultsAdminServices.js'

const GOOD = { reminder_days_before: 14, variance_threshold_pct: 10, due_days_after_period: 30 }

describe('validateDonorReportingDefaults', () => {
  it('accepts the system defaults and a decimal threshold', () => {
    expect(validateDonorReportingDefaults(GOOD)).toBe('')
    expect(validateDonorReportingDefaults({ ...GOOD, variance_threshold_pct: '12.5' })).toBe('')
  })
  it('refuses blanks and values out of range for every field', () => {
    for (const f of DONOR_REPORTING_DEFAULT_FIELDS) {
      expect(validateDonorReportingDefaults({ ...GOOD, [f.key]: '' })).toContain(f.label)
      expect(validateDonorReportingDefaults({ ...GOOD, [f.key]: f.max + 1 })).toMatch(/between/)
      expect(validateDonorReportingDefaults({ ...GOOD, [f.key]: f.min - 1 })).toMatch(/between/)
    }
  })
  it('keeps day counts whole', () => {
    expect(validateDonorReportingDefaults({ ...GOOD, reminder_days_before: 3.5 })).toMatch(/whole number/)
    expect(validateDonorReportingDefaults({ ...GOOD, due_days_after_period: 'abc' })).toMatch(/whole number/)
  })
})

describe('default nav', () => {
  it('lists Donor Reporting Defaults under System', async () => {
    const { DEFAULT_NAV_SECTIONS } = await import('../defaultAdminNav.js')
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/donor-reporting-defaults')
  })
})
