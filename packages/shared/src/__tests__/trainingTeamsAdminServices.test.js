/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import {
  TRAINING_DEFAULT_FIELDS,
  parseRenewalDays,
  validateTeamAdjust,
  validateTrainingDefaults,
} from '../trainingTeamsAdminServices.js'

const GOOD = {
  min_seats: 5, remind_days_before: 3, grace_days: 14, history_months: 12,
  level_developing: 2, level_competent: 3, level_advanced: 4, score_fallback_pct: 70, renewal_remind_days: '14, 3',
}

describe('validateTrainingDefaults', () => {
  it('accepts the system defaults and decimal levels', () => {
    expect(validateTrainingDefaults(GOOD)).toBe('')
    expect(validateTrainingDefaults({ ...GOOD, level_advanced: '3.6' })).toBe('')
  })
  it('refuses blanks and values out of range for every number field', () => {
    for (const f of TRAINING_DEFAULT_FIELDS) {
      expect(validateTrainingDefaults({ ...GOOD, [f.key]: '' })).toContain(f.label)
      expect(validateTrainingDefaults({ ...GOOD, [f.key]: f.max + 1 })).toMatch(/between/)
    }
  })
  it('keeps levels in order and renewal days valid', () => {
    expect(validateTrainingDefaults({ ...GOOD, level_developing: 3.5 })).toMatch(/go up/)
    expect(validateTrainingDefaults({ ...GOOD, renewal_remind_days: '' })).toMatch(/Renewal/)
    expect(validateTrainingDefaults({ ...GOOD, renewal_remind_days: '90' })).toMatch(/Renewal/)
    expect(validateTrainingDefaults({ ...GOOD, renewal_remind_days: '1,2,3,4,5,6' })).toMatch(/Renewal/)
  })
})

describe('parseRenewalDays', () => {
  it('reads commas or spaces, drops repeats, largest first', () => {
    expect(parseRenewalDays('3, 14 14')).toEqual([14, 3])
    expect(parseRenewalDays('3.5')).toBeNull()
  })
})

describe('validateTeamAdjust', () => {
  const team = { expires_at: '2027-02-01T10:00:00Z' }
  it('needs a later date or seats', () => {
    expect(validateTeamAdjust({}, team, '2027-01-01')).toMatch(/Choose/)
    expect(validateTeamAdjust({ addSeats: '2' }, team, '2027-01-01')).toBe('')
    expect(validateTeamAdjust({ extendTo: '2027-01-15' }, team, '2027-01-01')).toMatch(/after the current/)
    expect(validateTeamAdjust({ extendTo: '2026-12-01' }, {}, '2027-01-01')).toMatch(/future/)
    expect(validateTeamAdjust({ extendTo: '2027-03-01' }, team, '2027-01-01')).toBe('')
    expect(validateTeamAdjust({ addSeats: '-1' }, team, '2027-01-01')).toMatch(/whole number/)
  })
})

describe('default nav', () => {
  it('lists Training Teams under System', async () => {
    const { DEFAULT_NAV_SECTIONS } = await import('../defaultAdminNav.js')
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/training-teams')
  })
})
