// v1360: the bundle secrets check — node --test scripts/__tests__/check-bundle-secrets.test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { findWholeEnvReads, parseEnv, secretEntries } from '../check-bundle-secrets.mjs'

test('flags whole-object and computed-key reads of import.meta.env, not named reads or comments', () => {
  const code = [
    'const env = import.meta.env',
    'const a = import.meta.env.VITE_SUPABASE_URL',
    'const b = import.meta.env?.VITE_X',
    'const c = import.meta.env[key]',
    'const d = { ...import.meta.env }',
    '// const env = import.meta.env',
    ' * import.meta.env in a doc comment',
    'if (import.meta.env.DEV) {}',
  ].join('\n')
  assert.deepEqual(findWholeEnvReads(code), [1, 4, 5])
})

test('secret names are found, anon keys and short values ignored', () => {
  const env = parseEnv([
    'VITE_SUPABASE_URL=https://x.supabase.co',
    'VITE_SUPABASE_ANON_KEY=eyJhbGciOiJIUzI1NiJ9.anon.key.value',
    "VITE_SUPABASE_SERVICE_ROLE_KEY='eyJhbGciOiJIUzI1NiJ9.service.key.value'",
    'SUPABASE_DB_PASSWORD=a-long-database-password',
    'VITE_SMTP_PASS=',
    '# COMMENT_SECRET=ignored-because-commented',
  ].join('\n'))
  assert.deepEqual(secretEntries(env).map(([k]) => k), ['VITE_SUPABASE_SERVICE_ROLE_KEY', 'SUPABASE_DB_PASSWORD'])
  assert.equal(env.VITE_SUPABASE_SERVICE_ROLE_KEY, 'eyJhbGciOiJIUzI1NiJ9.service.key.value')
})
