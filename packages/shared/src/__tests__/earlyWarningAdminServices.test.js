/** @vitest-environment jsdom */
import { describe, it, expect } from 'vitest'
import {
  parseThresholdValue,
  validateEarlyWarningDefaults,
  earlyWarningDirectionLabel,
  earlyWarningAppsLabel,
} from '../earlyWarningAdminServices.js'
import { DEFAULT_NAV_SECTIONS } from '../defaultAdminNav.js'

const FLOAT = { unit: 'days', comparison: 'lte' }
const SLIP = { unit: 'percent', comparison: 'gte' }

describe('parseThresholdValue', () => {
  it('treats blank as no value and ignores commas', () => {
    expect(parseThresholdValue('')).toBe(null)
    expect(parseThresholdValue(null)).toBe(null)
    expect(parseThresholdValue('1,500')).toBe(1500)
    expect(Number.isNaN(parseThresholdValue('abc'))).toBe(true)
  })
})

describe('validateEarlyWarningDefaults', () => {
  it('needs a Watch value', () => {
    expect(validateEarlyWarningDefaults(FLOAT, '', 3)).toMatch(/Watch value is required/)
  })
  it('accepts a blank At risk (Watch-only signal)', () => {
    expect(validateEarlyWarningDefaults(SLIP, 10, '')).toBe('')
  })
  it('keeps At risk on the worse side of Watch', () => {
    expect(validateEarlyWarningDefaults(FLOAT, 10, 3)).toBe('')
    expect(validateEarlyWarningDefaults(FLOAT, 3, 10)).toMatch(/lower than Watch/)
    expect(validateEarlyWarningDefaults(SLIP, 10, 25)).toBe('')
    expect(validateEarlyWarningDefaults(SLIP, 25, 10)).toMatch(/higher than Watch/)
  })
  it('refuses negative counts and percentages, and text', () => {
    expect(validateEarlyWarningDefaults(SLIP, -1, 5)).toMatch(/negative/)
    expect(validateEarlyWarningDefaults(SLIP, 'x', 5)).toMatch(/number/)
  })
})

describe('labels', () => {
  it('describes direction and apps', () => {
    expect(earlyWarningDirectionLabel('lte')).toBe('Lower is worse')
    expect(earlyWarningDirectionLabel('gte')).toBe('Higher is worse')
    expect(earlyWarningAppsLabel(['platform', 'planner'])).toBe('Platform, Project Planner')
  })
  it('has the Early Warning Defaults menu', () => {
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/early-warning')
  })
})
