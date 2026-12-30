/**
 * v285 (monorepo v1368) — System › Benefits After Closure Defaults: the system defaults for tracking benefits
 * after a project closes (how long tracking runs before review, how early owners are reminded, when the PMO
 * is told about an overdue measurement). Organisations without their own values use these. Details | Audit
 * details tabs (rule 16.1), field help (rule 23), unsaved-changes guard. Save asks for a reason and is audited
 * (SQL v285).
 */
import { useEffect, useMemo, useState } from 'react'
import {
  fetchBenefitsAfterClosureDefaults,
  setBenefitsAfterClosureDefaults,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateBenefitsAfterClosureDefaults,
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

const INPUT = 'w-full rounded border border-gray-300 bg-white px-3 py-2 text-sm text-gray-900 dark:border-gray-700 dark:bg-gray-900 dark:text-gray-100 sm:w-48'
const LABEL = 'block text-sm font-medium text-gray-700 dark:text-gray-300'
const TABS = [{ value: 'details', label: 'Details' }, { value: 'audit', label: 'Audit details' }]
const toForm = (d) => ({
  review_by_months: String(d.review_by_months ?? ''),
  lead_days: String(d.lead_days ?? ''),
  escalation_days: String(d.escalation_days ?? ''),
})

export default function BenefitsAfterClosureDefaultsPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.benefits_after_closure.edit')
  const { confirm, modal } = useConfirmAction()
  const { showSuccess, showError } = useToast()
  const [tab, setTab] = useState('details')
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [record, setRecord] = useState(null)
  const [form, setForm] = useState(null)
  const [baseline, setBaseline] = useState(null)

  useEffect(() => {
    let cancelled = false
    fetchBenefitsAfterClosureDefaults().then(({ data, error: e }) => {
      if (cancelled) return
      setError(e)
      setRecord(data || null)
      setForm(data ? toForm(data) : null)
      setBaseline(data ? toForm(data) : null)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const isDirty = useMemo(() => canEdit && form && JSON.stringify(form) !== JSON.stringify(baseline), [canEdit, form, baseline])
  useUnsavedChangesGuard(isDirty, 'You have unsaved Benefits After Closure changes.')
  const set = (field) => (e) => setForm((f) => ({ ...f, [field]: e.target.value }))

  const save = () => {
    const problem = validateBenefitsAfterClosureDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the Benefits After Closure defaults?',
      message: 'Organisations without their own values use the new defaults for benefits handed over from now on and for the next reminders.',
      confirmLabel: 'Save',
      requireReason: true,
      reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setBenefitsAfterClosureDefaults(form, reason)
        if (err) { showError(err); return }
        if (data) setRecord(data)
        setBaseline(form)
        showSuccess('Benefits After Closure defaults saved.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading defaults..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Defaults not available" description={error || 'Run monorepo SQL v1705 and Admin SQL v285.'} />
      </div>
    )
  }

  const disabled = !canEdit

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div className="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
        <div>
          <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Benefits After Closure Defaults</h1>
          <p className="text-sm text-gray-600 dark:text-gray-400">
            How benefits are tracked after a project closes. Organisations can set their own values on their Benefits After Closure page.
          </p>
        </div>
        {canEdit && (
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={() => setForm(baseline)} disabled={!isDirty}
              className="rounded border border-gray-300 px-3 py-1.5 text-sm text-gray-700 hover:bg-gray-100 disabled:opacity-50 dark:border-gray-600 dark:text-gray-300 dark:hover:bg-gray-800">
              Cancel
            </button>
            <button type="button" onClick={save} disabled={!isDirty}
              className="rounded bg-blue-600 px-3 py-1.5 text-sm font-medium text-white hover:bg-blue-700 disabled:opacity-50">
              Save changes
            </button>
          </div>
        )}
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'details' && (
        <div className="space-y-5 rounded-lg border border-gray-200 bg-white p-4 md:p-6 dark:border-gray-700 dark:bg-gray-900">
          <div className="grid gap-4 sm:grid-cols-2">
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.benefits_after_closure_settings.review_by_months" htmlFor="bac-months" className={LABEL}>Review tracking after (months) *</AdminFieldLabelWithHelp>
              <input id="bac-months" type="number" min={1} max={120} step={1} value={form.review_by_months} onChange={set('review_by_months')} disabled={disabled} className={`mt-1 ${INPUT}`} />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.benefits_after_closure_settings.lead_days" htmlFor="bac-lead" className={LABEL}>Remind owners before (days) *</AdminFieldLabelWithHelp>
              <input id="bac-lead" type="number" min={0} max={60} step={1} value={form.lead_days} onChange={set('lead_days')} disabled={disabled} className={`mt-1 ${INPUT}`} />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.benefits_after_closure_settings.escalation_days" htmlFor="bac-escalation" className={LABEL}>Tell the PMO after (days overdue) *</AdminFieldLabelWithHelp>
              <input id="bac-escalation" type="number" min={1} max={120} step={1} value={form.escalation_days} onChange={set('escalation_days')} disabled={disabled} className={`mt-1 ${INPUT}`} />
            </div>
          </div>
          <p className="text-xs text-gray-500 dark:text-gray-400">
            In use: {record.organisation_overrides ?? 0} organisation(s) keep their own values.
          </p>
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When these defaults were added and last changed. Every change is also in the admin audit log.">
          <AuditCard title="Identity" description="What this record is.">
            <AuditField label="Record" value="Benefits After Closure system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="Apps" value="Platform, Simulator" />
            <AuditField label="Organisations with their own values" value={String(record.organisation_overrides ?? 0)} />
          </AuditCard>
          <AuditCard title="Record history" description="Creation and the last change.">
            <AuditTimestampPair dateLabel="Added at" value={record.created_at} />
            <AuditTimestampPair dateLabel="Last updated" value={record.updated_at} />
            <AuditField label="Last updated by" value={record.updated_by_name || null} />
          </AuditCard>
        </AuditDetailsPanel>
      )}

      {modal}
    </div>
  )
}
