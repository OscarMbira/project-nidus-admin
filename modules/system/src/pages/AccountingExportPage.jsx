/**
 * v292 (monorepo v1374) — System › Accounting Export (A12).
 * Tabs: Health (each organisation with a ledger connection: connections by ledger, reconnect / not-signed-in counts,
 * failed and waiting records, last reads — no tokens, clients or amounts; plus Simulator practice-ledger totals) ·
 * Defaults (payment read hours, spend read hour, tries before a record fails) · Audit details. Every change asks for
 * a reason and is audited (SQL v292). Field help (rule 23), unsaved-changes guard.
 */
import { useEffect, useMemo, useState } from 'react'
import {
  ACCOUNTING_DEFAULT_FIELDS,
  accountingHealthState,
  fetchAccountingDefaults,
  fetchAccountingHealth,
  setAccountingDefaults,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateAccountingDefaults,
} from '@nidus-admin/shared'
import {
  AdminBadge,
  AdminFieldLabelWithHelp,
  AdminTable,
  AuditCard,
  AuditDetailsPanel,
  AuditField,
  AuditTimestampPair,
  DetailAuditTabList,
  EmptyState,
  LoadingState,
  useConfirmAction,
  useToast,
} from '@nidus-admin/ui'

const INPUT = 'w-full rounded border border-gray-300 bg-white px-3 py-2 text-sm text-gray-900 dark:border-gray-700 dark:bg-gray-900 dark:text-gray-100'
const LABEL = 'block text-sm font-medium text-gray-700 dark:text-gray-300'
const PANEL = 'space-y-5 rounded-lg border border-gray-200 bg-white p-4 md:p-6 dark:border-gray-700 dark:bg-gray-900'
const BTN = 'rounded bg-blue-600 px-3 py-1.5 text-sm font-medium text-white hover:bg-blue-700 disabled:opacity-50'
const BTN2 = 'rounded border border-gray-300 px-3 py-1.5 text-sm text-gray-700 hover:bg-gray-100 disabled:opacity-50 dark:border-gray-600 dark:text-gray-300 dark:hover:bg-gray-800'
const TABS = [
  { value: 'health', label: 'Health' },
  { value: 'defaults', label: 'Defaults' },
  { value: 'audit', label: 'Audit details' },
]
const when = (v) => (v ? String(v).slice(0, 16).replace('T', ' ') : '—')
const toForm = (d = {}) => Object.fromEntries(ACCOUNTING_DEFAULT_FIELDS.map((f) => [f.key, d[f.key] === undefined || d[f.key] === null ? '' : String(d[f.key])]))

export default function AccountingExportPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.accounting_export.edit')
  const { confirm, modal } = useConfirmAction()
  const { showSuccess, showError } = useToast()
  const [tab, setTab] = useState('health')
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [record, setRecord] = useState(null)
  const [health, setHealth] = useState(null)
  const [form, setForm] = useState(null)
  const [base, setBase] = useState(null)
  const [query, setQuery] = useState('')

  const applyDefaults = (data) => {
    setRecord(data)
    const f = toForm(data?.defaults || {})
    setForm(f); setBase(f)
  }

  useEffect(() => {
    let cancelled = false
    Promise.all([fetchAccountingDefaults(), fetchAccountingHealth()]).then(([d, h]) => {
      if (cancelled) return
      setError(d.error || h.error)
      if (d.data) applyDefaults(d.data)
      setHealth(h.data || null)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const isDirty = useMemo(() => canEdit && JSON.stringify(form) !== JSON.stringify(base), [canEdit, form, base])
  useUnsavedChangesGuard(isDirty, 'You have unsaved Accounting Export changes.')

  const saveDefaults = () => {
    const problem = validateAccountingDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the accounting export defaults?',
      message: 'Organisations without their own read times use them from the next run. The number of tries applies to every organisation.',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setAccountingDefaults(form, reason)
        if (err) { showError(err); return }
        if (data) applyDefaults(data)
        showSuccess('Accounting export defaults saved.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading accounting export..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Accounting export not available" description={error || 'Run monorepo SQL v1750–v1751 and Admin SQL v292.'} />
      </div>
    )
  }

  const orgs = health?.organisations || []
  const q = query.trim().toLowerCase()
  const shown = q ? orgs.filter((o) => [o.account_name, accountingHealthState(o).label].some((v) => String(v || '').toLowerCase().includes(q))) : orgs
  const sim = health?.simulator || {}
  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }))

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Accounting Export</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          Organisations sending invoices to Xero, Sage or files, and the rules for reading payments and spend back. Ledger sign-ins, clients and amounts are not shown here.
        </p>
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'health' && (
        <div className="space-y-4">
          <p className="text-sm text-gray-600 dark:text-gray-400">
            {orgs.length} organisation{orgs.length === 1 ? '' : 's'} with a ledger · Simulator: {sim.learners ?? 0} learners, {sim.sent ?? 0} sent, {sim.failed ?? 0} failed
          </p>
          <label data-help="exempt" htmlFor="ae-search" className="sr-only">Search organisations</label>
          <input id="ae-search" className={`${INPUT} max-w-sm`} placeholder="Search by organisation or state…" value={query} onChange={(e) => setQuery(e.target.value)} />
          {!shown.length ? (
            <EmptyState title="No ledger connections" description={q ? 'No organisation matches the search.' : 'No organisation has connected a ledger yet.'} />
          ) : (
            <AdminTable
              rows={shown.map((o) => ({ ...o, id: o.account_id, state: accountingHealthState(o).label }))}
              pageSize={25}
              columns={[
                { key: 'account_name', label: 'Organisation', render: (o) => <span className="font-medium">{o.account_name}</span> },
                { key: 'state', label: 'State', render: (o) => { const s = accountingHealthState(o); return <AdminBadge variant={s.variant} label={s.label} /> } },
                { key: 'connections', label: 'Ledgers', render: (o) => [o.xero && `Xero ${o.xero}`, o.sage_bca && `Sage ${o.sage_bca}`, o.file && `File ${o.file}`].filter(Boolean).join(' · ') || '—' },
                { key: 'failed', label: 'Failed' },
                { key: 'waiting', label: 'Waiting' },
                { key: 'sent_30_days', label: 'Sent (30 days)' },
                { key: 'last_payment_read_at', label: 'Payments read', render: (o) => when(o.last_payment_read_at) },
                { key: 'last_spend_read_at', label: 'Spend read', render: (o) => when(o.last_spend_read_at) },
              ]}
            />
          )}
        </div>
      )}

      {tab === 'defaults' && (
        <div className={PANEL}>
          <p className="text-sm text-gray-600 dark:text-gray-400">{record.organisations_with_own ?? 0} organisation(s) set their own read times.</p>
          <div className="grid gap-4 sm:grid-cols-3">
            {ACCOUNTING_DEFAULT_FIELDS.map((f) => (
              <div key={f.key}>
                <AdminFieldLabelWithHelp helpKey={`admin.accounting_settings.${f.key}`} htmlFor={`aed-${f.key}`} className={LABEL}>{f.label} *</AdminFieldLabelWithHelp>
                <input id={`aed-${f.key}`} type="number" min={f.min} max={f.max} step={1} value={form[f.key]} onChange={set(f.key)} disabled={!canEdit} className={`mt-1 ${INPUT}`} />
              </div>
            ))}
          </div>
          {canEdit && (
            <div className="flex gap-2">
              <button type="button" className={BTN2} disabled={!isDirty} onClick={() => setForm(base)}>Cancel</button>
              <button type="button" className={BTN} disabled={!isDirty} onClick={saveDefaults}>Save changes</button>
            </div>
          )}
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When the accounting export defaults were last changed. Every change is also in the admin audit log.">
          <AuditCard title="Identity" description="What this record is.">
            <AuditField label="Record" value="Accounting export system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="App" value="Platform (Simulator practice ledger reads at once)" />
            <AuditField label="Organisations with their own read times" value={String(record.organisations_with_own ?? 0)} />
          </AuditCard>
          <AuditCard title="Record history" description="The last change.">
            <AuditTimestampPair dateLabel="Last updated" value={record.defaults?.updated_at} />
            <AuditField label="Last updated by" value={record.defaults?.updated_by_name || null} />
          </AuditCard>
        </AuditDetailsPanel>
      )}

      {modal}
    </div>
  )
}
