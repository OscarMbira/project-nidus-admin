/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { parseReminderDays, trackerHealthState, validateTrackerDefaults } from '../trackerSyncAdminServices.js'

const GOOD = { check_minutes: 15, pat_reminder_days: '14, 3', max_tries: 5, items_per_check: 500 }

describe('parseReminderDays', () => {
  it('reads one to three whole days, largest first, without repeats', () => {
    expect(parseReminderDays('3, 14')).toEqual([14, 3])
    expect(parseReminderDays('7')).toEqual([7])
    expect(parseReminderDays('7, 7, 1')).toEqual([7, 1])
  })
  it('refuses blanks, too many, decimals and out-of-range days', () => {
    expect(parseReminderDays('')).toBeNull()
    expect(parseReminderDays('30, 14, 7, 1')).toBeNull()
    expect(parseReminderDays('2.5')).toBeNull()
    expect(parseReminderDays('0')).toBeNull()
    expect(parseReminderDays('61')).toBeNull()
  })
})

describe('validateTrackerDefaults', () => {
  it('accepts the system defaults and the range ends', () => {
    expect(validateTrackerDefaults(GOOD)).toBe('')
    expect(validateTrackerDefaults({ check_minutes: 60, pat_reminder_days: '60', max_tries: 10, items_per_check: 2000 })).toBe('')
  })
  it('refuses a check time that is not 15, 30 or 60', () => {
    expect(validateTrackerDefaults({ ...GOOD, check_minutes: 20 })).toMatch('15, 30 or 60')
  })
  it('refuses bad reminder days and numbers out of range', () => {
    expect(validateTrackerDefaults({ ...GOOD, pat_reminder_days: 'soon' })).toMatch('reminder days')
    expect(validateTrackerDefaults({ ...GOOD, max_tries: 0 })).toMatch('Tries')
    expect(validateTrackerDefaults({ ...GOOD, items_per_check: 49 })).toMatch('Items')
    expect(validateTrackerDefaults({ ...GOOD, items_per_check: '' })).toMatch('Items')
  })
})

describe('trackerHealthState', () => {
  it('puts problems first, then failed sends, then not connected, then paused', () => {
    expect(trackerHealthState({ needs_attention: 1, failed: 3 }).label).toBe('Needs attention')
    expect(trackerHealthState({ failed: 2, not_connected: 1 }).label).toBe('Failed sends')
    expect(trackerHealthState({ not_connected: 1 }).label).toBe('Not connected')
    expect(trackerHealthState({ paused: 1, connected: 0 }).label).toBe('Paused')
    expect(trackerHealthState({ connected: 2 }).label).toBe('Healthy')
  })
})
