/** @vitest-environment jsdom */
import { describe, expect, it } from 'vitest'
import { validateMessagingProvider, validateReminderDays, validateTopUp } from '../mobileApprovalsAdminServices.js'

const HX = 'HX0123456789abcdef0123456789abcdef'

describe('validateReminderDays', () => {
  it('accepts 1 to 20 whole working days', () => {
    expect(validateReminderDays('2')).toBe('')
    expect(validateReminderDays(20)).toBe('')
  })
  it('refuses blanks, fractions and out-of-range values', () => {
    expect(validateReminderDays('')).toMatch(/1 and 20/)
    expect(validateReminderDays('0')).toMatch(/1 and 20/)
    expect(validateReminderDays('21')).toMatch(/1 and 20/)
    expect(validateReminderDays('2.5')).toMatch(/whole number/)
  })
})

describe('validateMessagingProvider', () => {
  it('accepts test mode with nothing set', () => {
    expect(validateMessagingProvider({ test_mode: true })).toBe('')
  })
  it('accepts well-formed senders, templates and callback', () => {
    expect(validateMessagingProvider({
      test_mode: false, whatsapp_from: '+442079460100', sms_from: 'ExampleCo',
      template_waiting: HX, template_reminder: HX, template_code: HX,
      status_callback_url: 'https://example.supabase.co/functions/v1/messaging-status',
    })).toBe('')
  })
  it('refuses badly formed values', () => {
    expect(validateMessagingProvider({ test_mode: true, whatsapp_from: '07946 0100' })).toMatch(/WhatsApp sender/)
    expect(validateMessagingProvider({ test_mode: true, sms_from: 'A sender name that is too long' })).toMatch(/SMS sender/)
    expect(validateMessagingProvider({ test_mode: true, template_waiting: 'HX123' })).toMatch(/waiting template/)
    expect(validateMessagingProvider({ test_mode: true, status_callback_url: 'http://example.com' })).toMatch(/https/)
  })
  it('needs a sender before test mode is switched off', () => {
    expect(validateMessagingProvider({ test_mode: false })).toMatch(/sender before/)
  })
})

describe('validateTopUp', () => {
  it('needs an organisation and 1 to 100000 messages', () => {
    expect(validateTopUp('', '10')).toMatch(/organisation/)
    expect(validateTopUp('a1', '0')).toMatch(/1 and 100000/)
    expect(validateTopUp('a1', '100001')).toMatch(/1 and 100000/)
    expect(validateTopUp('a1', '200')).toBe('')
  })
})

describe('default nav', () => {
  it('lists Messaging & Approvals under System', async () => {
    const { DEFAULT_NAV_SECTIONS } = await import('../defaultAdminNav.js')
    expect(JSON.stringify(DEFAULT_NAV_SECTIONS)).toContain('/system/messaging-approvals')
  })
})
