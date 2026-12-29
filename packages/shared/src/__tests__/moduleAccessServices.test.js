/** @vitest-environment jsdom */
import { describe, it, expect } from 'vitest'
import { parseModuleAllowance, isValidModuleAllowance, moduleAppsLabel } from '../moduleAccessServices.js'
import { DEFAULT_NAV_SECTIONS } from '../defaultAdminNav.js'

describe('module allowance', () => {
  it('treats blank as no limit', () => {
    expect(parseModuleAllowance('')).toBe(null)
    expect(parseModuleAllowance(null)).toBe(null)
    expect(isValidModuleAllowance('  ')).toBe(true)
  })

  it('accepts whole numbers from 0 to 1,000,000, with or without commas', () => {
    expect(parseModuleAllowance('1,500')).toBe(1500)
    expect(isValidModuleAllowance(0)).toBe(true)
    expect(isValidModuleAllowance('1,000,000')).toBe(true)
  })

  it('rejects negative, fractional, too large and non-numeric values', () => {
    expect(isValidModuleAllowance(-1)).toBe(false)
    expect(isValidModuleAllowance(2.5)).toBe(false)
    expect(isValidModuleAllowance(1000001)).toBe(false)
    expect(isValidModuleAllowance('abc')).toBe(false)
  })
})

describe('moduleAppsLabel', () => {
  it('names the apps a module is offered in', () => {
    expect(moduleAppsLabel(['platform', 'simulator', 'planner'])).toBe('Platform, Simulator, Project Planner')
    expect(moduleAppsLabel([])).toBe('')
  })
})

describe('default admin nav', () => {
  it('lists Modules under System', () => {
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/modules')
  })
})
