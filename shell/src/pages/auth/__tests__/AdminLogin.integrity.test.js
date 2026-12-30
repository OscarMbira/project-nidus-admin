import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { describe, it, expect } from 'vitest'

const src = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../AdminLogin.jsx'), 'utf8')

describe('Admin login integrity', () => {
  it('shows product identity, 2FA hint, theme classes, and no trial CTA', () => {
    expect(src).toContain('Nidus')
    expect(src).toContain('Admin')
    expect(src).toContain('font-extrabold tracking-tight')
    expect(src).toContain('from-orange-400 via-red-500 to-red-600')
    expect(src).toContain('from-blue-400 via-cyan-400 to-blue-500')
    expect(src).toContain('Authorised operators only')
    expect(src).toContain('text-red-600 dark:text-red-400')
    expect(src).toContain('text-sm font-bold uppercase tracking-wide')
    expect(src).toContain('authentication code follows')
    expect(src).toContain('dark:bg-gray-900')
    expect(src).toContain('bg-gray-50')
    expect(src).not.toContain('bg-gray-950')
    expect(src).not.toMatch(/Start free trial/i)
  })
})
