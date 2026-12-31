/**
 * v289 (monorepo v1371) — System › Portal Defaults ("Client and donor portal with evidence", P8).
 * Tabs: Defaults (system defaults and maximums for portal guests: invitation length, code minutes and tries, visit
 * length, guests per portal, reminder working days) · Audit details. Every change asks for a reason and is audited
 * (SQL v289). Admin never sees guests, evidence or portal content. Field help (rule 23), unsaved-changes guard.
 */
import { useEffect, useMemo, useState } from 'react'
import {
  PORTAL_DEFAULT_FIELDS,
  fetchPortalDefaults,
  setPortalDefaults,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validatePortalDefaults,
} from '@nidus-admin/shared'
import {
  AdminFieldLabelWithHelp,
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
  { value: 'defaults', label: 'Defaults' },
  { value: 'audit', label: 'Audit details' },
]

const toForm = (d = {}) => Object.fromEntries(PORTAL_DEFAULT_FIELDS.map((f) => [f.key, d[f.key] === undefined || d[f.key] === null ? '' : String(d[f.key])]))

export default function PortalDefaultsPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.portal_evidence.edit')
  const { confirm, modal } = useConfirmAction()
  const { showSuccess, showError } = useToast()
  const [tab, setTab] = useState('defaults')
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [record, setRecord] = useState(null)
  const [form, setForm] = useState(null)
  const [base, setBase] = useState(null)

  const apply = (data) => {
    setRecord(data)
    const f = toForm(data?.defaults)
    setForm(f); setBase(f)
  }

  useEffect(() => {
    let cancelled = false
    fetchPortalDefaults().then(({ data, error: e }) => {
      if (cancelled) return
      setError(e)
      if (data) apply(data)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const isDirty = useMemo(() => canEdit && JSON.stringify(form) !== JSON.stringify(base), [canEdit, form, base])
  useUnsavedChangesGuard(isDirty, 'You have unsaved Portal Defaults changes.')

  const save = () => {
    const problem = validatePortalDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the portal defaults?',
      message: 'Organisations without their own values use them at once. The maximums also cap what any organisation may set.',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setPortalDefaults(form, reason)
        if (err) { showError(err); return }
        if (data) apply(data)
        showSuccess('Portal defaults saved.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading portal defaults..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Portal defaults not available" description={error || 'Run monorepo SQL v1724–v1729 and Admin SQL v289.'} />
      </div>
    )
  }

  const disabled = !canEdit
  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }))

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Portal Defaults</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          Client and donor portal guests: how long their personal links and visits last, their sign-in codes, how many a portal can have and when they are reminded. An organisation's PMO admin can set lower values for their organisation.
        </p>
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'defaults' && (
        <div className={PANEL}>
          <div className="grid gap-4 sm:grid-cols-2">
            {PORTAL_DEFAULT_FIELDS.map((f) => (
              <div key={f.key}>
                <AdminFieldLabelWithHelp helpKey={`admin.portal_settings.${f.key}`} htmlFor={`pd-${f.key}`} className={LABEL}>{f.label} *</AdminFieldLabelWithHelp>
                <input id={`pd-${f.key}`} type="number" min={f.min} max={f.max} step={1} value={form[f.key]} onChange={set(f.key)} disabled={disabled} className={`mt-1 ${INPUT}`} />
              </div>
            ))}
          </div>
          <p className="text-xs text-gray-500 dark:text-gray-400">
            In use: {record.organisation_overrides ?? 0} organisation(s) have their own settings.
          </p>
          {canEdit && (
            <div className="flex gap-2">
              <button type="button" className={BTN2} disabled={!isDirty} onClick={() => setForm(base)}>Cancel</button>
              <button type="button" className={BTN} disabled={!isDirty} onClick={save}>Save changes</button>
            </div>
          )}
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When these defaults were added and last changed. Every change is also in the admin audit log.">
          <AuditCard title="Identity" description="What this record is.">
            <AuditField label="Record" value="Client and donor portal system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="Apps" value="Platform (guests sign in by emailed code); the Simulator uses a practice client" />
            <AuditField label="Organisations with their own values" value={String(record.organisation_overrides ?? 0)} />
          </AuditCard>
          <AuditCard title="Record history" description="Creation and the last change.">
            <AuditTimestampPair dateLabel="Added at" value={record.defaults?.created_at} />
            <AuditTimestampPair dateLabel="Last updated" value={record.defaults?.updated_at} />
            <AuditField label="Last updated by" value={record.defaults?.updated_by_name || null} />
          </AuditCard>
        </AuditDetailsPanel>
      )}

      {modal}
    </div>
  )
}
