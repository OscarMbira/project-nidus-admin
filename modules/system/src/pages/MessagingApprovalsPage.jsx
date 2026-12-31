/**
 * v288 (monorepo v1370) — System › Messaging & Approvals ("Approvals and updates on the move").
 * Tabs: Defaults (system reminder working days) · Provider (sender ids, WhatsApp template ids, test mode — secrets
 * stay as Edge Function secrets) · Usage & top-ups (WhatsApp / SMS counts per organisation, top up this month) ·
 * Audit details. Every change asks for a reason and is audited (SQL v288). Admin never sees phone numbers,
 * message text or the records being approved. Field help (rule 23), unsaved-changes guard.
 */
import { useEffect, useMemo, useState } from 'react'
import {
  MESSAGING_PROVIDER_FIELDS,
  fetchMessagingOverview,
  fetchMessagingUsage,
  setMessagingDefaults,
  setMessagingProvider,
  topUpMessaging,
  useCurrentAdmin,
  useUnsavedChangesGuard,
  validateMessagingProvider,
  validateReminderDays,
  validateTopUp,
} from '@nidus-admin/shared'
import {
  AdminFieldLabelWithHelp,
  AdminTable,
  AuditCard,
  AuditDetailsPanel,
  AuditField,
  AuditTimestampPair,
  DetailAuditTabList,
  EmptyState,
  LoadingState,
  SearchBar,
  SelectField,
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
  { value: 'provider', label: 'Provider' },
  { value: 'usage', label: 'Usage & top-ups' },
  { value: 'audit', label: 'Audit details' },
]

const providerForm = (p = {}) => ({
  test_mode: p.test_mode !== false,
  ...Object.fromEntries(MESSAGING_PROVIDER_FIELDS.map((f) => [f.key, p[f.key] || ''])),
})
const num = (v) => (v === null || v === undefined ? '—' : String(v))
const byName = (a, b) => String(a.account_name || '').localeCompare(String(b.account_name || ''), undefined, { sensitivity: 'base' })

export default function MessagingApprovalsPage() {
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.mobile_approvals.edit')
  const { confirm, modal } = useConfirmAction()
  const { showSuccess, showError } = useToast()
  const [tab, setTab] = useState('defaults')
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [record, setRecord] = useState(null)
  const [days, setDays] = useState('')
  const [daysBase, setDaysBase] = useState('')
  const [provider, setProvider] = useState(null)
  const [providerBase, setProviderBase] = useState(null)
  const [usage, setUsage] = useState(null)
  const [usageError, setUsageError] = useState(null)
  const [search, setSearch] = useState('')
  const [topAccount, setTopAccount] = useState('')
  const [topAmount, setTopAmount] = useState('')

  const apply = (data) => {
    setRecord(data)
    const d = String(data?.defaults?.reminder_working_days ?? '')
    setDays(d); setDaysBase(d)
    const p = providerForm(data?.provider)
    setProvider(p); setProviderBase(p)
  }

  const loadUsage = () => fetchMessagingUsage().then(({ data, error: e }) => { setUsage(data); setUsageError(e) })

  useEffect(() => {
    let cancelled = false
    // Independent reads: fire together (rule 66).
    Promise.all([fetchMessagingOverview(), fetchMessagingUsage()]).then(([o, u]) => {
      if (cancelled) return
      setError(o.error)
      if (o.data) apply(o.data)
      setUsage(u.data); setUsageError(u.error)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const isDirty = useMemo(
    () => canEdit && (days !== daysBase || JSON.stringify(provider) !== JSON.stringify(providerBase) || topAmount !== ''),
    [canEdit, days, daysBase, provider, providerBase, topAmount],
  )
  useUnsavedChangesGuard(isDirty, 'You have unsaved Messaging & Approvals changes.')

  const saveDefaults = () => {
    const problem = validateReminderDays(days)
    if (problem) { showError(problem); return }
    confirm({
      title: 'Save the reminder default?',
      message: 'Organisations without their own value use it from the next daily reminder run.',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setMessagingDefaults(days, reason)
        if (err) { showError(err); return }
        if (data) apply(data)
        showSuccess('Reminder default saved.')
      },
    })
  }

  const saveProvider = () => {
    const problem = validateMessagingProvider(provider)
    if (problem) { showError(problem); return }
    confirm({
      title: provider.test_mode ? 'Save the provider settings?' : 'Save and send real messages?',
      message: provider.test_mode
        ? 'Test mode stays on: messages are recorded but nothing is sent.'
        : 'Test mode is off: WhatsApp and SMS messages will be sent to people who switched them on. Check the Edge Function secrets are set first.',
      confirmLabel: 'Save', requireReason: true, reasonLabel: 'Reason for the change (required)',
      onConfirm: async (reason) => {
        const { data, error: err } = await setMessagingProvider(provider, reason)
        if (err) { showError(err); return }
        if (data) apply(data)
        showSuccess('Provider settings saved.')
      },
    })
  }

  const orgs = useMemo(() => [...(usage?.organisations || [])].sort(byName), [usage])
  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase()
    return q ? orgs.filter((o) => String(o.account_name || '').toLowerCase().includes(q)) : orgs
  }, [orgs, search])

  const topUp = () => {
    const problem = validateTopUp(topAccount, topAmount)
    if (problem) { showError(problem); return }
    const org = orgs.find((o) => o.account_id === topAccount)
    confirm({
      title: `Add ${topAmount} messages?`,
      message: `${org?.account_name || 'The organisation'} gets ${topAmount} more WhatsApp or SMS messages for this month only.`,
      confirmLabel: 'Add messages', requireReason: true, reasonLabel: 'Reason for the top-up (required)',
      onConfirm: async (reason) => {
        const { error: err } = await topUpMessaging(topAccount, topAmount, reason)
        if (err) { showError(err); return }
        setTopAmount('')
        await loadUsage()
        showSuccess('Messages added.')
      },
    })
  }

  if (loading) return <LoadingState message="Loading messaging settings..." />
  if (!record) {
    return (
      <div className="p-4 md:p-6">
        <EmptyState title="Messaging settings not available" description={error || 'Run monorepo SQL v1717–v1720 and Admin SQL v288.'} />
      </div>
    )
  }

  const disabled = !canEdit
  const setP = (key) => (e) => setProvider((p) => ({ ...p, [key]: e.target.type === 'checkbox' ? e.target.checked : e.target.value }))

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Messaging &amp; Approvals</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          Approval alerts by phone notification, WhatsApp, SMS and email. Each organisation's PMO admin switches WhatsApp and SMS on; each person chooses their own channels.
        </p>
      </div>

      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'defaults' && (
        <div className={PANEL}>
          <div className="sm:w-64">
            <AdminFieldLabelWithHelp helpKey="admin.mobile_approvals_settings.reminder_working_days" htmlFor="ma-days" className={LABEL}>Remind after (working days) *</AdminFieldLabelWithHelp>
            <input id="ma-days" type="number" min={1} max={20} step={1} value={days} onChange={(e) => setDays(e.target.value)} disabled={disabled} className={`mt-1 ${INPUT}`} />
          </div>
          <p className="text-xs text-gray-500 dark:text-gray-400">
            In use: {record.organisation_overrides ?? 0} organisation(s) have their own settings; {record.organisations_messaging_on ?? 0} have WhatsApp and SMS on.
          </p>
          {canEdit && (
            <div className="flex gap-2">
              <button type="button" className={BTN2} disabled={days === daysBase} onClick={() => setDays(daysBase)}>Cancel</button>
              <button type="button" className={BTN} disabled={days === daysBase} onClick={saveDefaults}>Save changes</button>
            </div>
          )}
        </div>
      )}

      {tab === 'provider' && provider && (
        <div className={PANEL}>
          <p className="text-sm text-gray-600 dark:text-gray-400">
            Provider: Twilio. The account id and token are Edge Function secrets (TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN) and are never stored here.
          </p>
          <div className="flex items-center gap-2 text-sm text-gray-800 dark:text-gray-200">
            <input id="ma-test" type="checkbox" checked={provider.test_mode} onChange={setP('test_mode')} disabled={disabled} className="h-4 w-4" />
            <AdminFieldLabelWithHelp helpKey="admin.mobile_approvals_provider.test_mode" htmlFor="ma-test" className="text-sm font-medium text-gray-700 dark:text-gray-300">Test mode (nothing is sent)</AdminFieldLabelWithHelp>
          </div>
          <div className="grid gap-4 sm:grid-cols-2">
            {MESSAGING_PROVIDER_FIELDS.map((f) => (
              <div key={f.key}>
                <AdminFieldLabelWithHelp helpKey={`admin.mobile_approvals_provider.${f.key}`} htmlFor={`ma-${f.key}`} className={LABEL}>{f.label}</AdminFieldLabelWithHelp>
                <input id={`ma-${f.key}`} type="text" value={provider[f.key]} onChange={setP(f.key)} disabled={disabled} className={`mt-1 ${INPUT}`} />
              </div>
            ))}
          </div>
          {canEdit && (
            <div className="flex gap-2">
              <button type="button" className={BTN2} disabled={JSON.stringify(provider) === JSON.stringify(providerBase)} onClick={() => setProvider(providerBase)}>Cancel</button>
              <button type="button" className={BTN} disabled={JSON.stringify(provider) === JSON.stringify(providerBase)} onClick={saveProvider}>Save changes</button>
            </div>
          )}
        </div>
      )}

      {tab === 'usage' && (
        <div className="space-y-4">
          {usageError && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{usageError}</div>}
          {canEdit && (
            <div className={PANEL}>
              <h2 className="text-base font-semibold text-gray-900 dark:text-gray-100">Top up this month</h2>
              <div className="grid gap-4 sm:grid-cols-3 sm:items-end">
                <div className="sm:col-span-2">
                  <AdminFieldLabelWithHelp helpKey="admin.mobile_approvals_ledger.account_id" htmlFor="ma-top-account" className={LABEL} listOptions={false}>Organisation *</AdminFieldLabelWithHelp>
                  <SelectField
                    id="ma-top-account"
                    value={topAccount}
                    onChange={(v) => setTopAccount(typeof v === 'string' ? v : v?.target?.value || '')}
                    placeholder="Choose an organisation"
                    options={orgs.map((o) => ({ value: o.account_id, label: o.account_name || o.account_id }))}
                    forceSearchable
                  />
                </div>
                <div>
                  <AdminFieldLabelWithHelp helpKey="admin.mobile_approvals_ledger.delta" htmlFor="ma-top-amount" className={LABEL}>Messages to add *</AdminFieldLabelWithHelp>
                  <input id="ma-top-amount" type="number" min={1} max={100000} step={1} value={topAmount} onChange={(e) => setTopAmount(e.target.value)} className={`mt-1 ${INPUT}`} />
                </div>
              </div>
              <button type="button" className={BTN} onClick={topUp} disabled={!topAccount || !topAmount}>Add messages</button>
            </div>
          )}
          <p className="text-sm text-gray-600 dark:text-gray-400">
            {usage?.month ? `Month starting ${usage.month}. ` : ''}Organisations with WhatsApp and SMS on, or with messages this month. Counts only — no numbers or message text.
          </p>
          <SearchBar value={search} onChange={(v) => setSearch(typeof v === 'string' ? v : v?.target?.value || '')} placeholder="Search organisations" />
          {filtered.length === 0 ? (
            <EmptyState title="No usage yet" description="No organisation has switched WhatsApp and SMS on or sent a message this month." />
          ) : (
            <AdminTable
              rows={filtered}
              idKey="account_id"
              columns={[
                { key: 'account_name', label: 'Organisation' },
                { key: 'messaging_enabled', label: 'WhatsApp / SMS', render: (r) => (r.messaging_enabled ? 'On' : 'Off') },
                { key: 'monthly', label: 'Plan allowance', render: (r) => num(r.monthly) },
                { key: 'topups', label: 'Top-ups' },
                { key: 'used', label: 'Used' },
                { key: 'left', label: 'Left', render: (r) => num(r.left) },
                { key: 'whatsapp', label: 'WhatsApp' },
                { key: 'sms', label: 'SMS' },
                { key: 'delivered', label: 'Delivered' },
                { key: 'failed', label: 'Failed' },
              ]}
            />
          )}
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When these settings were added and last changed. Every change and top-up is also in the admin audit log.">
          <AuditCard title="Identity" description="What this record is.">
            <AuditField label="Record" value="Messaging & Approvals system settings" />
          </AuditCard>
          <AuditCard title="Classification" description="Where it applies.">
            <AuditField label="Apps" value="Platform (WhatsApp / SMS); Simulator shows a practice phone preview only" />
            <AuditField label="Provider" value={record.provider?.provider || 'twilio'} />
            <AuditField label="Test mode" value={record.provider?.test_mode === false ? 'Off' : 'On'} />
          </AuditCard>
          <AuditCard title="Record history" description="Creation and the last change.">
            <AuditTimestampPair dateLabel="Defaults added at" value={record.defaults?.created_at} />
            <AuditTimestampPair dateLabel="Defaults last updated" value={record.defaults?.updated_at} />
            <AuditField label="Defaults last updated by" value={record.defaults?.updated_by_name || null} />
            <AuditTimestampPair dateLabel="Provider last updated" value={record.provider?.updated_at} />
            <AuditField label="Provider last updated by" value={record.provider?.updated_by_name || null} />
          </AuditCard>
        </AuditDetailsPanel>
      )}

      {modal}
    </div>
  )
}
