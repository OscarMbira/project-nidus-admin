/**
 * v280 (monorepo v1363 Step 0) — one add-on module (routed page /system/modules/:code):
 *   * switch the module on / off (its admin.feature_flags 'module.<code>' flag)
 *   * Plans: which plans include it and their monthly allowance (D7)
 *   * Early access: organisations given the module early, or switched off for it
 *   * Audit details (Admin rule 16.1)
 * Every change asks for a reason and is audited (SQL v280; permission system.modules.edit).
 */
import { useCallback, useEffect, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { ArrowLeft } from 'lucide-react'
import {
  fetchModuleAccessDetail,
  isValidModuleAllowance,
  moduleAppsLabel,
  removeModuleOverride,
  searchOrganisationsForModule,
  setModuleFlag,
  setModuleOverride,
  setModulePlanSetting,
  useCurrentAdmin,
  MODULE_APP_LABELS,
} from '@nidus-admin/shared'
import {
  AdminBadge,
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

const TABS = [
  { value: 'plans', label: 'Plans' },
  { value: 'overrides', label: 'Early access' },
  { value: 'audit', label: 'Audit details' },
]

const INPUT_CLASS =
  'w-full rounded border border-gray-300 bg-white px-3 py-2 text-sm text-gray-900 dark:border-gray-700 dark:bg-gray-900 dark:text-gray-100'
const ALLOWANCE_HINT = 'Whole number from 0 to 1,000,000. Leave blank for no limit.'

function OverrideForm({ moduleCode, onCancel, onSaved }) {
  const { showError } = useToast()
  const [search, setSearch] = useState('')
  const [results, setResults] = useState([])
  const [account, setAccount] = useState(null)
  const [enabled, setEnabled] = useState(true)
  const [reason, setReason] = useState('')
  const [saving, setSaving] = useState(false)

  useEffect(() => {
    let cancelled = false
    const timer = setTimeout(async () => {
      const { data, error } = await searchOrganisationsForModule(search)
      if (cancelled) return
      if (error) showError(error)
      setResults(data)
    }, 250)
    return () => { cancelled = true; clearTimeout(timer) }
  }, [search, showError])

  const canSave = !!account && reason.trim() !== '' && !saving
  const save = async () => {
    if (!canSave) return
    setSaving(true)
    const { error } = await setModuleOverride(moduleCode, account.id, enabled, reason.trim())
    setSaving(false)
    if (error) { showError(error); return }
    onSaved(`${account.account_name} ${enabled ? 'now has early access' : 'is now switched off for this module'}.`)
  }

  return (
    <div className="space-y-4 rounded-lg border border-gray-200 bg-white p-4 dark:border-gray-700 dark:bg-gray-900">
      <h2 className="text-lg font-semibold text-gray-900 dark:text-gray-100">Add organisation</h2>
      <div className="space-y-2">
        <AdminFieldLabelWithHelp helpKey="admin.module_access.account_id" htmlFor="module-org-search" listOptions={false}
          className="block text-sm font-medium text-gray-700 dark:text-gray-300">Organisation *</AdminFieldLabelWithHelp>
        <input id="module-org-search" type="text" value={search} placeholder="Search organisations by name or code…"
          onChange={(e) => { setSearch(e.target.value); setAccount(null) }} className={INPUT_CLASS} />
        <ul className="max-h-48 divide-y divide-gray-200 overflow-y-auto rounded border border-gray-200 dark:divide-gray-700 dark:border-gray-700">
          {results.length === 0 ? (
            <li className="px-3 py-2 text-sm text-gray-500 dark:text-gray-400">No organisations found.</li>
          ) : results.map((r) => (
            <li key={r.id}>
              <button type="button" onClick={() => setAccount(r)}
                className={`w-full px-3 py-2 text-left text-sm ${account?.id === r.id
                  ? 'bg-blue-50 text-blue-800 dark:bg-blue-900/30 dark:text-blue-200'
                  : 'text-gray-800 hover:bg-gray-50 dark:text-gray-200 dark:hover:bg-gray-800'}`}>
                {r.account_name}{r.account_code ? <span className="ml-2 font-mono text-xs text-gray-500 dark:text-gray-400">{r.account_code}</span> : null}
              </button>
            </li>
          ))}
        </ul>
      </div>
      <fieldset>
        <legend>
          <AdminFieldLabelWithHelp helpKey="admin.module_access.override_enabled" as="span" className="block text-sm font-medium text-gray-700 dark:text-gray-300">
            Access for this organisation *
          </AdminFieldLabelWithHelp>
        </legend>
        <div className="mt-2 flex flex-col gap-2 text-sm text-gray-800 dark:text-gray-200 sm:flex-row sm:gap-6">
          <label data-help="exempt" className="flex items-center gap-2"><input type="radio" name="module-override" checked={enabled} onChange={() => setEnabled(true)} /> On (early access)</label>
          <label data-help="exempt" className="flex items-center gap-2"><input type="radio" name="module-override" checked={!enabled} onChange={() => setEnabled(false)} /> Off (hide from them)</label>
        </div>
      </fieldset>
      <div>
        <AdminFieldLabelWithHelp helpKey="admin.audit_reasons.reason" htmlFor="module-override-reason"
          className="block text-sm font-medium text-gray-700 dark:text-gray-300">Reason (required)</AdminFieldLabelWithHelp>
        <textarea id="module-override-reason" rows={2} value={reason} onChange={(e) => setReason(e.target.value)} className={INPUT_CLASS} />
      </div>
      <div className="flex gap-2">
        <button type="button" onClick={save} disabled={!canSave}
          className="rounded bg-blue-600 px-4 py-2 text-sm font-medium text-white hover:bg-blue-700 disabled:opacity-50">
          {saving ? 'Saving…' : 'Save'}
        </button>
        <button type="button" onClick={onCancel}
          className="rounded border border-gray-300 px-4 py-2 text-sm text-gray-700 hover:bg-gray-50 dark:border-gray-600 dark:text-gray-200 dark:hover:bg-gray-800">
          Cancel
        </button>
      </div>
    </div>
  )
}

export default function ModuleDetailPage() {
  const { code } = useParams()
  const navigate = useNavigate()
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.modules.edit')
  const { confirm, modal } = useConfirmAction()
  const { showSuccess, showError } = useToast()
  const [mod, setMod] = useState(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [tab, setTab] = useState('plans')
  const [editingPlan, setEditingPlan] = useState(null) // { plan_key, included, allowance }
  const [addingOverride, setAddingOverride] = useState(false)

  const load = useCallback(async () => {
    const { data, error: e } = await fetchModuleAccessDetail(code)
    setMod(data)
    setError(e)
    setLoading(false)
  }, [code])
  useEffect(() => { load() }, [load])

  const backButton = (
    <button type="button" onClick={() => navigate(-1)}
      className="mb-4 flex items-center gap-2 text-gray-600 hover:text-gray-900 dark:text-gray-400 dark:hover:text-white">
      <ArrowLeft className="h-4 w-4" />
      Back to Modules
    </button>
  )

  if (loading) return <LoadingState message="Loading module..." />
  if (!mod) {
    return (
      <div className="p-4 md:p-6">
        {backButton}
        <EmptyState title="Module not found" description={error || 'This module is not in the catalogue.'} />
      </div>
    )
  }

  const toggleFlag = () => {
    const next = !mod.flag_enabled
    confirm({
      title: `Switch "${mod.label}" ${next ? 'on' : 'off'}?`,
      message: next
        ? 'Every organisation whose plan includes this module will see it at their next page load.'
        : 'Only organisations with early access will keep it. Data already recorded is kept.',
      confirmLabel: next ? 'Switch on' : 'Switch off',
      danger: !next,
      requireReason: true,
      onConfirm: async (reason) => {
        const { error: e } = await setModuleFlag(mod.module_code, next, reason)
        if (e) { showError(e); return }
        showSuccess(`"${mod.label}" is now switched ${next ? 'on' : 'off'}.`)
        await load()
      },
    })
  }

  const savePlan = () => {
    const p = editingPlan
    if (!isValidModuleAllowance(p.allowance)) { showError(ALLOWANCE_HINT); return }
    confirm({
      title: `Save ${p.label}?`,
      message: `${p.included ? 'Included' : 'Not included'}${p.included && String(p.allowance).trim() !== '' ? `, ${p.allowance} a month` : ''}.`,
      confirmLabel: 'Save',
      requireReason: true,
      onConfirm: async (reason) => {
        const { error: e } = await setModulePlanSetting(mod.module_code, p.plan_key, p.included, p.allowance, reason)
        if (e) { showError(e); return }
        showSuccess(`${p.label} updated.`)
        setEditingPlan(null)
        await load()
      },
    })
  }

  const removeOverride = (row) => {
    confirm({
      title: `Remove the setting for "${row.account_name}"?`,
      message: 'The organisation goes back to the module switch and its plan.',
      confirmLabel: 'Remove',
      danger: true,
      requireReason: true,
      onConfirm: async (reason) => {
        const { error: e } = await removeModuleOverride(mod.module_code, row.account_id, reason)
        if (e) { showError(e); return }
        showSuccess(`"${row.account_name}" now follows the module switch and its plan.`)
        await load()
      },
    })
  }

  const plans = mod.plans || []
  const overrides = [...(mod.overrides || [])].sort((a, b) =>
    String(a.account_name).localeCompare(String(b.account_name), undefined, { sensitivity: 'base' }))

  return (
    <div className="space-y-6 p-4 md:p-6">
      {backButton}
      <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
        <div>
          <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">{mod.label}</h1>
          <p className="text-sm text-gray-600 dark:text-gray-400">{mod.description}</p>
          <p className="mt-1 text-xs text-gray-500 dark:text-gray-400">Offered in: {moduleAppsLabel(mod.apps)}</p>
        </div>
        <div className="flex items-center gap-3">
          <AdminFieldLabelWithHelp helpKey="admin.module_access.flag_enabled" as="span" className="text-sm font-medium text-gray-700 dark:text-gray-300">
            Module switched on
          </AdminFieldLabelWithHelp>
          <AdminBadge label={mod.flag_enabled ? 'On' : 'Off'} variant={mod.flag_enabled ? 'active' : 'suspended'} />
          {canEdit && (
            <button type="button" onClick={toggleFlag}
              className={`rounded px-4 py-2 text-sm font-medium text-white ${mod.flag_enabled ? 'bg-red-600 hover:bg-red-700' : 'bg-blue-600 hover:bg-blue-700'}`}>
              {mod.flag_enabled ? 'Switch off' : 'Switch on'}
            </button>
          )}
        </div>
      </div>
      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <DetailAuditTabList activeTab={tab} onChange={setTab} tabs={TABS} />

      {tab === 'plans' && (
        <AdminTable
          rows={plans}
          idKey="plan_key"
          columns={[
            { key: 'label', label: 'Plan' },
            { key: 'app', label: 'App', render: (r) => MODULE_APP_LABELS[r.app] || r.app },
            {
              key: 'included',
              label: 'Included',
              render: (r) => (editingPlan?.plan_key === r.plan_key ? (
                <label data-help="exempt" className="flex items-center gap-2 text-sm text-gray-800 dark:text-gray-200">
                  <input type="checkbox" checked={editingPlan.included}
                    onChange={(e) => setEditingPlan({ ...editingPlan, included: e.target.checked })} />
                  <AdminFieldLabelWithHelp helpKey="admin.module_access.included" as="span" className="text-sm">Included in plan</AdminFieldLabelWithHelp>
                </label>
              ) : <AdminBadge label={r.included ? 'Included' : 'Not included'} variant={r.included ? 'active' : 'archived'} />),
            },
            {
              key: 'monthly_allowance',
              label: 'Monthly allowance',
              render: (r) => (editingPlan?.plan_key === r.plan_key ? (
                <div>
                  <AdminFieldLabelWithHelp helpKey="admin.module_access.monthly_allowance" htmlFor={`allowance-${r.plan_key}`} className="sr-only">
                    Monthly allowance
                  </AdminFieldLabelWithHelp>
                  <input id={`allowance-${r.plan_key}`} type="text" inputMode="numeric" value={editingPlan.allowance}
                    onChange={(e) => setEditingPlan({ ...editingPlan, allowance: e.target.value })}
                    placeholder="No limit" className={`${INPUT_CLASS} w-32`} />
                </div>
              ) : (r.monthly_allowance ?? 'No limit')),
            },
            {
              key: 'actions',
              label: 'Actions',
              sortable: false,
              render: (r) => {
                if (!canEdit) return null
                if (editingPlan?.plan_key === r.plan_key) {
                  return (
                    <div className="flex gap-2">
                      <button type="button" onClick={savePlan} className="rounded bg-blue-600 px-3 py-1 text-xs font-medium text-white hover:bg-blue-700">Save</button>
                      <button type="button" onClick={() => setEditingPlan(null)}
                        className="rounded border border-gray-300 px-3 py-1 text-xs text-gray-700 hover:bg-gray-50 dark:border-gray-600 dark:text-gray-200 dark:hover:bg-gray-800">Cancel</button>
                    </div>
                  )
                }
                return (
                  <AdminIconActionButton variant="edit" label={`Edit ${r.label}`}
                    onClick={() => setEditingPlan({ plan_key: r.plan_key, label: r.label, included: !!r.included, allowance: r.monthly_allowance ?? '' })} />
                )
              },
            },
          ]}
        />
      )}

      {tab === 'overrides' && (
        <div className="space-y-4">
          <p className="text-sm text-gray-600 dark:text-gray-400">
            On gives an organisation the module even while it is switched off or not in their plan. Off hides it from them.
          </p>
          {canEdit && !addingOverride && (
            <button type="button" onClick={() => setAddingOverride(true)}
              className="rounded bg-blue-600 px-4 py-2 text-sm font-medium text-white hover:bg-blue-700">Add organisation</button>
          )}
          {addingOverride && (
            <OverrideForm moduleCode={mod.module_code} onCancel={() => setAddingOverride(false)}
              onSaved={async (message) => { setAddingOverride(false); showSuccess(message); await load() }} />
          )}
          {overrides.length === 0 ? (
            <EmptyState title="No organisation settings" description="Every organisation follows the module switch and its plan." />
          ) : (
            <AdminTable
              rows={overrides}
              idKey="account_id"
              columns={[
                { key: 'account_name', label: 'Organisation' },
                { key: 'account_code', label: 'Code', render: (r) => <span className="font-mono text-xs">{r.account_code || '—'}</span> },
                { key: 'is_enabled', label: 'Access', render: (r) => <AdminBadge label={r.is_enabled ? 'Early access' : 'Switched off'} variant={r.is_enabled ? 'active' : 'suspended'} /> },
                { key: 'reason', label: 'Reason' },
                { key: 'updated_at', label: 'Updated', render: (r) => (r.updated_at ? new Date(r.updated_at).toLocaleString() : '—') },
                {
                  key: 'actions',
                  label: 'Actions',
                  sortable: false,
                  render: (r) => (canEdit ? <AdminIconActionButton variant="delete" label={`Remove setting for ${r.account_name}`} onClick={() => removeOverride(r)} /> : null),
                },
              ]}
            />
          )}
        </div>
      )}

      {tab === 'audit' && (
        <AuditDetailsPanel description="When this module was added and last changed. Every change is also in the admin audit log.">
          <AuditCard title="Identity" description="How the module is named.">
            <AuditField label="Module code" value={mod.module_code} />
            <AuditField label="Name" value={mod.label} />
          </AuditCard>
          <AuditCard title="Classification" description="Where it is offered.">
            <AuditField label="Apps" value={moduleAppsLabel(mod.apps)} />
            <AuditField label="Switched on" value={mod.flag_enabled ? 'Yes' : 'No'} />
          </AuditCard>
          <AuditCard title="Record history" description="Catalogue and switch changes.">
            <AuditTimestampPair dateLabel="Added at" value={mod.created_at} />
            <AuditTimestampPair dateLabel="Last updated" value={mod.updated_at} />
            <AuditTimestampPair dateLabel="Switch last changed" value={mod.flag_updated_at} />
          </AuditCard>
        </AuditDetailsPanel>
      )}
      {modal}
    </div>
  )
}
