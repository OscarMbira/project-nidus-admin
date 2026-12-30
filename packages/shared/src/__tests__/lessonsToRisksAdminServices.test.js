/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { validateLessonsToRisksDefaults } from '../lessonsToRisksAdminServices.js'

const ok = { max_suggestions: '10', min_score: '0.35', promote_threshold: '3' }

describe('validateLessonsToRisksDefaults', () => {
  it('accepts the shipped defaults', () => {
    expect(validateLessonsToRisksDefaults(ok)).toBe('')
  })
  it('requires every value', () => {
    expect(validateLessonsToRisksDefaults({ ...ok, min_score: ' ' })).toMatch(/every value/)
  })
  it('checks the number of suggestions', () => {
    expect(validateLessonsToRisksDefaults({ ...ok, max_suggestions: '0' })).toMatch(/1 and 50/)
    expect(validateLessonsToRisksDefaults({ ...ok, max_suggestions: '51' })).toMatch(/1 and 50/)
    expect(validateLessonsToRisksDefaults({ ...ok, max_suggestions: '2.5' })).toMatch(/whole number/)
  })
  it('checks the minimum match', () => {
    expect(validateLessonsToRisksDefaults({ ...ok, min_score: '1.2' })).toMatch(/0 and 1/)
    expect(validateLessonsToRisksDefaults({ ...ok, min_score: '0' })).toBe('')
  })
  it('checks the promotion threshold', () => {
    expect(validateLessonsToRisksDefaults({ ...ok, promote_threshold: '101' })).toMatch(/1 and 100/)
  })
})

describe('default nav', () => {
  it('lists Lessons to Risks Defaults under System', async () => {
    const { DEFAULT_NAV_SECTIONS } = await import('../defaultAdminNav.js')
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/lessons-to-risks')
  })
})
