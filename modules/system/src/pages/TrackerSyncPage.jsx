/**
 * v293 (monorepo v1375) — System › Tracker Sync (T11).
 * Tabs: Health (each organisation with a Jira / Azure DevOps connection: connections by tracker and status, linked
 * projects and tasks, failed and waiting sends, last check, nearest token expiry — no tokens or task names; plus
 * Simulator practice-tracker totals) · Defaults (backup check minutes, token reminder days, tries before a send fails,
 * items read per check) · Audit details. Every change asks for a reason and is audited (SQL v293). Field help
 * (rule 23), unsaved-changes guard.
 */
import { useEffect, useMemo, useState } from 'react'
import {
  TRACKER_CHECK_MINUTES,
  TRACKER_NUMBER_FIELDS,
  fetchTrackerDefaults,
  fetchTrackerHealth,
  setTrackerDefaults,
  trackerHealthState,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateTrackerDefaults,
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
const toForm = (d = {}) => ({
  check_minutes: d.check_minutes === undefined || d.check_minutes === null ? '15' : String(d.check_minutes),
  pat_reminder_days: Array.isArray(d.pat_reminder_days) ? d.pat_reminder_days.join(', ') : '',
  max_tries: d.max_tries === undefined || d.max_tries === null ? '' : String(d.max_tries),
  items_per_check: d.items_per_check === undefined || d.items_per_check === null ? '' : String(d.items_per_check),
})

export default function TrackerSyncPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.tracker_sync.edit')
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
    Promise.all([fetchTrackerDefaults(), fetchTrackerHealth()]).then(([d, h]) => {
      if (cancelled) return
      setError(d.error || h.error)
      if (d.data) applyDefaults(d.data)
      setHealth(h.data || null)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const isDirty = useMemo(() => canEdit && JSON.stringify(form) !== JSON.stringify(base), [canEdit, form, base])
  useUnsavedChangesGuard(isDirty, 'You have unsaved Tracker Sync changes.')

  const saveDefaults = () => {
    const problem = validateTrackerDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the tracker sync defaults?',
      message: 'They apply to every organisation from the next backup check, send and reminder run.',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setTrackerDefaults(form, reason)
        if (err) { showError(err); return }
        if (data) applyDefaults(data)
        showSuccess('Tracker sync defaults saved.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading tracker sync..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Tracker sync not available" description={error || 'Run monorepo SQL v1760–v1761 and Admin SQL v293.'} />
      </div>
    )
  }

  const orgs = health?.organisations || []
  const q = query.trim().toLowerCase()
  const shown = q ? orgs.filter((o) => [o.account_name, trackerHealthState(o).label].some((v) => String(v || '').toLowerCase().includes(q))) : orgs
  const sim = health?.simulator || {}
  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }))

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Tracker Sync</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          Organisations linking project plans to Jira or Azure DevOps, and how often trackers are checked. Tokens and task names are not shown here.
        </p>
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'health' && (
        <div className="space-y-4">
          <p className="text-sm text-gray-600 dark:text-gray-400">
            {orgs.length} organisation{orgs.length === 1 ? '' : 's'} with a tracker · Simulator: {sim.learners ?? 0} learners, {sim.projects ?? 0} practice projects, {sim.linked_tasks ?? 0} linked tasks
          </p>
          <label data-help="exempt" htmlFor="ts-search" className="sr-only">Search organisations</label>
          <input id="ts-search" className={`${INPUT} max-w-sm`} placeholder="Search by organisation or state…" value={query} onChange={(e) => setQuery(e.target.value)} />
          {!shown.length ? (
            <EmptyState title="No tracker connections" description={q ? 'No organisation matches the search.' : 'No organisation has connected a tracker yet.'} />
          ) : (
            <AdminTable
              rows={shown.map((o) => ({ ...o, id: o.account_id, state: trackerHealthState(o).label }))}
              pageSize={25}
              columns={[
                { key: 'account_name', label: 'Organisation', render: (o) => <span className="font-medium">{o.account_name}</span> },
                { key: 'state', label: 'State', render: (o) => { const s = trackerHealthState(o); return <AdminBadge variant={s.variant} label={s.label} /> } },
                { key: 'connections', label: 'Trackers', render: (o) => [o.jira_cloud && `Jira ${o.jira_cloud}`, o.azure_devops && `Azure DevOps ${o.azure_devops}`].filter(Boolean).join(' · ') || '—' },
                { key: 'projects', label: 'Projects' },
                { key: 'linked_tasks', label: 'Linked tasks' },
                { key: 'failed', label: 'Failed' },
                { key: 'waiting', label: 'Waiting' },
                { key: 'last_success_at', label: 'Last success', render: (o) => when(o.last_success_at) },
                { key: 'next_token_expiry', label: 'Token expires', render: (o) => o.next_token_expiry || '—' },
              ]}
            />
          )}
        </div>
      )}

      {tab === 'defaults' && (
        <div className={PANEL}>
          <div className="grid gap-4 sm:grid-cols-2">
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.tracker_settings.check_minutes" htmlFor="tsd-check" className={LABEL}>Backup check every (minutes) *</AdminFieldLabelWithHelp>
              <select id="tsd-check" value={form.check_minutes} onChange={set('check_minutes')} disabled={!canEdit} className={`mt-1 ${INPUT}`}>
                {TRACKER_CHECK_MINUTES.map((m) => <option key={m} value={String(m)}>{m} minutes</option>)}
              </select>
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.tracker_settings.pat_reminder_days" htmlFor="tsd-days" className={LABEL}>Token reminder days *</AdminFieldLabelWithHelp>
              <input id="tsd-days" value={form.pat_reminder_days} onChange={set('pat_reminder_days')} disabled={!canEdit} className={`mt-1 ${INPUT}`} />
            </div>
            {TRACKER_NUMBER_FIELDS.map((f) => (
              <div key={f.key}>
                <AdminFieldLabelWithHelp helpKey={`admin.tracker_settings.${f.key}`} htmlFor={`tsd-${f.key}`} className={LABEL}>{f.label} *</AdminFieldLabelWithHelp>
                <input id={`tsd-${f.key}`} type="number" min={f.min} max={f.max} step={1} value={form[f.key]} onChange={set(f.key)} disabled={!canEdit} className={`mt-1 ${INPUT}`} />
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
        <AuditDetailsPanel description="When the tracker sync defaults were last changed. Every change is also in the admin audit log.">
          <AuditCard title="Identity" description="What this record is.">
            <AuditField label="Record" value="Tracker sync system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="App" value="Platform and Project Planner (the Simulator practice tracker needs no checks)" />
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
