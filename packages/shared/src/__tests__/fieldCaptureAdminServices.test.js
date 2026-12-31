/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { validateFieldCaptureDefaults } from '../fieldCaptureAdminServices.js'

const ok = {
  max_offline_projects: '5', pack_window_days: '90', storage_cap_mb: '500', photos_per_field: '10',
  photos_per_record: '20', photo_long_side_px: '1600', clear_after_days: '30',
}

describe('validateFieldCaptureDefaults', () => {
  it('accepts the shipped defaults', () => {
    expect(validateFieldCaptureDefaults(ok)).toBe('')
  })
  it('requires every value', () => {
    expect(validateFieldCaptureDefaults({ ...ok, storage_cap_mb: ' ' })).toMatch(/every value/)
  })
  it('checks each range and whole numbers', () => {
    expect(validateFieldCaptureDefaults({ ...ok, max_offline_projects: '0' })).toMatch(/1 and 20/)
    expect(validateFieldCaptureDefaults({ ...ok, max_offline_projects: '21' })).toMatch(/1 and 20/)
    expect(validateFieldCaptureDefaults({ ...ok, pack_window_days: '6' })).toMatch(/7 and 365/)
    expect(validateFieldCaptureDefaults({ ...ok, photo_long_side_px: '799' })).toMatch(/800 and 3000/)
    expect(validateFieldCaptureDefaults({ ...ok, storage_cap_mb: '500.5' })).toMatch(/whole number/)
  })
  it('keeps photos per field within photos per record', () => {
    expect(validateFieldCaptureDefaults({ ...ok, photos_per_field: '30', photos_per_record: '20' })).toMatch(/cannot be more/)
  })
})

describe('default nav', () => {
  it('lists Field Capture Defaults under System', async () => {
    const { DEFAULT_NAV_SECTIONS } = await import('../defaultAdminNav.js')
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/field-capture')
  })
})
