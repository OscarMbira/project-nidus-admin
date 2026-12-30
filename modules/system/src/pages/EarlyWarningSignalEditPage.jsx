/**
 * v283 (monorepo v1365) — edit one early-warning signal's system defaults on its own routed page
 * (Admin rule 18): on / off, Watch value, At-risk value. Details | Audit details tabs (rule 16.1), field help
 * (rule 23), unsaved-changes guard. Save asks for a reason and is audited (SQL v283). Switching a signal off
 * is a danger confirmation: it stops the signal for every organisation and project.
 */
import { useEffect, useMemo, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { ArrowLeft } from 'lucide-react'
import {
  EARLY_WARNING_GROUP_LABELS,
  EARLY_WARNING_UNIT_LABELS,
  earlyWarningAppsLabel,
  earlyWarningDirectionLabel,
  fetchEarlyWarningSignals,
  setEarlyWarningSignal,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateEarlyWarningDefaults,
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

const LIST_PATH = '/system/early-warning'
const INPUT = 'w-full rounded border border-gray-300 bg-white px-3 py-2 text-sm text-gray-900 dark:border-gray-700 dark:bg-gray-900 dark:text-gray-100 sm:w-48'
const LABEL = 'block text-sm font-medium text-gray-700 dark:text-gray-300'
const TABS = [{ value: 'details', label: 'Details' }, { value: 'audit', label: 'Audit details' }]
const toForm = (s) => ({
  enabled: s.is_enabled ? 'on' : 'off',
  watch: s.default_watch === null || s.default_watch === undefined ? '' : String(s.default_watch),
  atRisk: s.default_at_risk === null || s.default_at_risk === undefined ? '' : String(s.default_at_risk),
})

export default function EarlyWarningSignalEditPage() {
  const { code = '' } = useParams()
  const navigate = useNavigate()
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.early_warning.edit')
  const { confirm, modal } = useConfirmAction()
  const { showSuccess, showError } = useToast()
  const [tab, setTab] = useState('details')
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [signal, setSignal] = useState(null)
  const [form, setForm] = useState(null)
  const [baseline, setBaseline] = useState(null)

  useEffect(() => {
    let cancelled = false
    fetchEarlyWarningSignals().then(({ data, error: e }) => {
      if (cancelled) return
      const found = data.find((s) => s.signal_code === code) || null
      setError(e)
      setSignal(found)
      setForm(found ? toForm(found) : null)
      setBaseline(found ? toForm(found) : null)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [code])

  const isDirty = useMemo(() => canEdit && form && JSON.stringify(form) !== JSON.stringify(baseline), [canEdit, form, baseline])
  const { requestNavigation } = useUnsavedChangesGuard(isDirty, 'You have unsaved early-warning changes.')
  const set = (field) => (e) => setForm((f) => ({ ...f, [field]: e.target.value }))

  const save = () => {
    const problem = validateEarlyWarningDefaults(signal, form.watch, form.atRisk)
    if (problem) { showError(problem); return }
    const switchingOff = form.enabled === 'off' && signal.is_enabled
    confirm({
      title: switchingOff ? `Switch "${signal.label}" off everywhere?` : `Save the defaults for "${signal.label}"?`,
      message: switchingOff
        ? 'No organisation or project will see this signal, whatever their own settings say. Open warnings for it close at the next check.'
        : 'Organisations and projects without their own values use the new defaults from the next check.',
      confirmLabel: switchingOff ? 'Switch off' : 'Save',
      danger: switchingOff,
      requireReason: true,
      reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { error: err } = await setEarlyWarningSignal(signal.signal_code, {
          enabled: form.enabled === 'on', watch: form.watch, atRisk: form.atRisk,
        }, reason)
        if (err) { showError(err); return }
        setBaseline(form)
        showSuccess(`${signal.label}: defaults saved.`)
        navigate(LIST_PATH)
      },
    })
  }

  if (loading) return <LoadingState message="Loading signal..." />

  const back = (
    <button type="button" onClick={() => requestNavigation(LIST_PATH)}
      className="mb-4 flex items-center gap-2 text-gray-600 hover:text-gray-900 dark:text-gray-400 dark:hover:text-white">
      <ArrowLeft className="h-4 w-4" />
      Back to Early Warning Defaults
    </button>
  )

  if (!signal || !form) {
    return (
      <div className="p-4 md:p-6">
        {back}
        <EmptyState title="Signal not found" description={error || 'Go back and pick another signal.'} />
      </div>
    )
  }

  const disabled = !canEdit
  const isFlag = signal.unit === 'flag'

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        {back}
        <div className="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
          <div>
            <h1 className="break-words text-2xl font-semibold text-gray-900 dark:text-gray-100">{signal.label}</h1>
            <p className="text-sm text-gray-600 dark:text-gray-400">{signal.description}</p>
          </div>
          {canEdit && (
            <div className="flex flex-wrap gap-2">
              <button type="button" onClick={() => requestNavigation(LIST_PATH)}
                className="rounded border border-gray-300 px-3 py-1.5 text-sm text-gray-700 hover:bg-gray-100 dark:border-gray-600 dark:text-gray-300 dark:hover:bg-gray-800">
                Cancel
              </button>
              <button type="button" onClick={save} disabled={!isDirty}
                className="rounded bg-blue-600 px-3 py-1.5 text-sm font-medium text-white hover:bg-blue-700 disabled:opacity-50">
                Save changes
              </button>
            </div>
          )}
        </div>
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'details' && (
        <div className="space-y-5 rounded-lg border border-gray-200 bg-white p-4 md:p-6 dark:border-gray-700 dark:bg-gray-900">
          <dl className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <div><dt className="text-xs font-medium text-gray-500 dark:text-gray-400">Group</dt><dd className="text-sm text-gray-900 dark:text-gray-100">{EARLY_WARNING_GROUP_LABELS[signal.signal_group] || signal.signal_group}</dd></div>
            <div><dt className="text-xs font-medium text-gray-500 dark:text-gray-400">Apps</dt><dd className="text-sm text-gray-900 dark:text-gray-100">{earlyWarningAppsLabel(signal.apps)}</dd></div>
            <div><dt className="text-xs font-medium text-gray-500 dark:text-gray-400">Unit</dt><dd className="text-sm text-gray-900 dark:text-gray-100">{EARLY_WARNING_UNIT_LABELS[signal.unit] || signal.unit}</dd></div>
            <div><dt className="text-xs font-medium text-gray-500 dark:text-gray-400">Direction</dt><dd className="text-sm text-gray-900 dark:text-gray-100">{earlyWarningDirectionLabel(signal.comparison)}</dd></div>
          </dl>
          <div className="grid gap-4 sm:grid-cols-3">
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.early_warning_signals.is_enabled" htmlFor="ew-enabled" className={LABEL}>Status</AdminFieldLabelWithHelp>
              <select id="ew-enabled" value={form.enabled} onChange={set('enabled')} disabled={disabled} className={`mt-1 ${INPUT}`}>
                <option value="on">On</option>
                <option value="off">Off — everywhere</option>
              </select>
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.early_warning_signals.default_watch" htmlFor="ew-watch" className={LABEL}>Watch at *</AdminFieldLabelWithHelp>
              <input id="ew-watch" type="number" step="any" value={form.watch} onChange={set('watch')} disabled={disabled || isFlag} className={`mt-1 ${INPUT}`} />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.early_warning_signals.default_at_risk" htmlFor="ew-at-risk" className={LABEL}>At risk at</AdminFieldLabelWithHelp>
              <input id="ew-at-risk" type="number" step="any" value={form.atRisk} onChange={set('atRisk')} disabled={disabled || isFlag} className={`mt-1 ${INPUT}`} />
            </div>
          </div>
          {isFlag && <p className="text-xs text-gray-500 dark:text-gray-400">This signal is a yes / no check: only its status can change.</p>}
          <p className="text-xs text-gray-500 dark:text-gray-400">
            In use: {signal.organisation_overrides ?? 0} organisation and {signal.project_overrides ?? 0} project overrides keep their own values.
          </p>
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When this signal was added and last changed. Every change is also in the admin audit log.">
          <AuditCard title="Identity" description="What this signal is.">
            <AuditField label="Signal" value={signal.label} />
            <AuditField label="Code" value={signal.signal_code} />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="Group" value={EARLY_WARNING_GROUP_LABELS[signal.signal_group] || signal.signal_group} />
            <AuditField label="Apps" value={earlyWarningAppsLabel(signal.apps)} />
            <AuditField label="Status" value={signal.is_enabled ? 'On' : 'Off'} />
          </AuditCard>
          <AuditCard title="Record history" description="Creation and the last change.">
            <AuditTimestampPair dateLabel="Added at" value={signal.created_at} />
            <AuditTimestampPair dateLabel="Last updated" value={signal.updated_at} />
          </AuditCard>
        </AuditDetailsPanel>
      )}

      {modal}
    </div>
  )
}
