/**
 * v284 (monorepo v1367) — System › Lessons to Risks Defaults: the system defaults used to suggest risks
 * from earlier lessons (number of suggestions, minimum match, promotion threshold, after-create notice).
 * Organisations without their own values use these. Details | Audit details tabs (rule 16.1), field help
 * (rule 23), unsaved-changes guard. Save asks for a reason and is audited (SQL v284).
 */
import { useEffect, useMemo, useState } from 'react'
import {
  fetchLessonsToRisksDefaults,
  setLessonsToRisksDefaults,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateLessonsToRisksDefaults,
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
  max_suggestions: String(d.max_suggestions ?? ''),
  min_score: String(d.min_score ?? ''),
  promote_threshold: String(d.promote_threshold ?? ''),
  prompt_after_create: d.prompt_after_create ? 'on' : 'off',
})

export default function LessonsToRisksDefaultsPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.lessons_to_risks.edit')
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
    fetchLessonsToRisksDefaults().then(({ data, error: e }) => {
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
  useUnsavedChangesGuard(isDirty, 'You have unsaved Lessons to Risks changes.')
  const set = (field) => (e) => setForm((f) => ({ ...f, [field]: e.target.value }))

  const save = () => {
    const problem = validateLessonsToRisksDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the Lessons to Risks defaults?',
      message: 'Organisations without their own values use the new defaults the next time suggestions load.',
      confirmLabel: 'Save',
      requireReason: true,
      reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setLessonsToRisksDefaults({
          ...form, prompt_after_create: form.prompt_after_create === 'on',
        }, reason)
        if (err) { showError(err); return }
        if (data) setRecord(data)
        setBaseline(form)
        showSuccess('Lessons to Risks defaults saved.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading defaults..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Defaults not available" description={error || 'Run Admin SQL v284 and monorepo SQL v1699.'} />
      </div>
    )
  }

  const disabled = !canEdit

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div className="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
        <div>
          <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Lessons to Risks Defaults</h1>
          <p className="text-sm text-gray-600 dark:text-gray-400">
            How risks are suggested from earlier lessons. Organisations can set their own values on their Lesson Reuse page.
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
              <AdminFieldLabelWithHelp helpKey="admin.lessons_to_risks_settings.max_suggestions" htmlFor="ltr-max" className={LABEL}>Number of suggestions *</AdminFieldLabelWithHelp>
              <input id="ltr-max" type="number" min={1} max={50} step={1} value={form.max_suggestions} onChange={set('max_suggestions')} disabled={disabled} className={`mt-1 ${INPUT}`} />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.lessons_to_risks_settings.min_score" htmlFor="ltr-min" className={LABEL}>Minimum match (0 to 1) *</AdminFieldLabelWithHelp>
              <input id="ltr-min" type="number" min={0} max={1} step="0.05" value={form.min_score} onChange={set('min_score')} disabled={disabled} className={`mt-1 ${INPUT}`} />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.lessons_to_risks_settings.promote_threshold" htmlFor="ltr-threshold" className={LABEL}>Suggest promoting after (projects) *</AdminFieldLabelWithHelp>
              <input id="ltr-threshold" type="number" min={1} max={100} step={1} value={form.promote_threshold} onChange={set('promote_threshold')} disabled={disabled} className={`mt-1 ${INPUT}`} />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.lessons_to_risks_settings.prompt_after_create" htmlFor="ltr-prompt" className={LABEL}>Notice after a project is created</AdminFieldLabelWithHelp>
              <select id="ltr-prompt" value={form.prompt_after_create} onChange={set('prompt_after_create')} disabled={disabled} className={`mt-1 ${INPUT}`}>
                <option value="on">On</option>
                <option value="off">Off</option>
              </select>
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
            <AuditField label="Record" value="Lessons to Risks system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="Apps" value="Platform, Simulator" />
            <AuditField label="Organisations with their own values" value={String(record.organisation_overrides ?? 0)} />
          </AuditCard>
          <AuditCard title="Record history" description="Creation and the last change.">
            <AuditTimestampPair dateLabel="Added at" value={record.created_at} />
            <AuditTimestampPair dateLabel="Last updated" value={record.updated_at} />
          </AuditCard>
        </AuditDetailsPanel>
      )}

      {modal}
    </div>
  )
}
