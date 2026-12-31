/**
 * v290 (monorepo v1372) — System › Donor Reporting Defaults ("Donor and grant reporting pack", R15).
 * Tabs: Defaults (days before a report is due that people are reminded, the variance threshold that asks for a
 * note, days to submit after a period ends) · Audit details. Every change asks for a reason and is audited (SQL v290).
 * Admin never sees grants, reports or figures. Field help (rule 23), unsaved-changes guard.
 */
import { useEffect, useMemo, useState } from 'react'
import {
  DONOR_REPORTING_DEFAULT_FIELDS,
  fetchDonorReportingDefaults,
  setDonorReportingDefaults,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateDonorReportingDefaults,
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

const toForm = (d = {}) => Object.fromEntries(DONOR_REPORTING_DEFAULT_FIELDS.map((f) => [f.key, d[f.key] === undefined || d[f.key] === null ? '' : String(d[f.key])]))

export default function DonorReportingDefaultsPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.donor_reporting.edit')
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
    fetchDonorReportingDefaults().then(({ data, error: e }) => {
      if (cancelled) return
      setError(e)
      if (data) apply(data)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const isDirty = useMemo(() => canEdit && JSON.stringify(form) !== JSON.stringify(base), [canEdit, form, base])
  useUnsavedChangesGuard(isDirty, 'You have unsaved Donor Reporting Defaults changes.')

  const save = () => {
    const problem = validateDonorReportingDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the donor reporting defaults?',
      message: 'Organisations without their own values use them from the next reminder run and the next report.',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setDonorReportingDefaults(form, reason)
        if (err) { showError(err); return }
        if (data) apply(data)
        showSuccess('Donor reporting defaults saved.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading donor reporting defaults..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Donor reporting defaults not available" description={error || 'Run monorepo SQL v1732 and Admin SQL v290.'} />
      </div>
    )
  }

  const disabled = !canEdit
  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }))

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Donor Reporting Defaults</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          Donor and grant reports: when project managers and grant managers are reminded, how far spending may drift from the time elapsed before a note is needed, and how long after a period a report is due. An organisation's PMO admin can set their own values.
        </p>
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'defaults' && (
        <div className={PANEL}>
          <div className="grid gap-4 sm:grid-cols-2">
            {DONOR_REPORTING_DEFAULT_FIELDS.map((f) => (
              <div key={f.key}>
                <AdminFieldLabelWithHelp helpKey={`admin.donor_reporting_settings.${f.key}`} htmlFor={`drd-${f.key}`} className={LABEL}>{f.label} *</AdminFieldLabelWithHelp>
                <input id={`drd-${f.key}`} type="number" min={f.min} max={f.max} step={f.step} value={form[f.key]} onChange={set(f.key)} disabled={disabled} className={`mt-1 ${INPUT}`} />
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
            <AuditField label="Record" value="Donor and grant reporting system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="Apps" value="Platform and Simulator (the Simulator uses a practice donor)" />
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
