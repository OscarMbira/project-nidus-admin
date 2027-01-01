/**
 * v291 (monorepo v1373) — System › Training Teams (Simulator for training buyers, T11).
 * Tabs: Teams (every Simulator training team: owner email, status, seats, paid-until date, payments; a support fix
 * extends the paid-until date or adds free seats) · Defaults (minimum seats, reminders, read-only period, history,
 * competency level thresholds, score fallback) · Audit details. Every change asks for a reason and is audited
 * (SQL v291). Learner names, cohorts and results are never shown here. Field help (rule 23), unsaved-changes guard.
 */
import { useEffect, useMemo, useState } from 'react'
import {
  TRAINING_DEFAULT_FIELDS,
  TRAINING_TEAM_STATUS,
  adjustTrainingTeam,
  fetchTrainingDefaults,
  fetchTrainingTeams,
  setTrainingDefaults,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateTeamAdjust,
  validateTrainingDefaults,
} from '@nidus-admin/shared'
import {
  AdminBadge,
  AdminDateInput,
  AdminFieldLabelWithHelp,
  AdminIconActionButton,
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
  { value: 'teams', label: 'Teams' },
  { value: 'defaults', label: 'Defaults' },
  { value: 'audit', label: 'Audit details' },
]
const day = (v) => (v ? String(v).slice(0, 10) : '—')

const toForm = (d = {}) => ({
  ...Object.fromEntries(TRAINING_DEFAULT_FIELDS.map((f) => [f.key, d[f.key] === undefined || d[f.key] === null ? '' : String(d[f.key])])),
  renewal_remind_days: Array.isArray(d.renewal_remind_days) ? d.renewal_remind_days.join(', ') : '',
})

export default function TrainingTeamsPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.training_teams.edit')
  const { confirm, modal } = useConfirmAction()
  const { showSuccess, showError } = useToast()
  const [tab, setTab] = useState('teams')
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [record, setRecord] = useState(null)
  const [teams, setTeams] = useState([])
  const [form, setForm] = useState(null)
  const [base, setBase] = useState(null)
  const [query, setQuery] = useState('')
  const [adjusting, setAdjusting] = useState(null)
  const [adjust, setAdjust] = useState({ extendTo: '', addSeats: '' })

  const applyDefaults = (data) => {
    setRecord(data)
    const f = toForm(data?.defaults || {})
    setForm(f); setBase(f)
  }

  const loadTeams = async () => {
    const { data, error: e } = await fetchTrainingTeams()
    if (e) setError(e)
    setTeams(Array.isArray(data) ? data : [])
  }

  useEffect(() => {
    let cancelled = false
    Promise.all([fetchTrainingDefaults(), fetchTrainingTeams()]).then(([d, t]) => {
      if (cancelled) return
      setError(d.error || t.error)
      if (d.data) applyDefaults(d.data)
      setTeams(Array.isArray(t.data) ? t.data : [])
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const isDirty = useMemo(
    () => canEdit && (JSON.stringify(form) !== JSON.stringify(base) || Boolean(adjusting)),
    [canEdit, form, base, adjusting],
  )
  useUnsavedChangesGuard(isDirty, 'You have unsaved Training Teams changes.')

  const saveDefaults = () => {
    const problem = validateTrainingDefaults(form)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the training defaults?',
      message: 'New teams, reminders and certificate checks use them from the next run.',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setTrainingDefaults(form, reason)
        if (err) { showError(err); return }
        if (data) applyDefaults(data)
        showSuccess('Training defaults saved.')
      },
    })
  }

  const saveAdjust = (team) => {
    const problem = validateTeamAdjust(adjust, team)
    if (problem) { showError(problem); return }
    confirm({
      title: `Change ${team.name}?`,
      message: 'Nothing is charged. The change shows in the team owner\'s payment history as "Adjusted by support".',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { error: err } = await adjustTrainingTeam(team.id, adjust, reason)
        if (err) { showError(err); return }
        setAdjusting(null)
        setAdjust({ extendTo: '', addSeats: '' })
        await loadTeams()
        showSuccess(`${team.name} updated.`)
      },
    })
  }

  if (loading) return <LoadingState message="Loading training teams..." />
  if (!record || !form) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Training teams not available" description={error || 'Run monorepo SQL v1741–v1742 and Admin SQL v291.'} />
      </div>
    )
  }

  const q = query.trim().toLowerCase()
  const shown = q ? teams.filter((t) => [t.name, t.owner_email, TRAINING_TEAM_STATUS[t.status]].some((v) => String(v || '').toLowerCase().includes(q))) : teams
  const team = teams.find((t) => t.id === adjusting)
  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }))

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Training Teams</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          Simulator training teams bought by trainers and employers: seats, paid-until dates and payments, and the rules for reminders, read-only periods and competency levels. Learner details are not shown here.
        </p>
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'teams' && (
        <div className="space-y-4">
          <p className="text-sm text-gray-600 dark:text-gray-400">
            Active {record.teams?.active ?? 0} · Read-only {record.teams?.grace ?? 0} · Ended {record.teams?.ended ?? 0}
          </p>
          <label data-help="exempt" htmlFor="tt-search" className="sr-only">Search teams</label>
          <input id="tt-search" className={`${INPUT} max-w-sm`} placeholder="Search by team, owner email or status…" value={query} onChange={(e) => setQuery(e.target.value)} />

          {team && (
            <div className={PANEL}>
              <h2 className="text-base font-semibold text-gray-900 dark:text-gray-100">Support fix: {team.name}</h2>
              <p className="text-sm text-gray-600 dark:text-gray-400">Paid until {day(team.expires_at)} · {team.seat_limit} seats ({team.seats_used} used)</p>
              <div className="grid gap-4 sm:grid-cols-2">
                <div>
                  <AdminFieldLabelWithHelp helpKey="admin.training_teams.extend_to" htmlFor="tt-extend" className={LABEL}>New paid-until date</AdminFieldLabelWithHelp>
                  <AdminDateInput id="tt-extend" eventStyle className={`mt-1 ${INPUT}`} value={adjust.extendTo} onChange={(e) => setAdjust((a) => ({ ...a, extendTo: e.target.value }))} />
                </div>
                <div>
                  <AdminFieldLabelWithHelp helpKey="admin.training_teams.add_seats" htmlFor="tt-seats" className={LABEL}>Seats to add</AdminFieldLabelWithHelp>
                  <input id="tt-seats" type="number" min={0} max={1000} step={1} className={`mt-1 ${INPUT}`} value={adjust.addSeats} onChange={(e) => setAdjust((a) => ({ ...a, addSeats: e.target.value }))} />
                </div>
              </div>
              <div className="flex gap-2">
                <button type="button" className={BTN2} onClick={() => { setAdjusting(null); setAdjust({ extendTo: '', addSeats: '' }) }}>Cancel</button>
                <button type="button" className={BTN} onClick={() => saveAdjust(team)}>Save change</button>
              </div>
              <div>
                <h3 className="text-sm font-semibold text-gray-900 dark:text-gray-100">Payments</h3>
                {(team.payments || []).length ? (
                  <ul className="mt-1 space-y-1 text-sm text-gray-700 dark:text-gray-300">
                    {team.payments.map((p, i) => (
                      <li key={`${p.reference}-${i}`}>{day(p.created_at)} · {p.action.replace(/_/g, ' ')} · {p.seats} seats · {p.currency} {Number(p.amount || 0).toFixed(2)}{p.note ? ` · ${p.note}` : ''}</li>
                    ))}
                  </ul>
                ) : <p className="text-sm text-gray-500 dark:text-gray-400">No payments yet.</p>}
              </div>
            </div>
          )}

          {!shown.length ? (
            <EmptyState title="No training teams" description={q ? 'No team matches the search.' : 'No one has bought a training team yet.'} />
          ) : (
            <AdminTable
              rows={shown}
              pageSize={25}
              columns={[
                { key: 'name', label: 'Team', render: (t) => <span className="font-medium">{t.name}</span> },
                { key: 'owner_email', label: 'Owner' },
                { key: 'status', label: 'Status', render: (t) => <AdminBadge variant={t.status === 'active' ? 'active' : t.status === 'grace' ? 'pending' : 'archived'} label={TRAINING_TEAM_STATUS[t.status] || t.status} /> },
                { key: 'seats_used', label: 'Seats', render: (t) => `${t.seats_used} / ${t.seat_limit}` },
                { key: 'cohorts', label: 'Cohorts' },
                { key: 'billing_cycle', label: 'Pays', render: (t) => (t.billing_cycle === 'yearly' ? 'Yearly' : 'Monthly') },
                { key: 'expires_at', label: 'Paid until', render: (t) => day(t.expires_at) },
                {
                  key: 'actions', label: 'Actions', sortable: false,
                  render: (t) => canEdit && <AdminIconActionButton variant="edit" label={`Support fix for ${t.name}`} onClick={() => { setAdjusting(t.id); setAdjust({ extendTo: '', addSeats: '' }) }} />,
                },
              ]}
            />
          )}
        </div>
      )}

      {tab === 'defaults' && (
        <div className={PANEL}>
          <div className="grid gap-4 sm:grid-cols-2">
            {TRAINING_DEFAULT_FIELDS.map((f) => (
              <div key={f.key}>
                <AdminFieldLabelWithHelp helpKey={`admin.training_settings.${f.key}`} htmlFor={`ttd-${f.key}`} className={LABEL}>{f.label} *</AdminFieldLabelWithHelp>
                <input id={`ttd-${f.key}`} type="number" min={f.min} max={f.max} step={f.step} value={form[f.key]} onChange={set(f.key)} disabled={!canEdit} className={`mt-1 ${INPUT}`} />
              </div>
            ))}
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.training_settings.renewal_remind_days" htmlFor="ttd-renewal" className={LABEL}>Renewal reminders (days before) *</AdminFieldLabelWithHelp>
              <input id="ttd-renewal" value={form.renewal_remind_days} onChange={set('renewal_remind_days')} disabled={!canEdit} className={`mt-1 ${INPUT}`} />
            </div>
          </div>
          {canEdit && (
            <div className="flex gap-2">
              <button type="button" className={BTN2} disabled={JSON.stringify(form) === JSON.stringify(base)} onClick={() => setForm(base)}>Cancel</button>
              <button type="button" className={BTN} disabled={JSON.stringify(form) === JSON.stringify(base)} onClick={saveDefaults}>Save changes</button>
            </div>
          )}
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When the training defaults were last changed. Every change, and every team fix, is also in the admin audit log.">
          <AuditCard title="Identity" description="What this record is.">
            <AuditField label="Record" value="Simulator training team system defaults" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="App" value="Simulator" />
            <AuditField label="Teams" value={String(teams.length)} />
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
