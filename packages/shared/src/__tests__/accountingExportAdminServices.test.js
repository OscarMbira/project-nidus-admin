/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { ACCOUNTING_DEFAULT_FIELDS, accountingHealthState, validateAccountingDefaults } from '../accountingExportAdminServices.js'

const GOOD = { payment_read_hours: 4, spend_read_hour: 2, max_retries: 5 }

describe('validateAccountingDefaults', () => {
  it('accepts the system defaults and the range ends', () => {
    expect(validateAccountingDefaults(GOOD)).toBe('')
    expect(validateAccountingDefaults({ payment_read_hours: 24, spend_read_hour: 0, max_retries: 10 })).toBe('')
  })
  it('refuses blanks, decimals and values out of range for every field', () => {
    for (const f of ACCOUNTING_DEFAULT_FIELDS) {
      expect(validateAccountingDefaults({ ...GOOD, [f.key]: '' })).toMatch(f.label)
      expect(validateAccountingDefaults({ ...GOOD, [f.key]: f.min - 1 })).toMatch(f.label)
      expect(validateAccountingDefaults({ ...GOOD, [f.key]: f.max + 1 })).toMatch(f.label)
      expect(validateAccountingDefaults({ ...GOOD, [f.key]: f.min + 0.5 })).toMatch(f.label)
    }
  })
})

describe('accountingHealthState', () => {
  it('puts reconnecting first, then failed records, then not signed in', () => {
    expect(accountingHealthState({ needs_reconnect: 1, failed: 3 }).label).toBe('Needs reconnecting')
    expect(accountingHealthState({ failed: 2, not_signed_in: 1 }).label).toBe('Failed records')
    expect(accountingHealthState({ not_signed_in: 1 }).label).toBe('Not signed in')
    expect(accountingHealthState({}).label).toBe('Healthy')
  })
})
