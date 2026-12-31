/**
 * v287 (monorepo v1369) — System › Field Capture Defaults: the system defaults for offline site and field
 * capture (projects per device, how long closed records stay offline, storage per device, photo limits and
 * size, when unused devices are cleared). Organisations without their own values use these. Details | Audit
 * details tabs (rule 16.1), field help (rule 23), unsaved-changes guard. Save asks for a reason and is audited
 * (SQL v287). Admin never sees captured records, photos or device content.
 */
import { useEffect, useMemo, useState } from 'react'
import {
  FIELD_CAPTURE_SETTING_FIELDS,
  fetchFieldCaptureDefaults,
  setFieldCaptureDefaults,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateFieldCaptureDefaults,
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
const toForm = (d) => Object.fromEntries(FIELD_CAPTURE_SETTING_FIELDS.map((f) => [f.key, String(d[f.key] ?? '')]))

export default function FieldCaptureDefaultsPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.field_capture.edit')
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
    fetchFieldCaptureDefaults().then(({ data, error: e }) => {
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
  useUnsavedChangesGuard(isDirty, 'You have unsaved Field Capture changes.')
  const set = (field) => (e) => setForm((f) => ({ ...f, [field]: e.target.value }))

  const save = () => {
    const problem = validateFieldCaptureDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the Field Capture defaults?',
      message: 'Organisations without their own values use the new defaults from each device’s next sync.',
      confirmLabel: 'Save',
      requireReason: true,
      reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setFieldCaptureDefaults(form, reason)
        if (err) { showError(err); return }
        if (data) setRecord(data)
        setBaseline(form)
        showSuccess('Field Capture defaults saved.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading defaults..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Defaults not available" description={error || 'Run monorepo SQL v1712 and Admin SQL v287.'} />
      </div>
    )
  }

  const disabled = !canEdit

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div className="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
        <div>
          <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Field Capture Defaults</h1>
          <p className="text-sm text-gray-600 dark:text-gray-400">
            Limits for working offline on site. Organisations can set their own values on PMO › Field capture.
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
            {FIELD_CAPTURE_SETTING_FIELDS.map((f) => (
              <div key={f.key}>
                <AdminFieldLabelWithHelp helpKey={`admin.field_capture_settings.${f.key}`} htmlFor={`fc-${f.key}`} className={LABEL}>{f.label} *</AdminFieldLabelWithHelp>
                <input id={`fc-${f.key}`} type="number" min={f.min} max={f.max} step={1} value={form[f.key]} onChange={set(f.key)} disabled={disabled} className={`mt-1 ${INPUT}`} />
              </div>
            ))}
          </div>
          <p className="text-xs text-gray-500 dark:text-gray-400">
            In use: {record.organisation_overrides ?? 0} organisation(s) keep their own values.
          </p>
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When these defaults were added and last changed. Every change is also in the admin audit log.">
          <AuditCard title="Identity" description="What this record is.">
            <AuditField label="Record" value="Field Capture system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="Apps" value="Platform, Simulator, Planner" />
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
