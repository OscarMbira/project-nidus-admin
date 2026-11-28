#!/usr/bin/env node
/**
 * Secrets must never reach a browser bundle (v1360 finding: the service key was in the built Admin shell and modules; monorepo has the same check).
 *
 *   node scripts/check-bundle-secrets.mjs            source check + scan of built files (shell/dist, modules/*\/dist)
 *   node scripts/check-bundle-secrets.mjs --source   source check only (CI, where no .env exists)
 *
 * 1. Source: no code may read import.meta.env as a whole object or by a computed key (const env = import.meta.env,
 *    import.meta.env[key], {...import.meta.env}). Vite then copies EVERY VITE_ setting into the bundle.
 * 2. Built files: no secret value from .env (names with SERVICE_ROLE, SECRET, PASSWORD, PASS, PRIVATE, TOKEN — not
 *    ANON) may appear in any built .js / .html / .json file.
 * 3. Warning: a secret named VITE_… is one mistake away from the browser; give it a name without VITE_.
 * Exit 1 on a finding. Values are never printed.
 */
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const SOURCE_DIRS = ['shell', 'modules', 'packages']
const SKIP_DIRS = new Set(['node_modules', 'dist', '.turbo', '__tests__', 'coverage'])
const SECRET_NAME = /(SERVICE_ROLE|SECRET|PASSWORD|_PASS$|PRIVATE|_TOKEN$)/i
// import.meta.env not followed by `.NAME` / `?.NAME`, outside comments.
export const WHOLE_ENV = /import\.meta\.env(?!\s*\??\.\s*[A-Za-z_])/

function* walk(dir, filter) {
  if (!fs.existsSync(dir)) return
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name)
    if (e.isDirectory()) { if (!SKIP_DIRS.has(e.name)) yield* walk(p, filter) } else if (filter(e.name)) yield p
  }
}

export function findWholeEnvReads(text) {
  const out = []
  text.split(/\r?\n/).forEach((line, i) => {
    const code = line.replace(/\/\/.*$/, '').replace(/\/\*.*?\*\//g, '')
    if (/^\s*\*/.test(line)) return
    if (WHOLE_ENV.test(code)) out.push(i + 1)
  })
  return out
}

export function parseEnv(text) {
  const out = {}
  for (const raw of String(text).split(/\r?\n/)) {
    const line = raw.trim()
    if (!line || line.startsWith('#')) continue
    const eq = line.indexOf('=')
    if (eq <= 0) continue
    out[line.slice(0, eq).trim()] = line.slice(eq + 1).trim().replace(/^['"]|['"]$/g, '')
  }
  return out
}

export const secretEntries = (env) => Object.entries(env).filter(([k, v]) => SECRET_NAME.test(k) && !/ANON/i.test(k) && v && v.length >= 12)

function main() {
  const sourceOnly = process.argv.includes('--source')
  const problems = []
  const warnings = []

  for (const dir of SOURCE_DIRS) {
    for (const file of walk(path.join(ROOT, dir), (n) => /\.(js|jsx|ts|tsx|mjs)$/.test(n))) {
      for (const line of findWholeEnvReads(fs.readFileSync(file, 'utf8'))) {
        problems.push(`${path.relative(ROOT, file)}:${line} reads import.meta.env as a whole object or by a computed key`)
      }
    }
  }

  if (!sourceOnly) {
    const envFiles = ['.env', '.env.local', '.env.production', '.env.development'].map((f) => path.join(ROOT, f)).filter((f) => fs.existsSync(f))
    const secrets = envFiles.flatMap((f) => secretEntries(parseEnv(fs.readFileSync(f, 'utf8'))))
    for (const [name] of secrets) if (name.startsWith('VITE_')) warnings.push(`${name} is a secret with a VITE_ name — rename it without VITE_ so Vite can never expose it`)
    const dists = [
      path.join(ROOT, 'shell', 'dist'),
      ...fs.readdirSync(path.join(ROOT, 'modules')).map((m) => path.join(ROOT, 'modules', m, 'dist')),
    ]
    for (const dist of dists) {
      if (!fs.existsSync(dist)) continue
      for (const file of (function* () { yield* walkAll(dist) })()) {
        const text = fs.readFileSync(file, 'utf8')
        for (const [name, value] of secrets) if (text.includes(value)) problems.push(`${path.relative(ROOT, file)} contains the value of ${name}`)
      }
    }
  }

  for (const w of warnings) console.warn(`warning: ${w}`)
  if (problems.length) {
    console.error(`Secrets check failed (${problems.length}):\n- ${problems.join('\n- ')}`)
    process.exit(1)
  }
  console.log(`Secrets check passed${sourceOnly ? ' (source only)' : ''}.`)
}

function* walkAll(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name)
    if (e.isDirectory()) yield* walkAll(p)
    else if (/\.(js|mjs|html|json|map)$/.test(e.name)) yield p
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main()
