/**
 * Admin v220 — Create / View / Edit Support Scope Pack
 */
import { useEffect, useMemo, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import {
  fetchAdminUsers,
  getScopePack,
  listContinentsForScope,
  listCountriesForScope,
  saveScopePack,
  useUnsavedChangesGuard,
} from '@nidus-admin/shared'
import {
  AdminActionButton,
  AdminFieldHelpScope,
  AdminFieldLabelWithHelp,
  AuditCard,
  AuditDetailsPanel,
  AuditField,
  AuditTimestampPair,
  DetailAuditTabList,
  EmptyState,
  LoadingState,
  useToast,
} from '@nidus-admin/ui'

const HELP_KEYS = [
  'admin.support_scope_packs.name',
  'admin.support_scope_packs.description',
  'admin.support_scope_packs.is_active',
  'admin.support_scope_packs.continents',
  'admin.support_scope_packs.countries',
  'admin.support_scope_packs.admins',
]

function normalizeContinents(raw) {
  return (raw || []).map((c) => (typeof c === 'string' ? c : c?.continent || c?.name || '')).filter(Boolean)
}

export default function ScopePackDetailPage() {
  const [params] = useSearchParams()
  const navigate = useNavigate()
  const { showSuccess, showError } = useToast()
  const isNew = params.get('new') === '1'
  const viewOnly = params.get('view') === '1'
  const key = params.get('id')

  const [tab, setTab] = useState('details')
  const [loading, setLoading] = useState(!isNew)
  const [saving, setSaving] = useState(false)
  const [packId, setPackId] = useState(null)
  const [name, setName] = useState('')
  const [description, setDescription] = useState('')
  const [isActive, setIsActive] = useState(true)
  const [continents, setContinents] = useState([])
  const [countries, setCountries] = useState([])
  const [adminIds, setAdminIds] = useState([])
  const [allContinents, setAllContinents] = useState([])
  const [allCountries, setAllCountries] = useState([])
  const [allAdmins, setAllAdmins] = useState([])
  const [meta, setMeta] = useState({})
  const [snapshot, setSnapshot] = useState('')
  const [countryFilter, setCountryFilter] = useState('')
  const [refLoading, setRefLoading] = useState(true)

  const currentSnap = useMemo(
    () => JSON.stringify({
      name,
      description,
      isActive,
      continents: [...continents].sort(),
      countries: [...countries].sort(),
      adminIds: [...adminIds].sort(),
    }),
    [name, description, isActive, continents, countries, adminIds],
  )
  const isDirty = !viewOnly && snapshot !== '' && snapshot !== currentSnap
  useUnsavedChangesGuard(isDirty, 'You have unsaved scope pack changes.')

  useEffect(() => {
    let cancelled = false
    ;(async () => {
      setRefLoading(true)
      const [c1, c2, a] = await Promise.all([
        listContinentsForScope(),
        listCountriesForScope(),
        fetchAdminUsers({ limit: 500 }),
      ])
      if (cancelled) return
      setAllContinents(normalizeContinents(c1.data))
      setAllCountries(c2.data || [])
      setAllAdmins((a.data || []).filter((u) => u.activation_status === 'active'))
      setRefLoading(false)
    })()
    return () => { cancelled = true }
  }, [])

  useEffect(() => {
    if (isNew) {
      // Baseline empty create form once so dirty detection works while typing
      setSnapshot(JSON.stringify({
        name: '',
        description: '',
        isActive: true,
        continents: [],
        countries: [],
        adminIds: [],
      }))
      return
    }
    if (!key) return
    let cancelled = false
    ;(async () => {
      setLoading(true)
      const { data, error } = await getScopePack(key)
      if (cancelled) return
      if (error || !data) {
        showError(error || 'Pack not found')
        setLoading(false)
        return
      }
      setPackId(data.id)
      setName(data.name || '')
      setDescription(data.description || '')
      setIsActive(data.is_active !== false)
      setContinents(normalizeContinents(data.continents))
      setCountries((data.country_codes || []).map((c) => String(c).toUpperCase()))
      setAdminIds((data.admins || []).map((x) => x.id))
      setMeta(data)
      setLoading(false)
      setSnapshot(JSON.stringify({
        name: data.name || '',
        description: data.description || '',
        isActive: data.is_active !== false,
        continents: [...normalizeContinents(data.continents)].sort(),
        countries: [...(data.country_codes || []).map((c) => String(c).toUpperCase())].sort(),
        adminIds: [...(data.admins || []).map((x) => x.id)].sort(),
      }))
    })()
    return () => { cancelled = true }
  }, [isNew, key])

  const filteredCountries = useMemo(() => {
    const q = countryFilter.trim().toLowerCase()
    const list = allCountries || []
    if (!q) return list
    return list.filter((c) =>
      [c.code, c.name, c.continent].some((v) => String(v || '').toLowerCase().includes(q)),
    )
  }, [allCountries, countryFilter])

  const toggle = (setList, value) => {
    setList((prev) => (prev.includes(value) ? prev.filter((x) => x !== value) : [...prev, value]))
  }

  const onSave = async () => {
    if (!name.trim()) {
      showError('Name is required')
      return
    }
    if (!continents.length && !countries.length) {
      showError('Select at least one continent or country')
      return
    }
    setSaving(true)
    const { data, error } = await saveScopePack({
      id: packId,
      name: name.trim(),
      description,
      is_active: isActive,
      country_codes: countries,
      continents,
      admin_user_ids: adminIds,
    })
    setSaving(false)
    if (error) {
      showError(error)
      return
    }
    showSuccess(packId ? 'Scope pack updated' : 'Scope pack created')
    setSnapshot(currentSnap)
    const id = data?.display_id || data?.id
    if (isNew && id) {
      navigate(`/support/scope-pack-detail?id=${encodeURIComponent(id)}`, { replace: true })
    } else if (data) {
      setPackId(data.id)
      setMeta(data)
    }
  }

  if (loading || refLoading) return <div className="p-6"><LoadingState /></div>
  if (!isNew && !packId && !loading) {
    return <div className="p-6"><EmptyState title="Pack not found" /></div>
  }

  return (
    <AdminFieldHelpScope helpKeys={HELP_KEYS}>
      <div className="p-4 sm:p-6 space-y-4">
        <button
          type="button"
          onClick={() => navigate(-1)}
          className="text-gray-600 dark:text-gray-400 hover:text-gray-900 dark:hover:text-white mb-2"
        >
          ← Back
        </button>
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">
              {isNew ? 'Create scope pack' : viewOnly ? 'View scope pack' : 'Edit scope pack'}
            </h1>
            {meta.display_id && (
              <p className="text-sm font-mono text-blue-600 dark:text-blue-400 mt-1">{meta.display_id}</p>
            )}
          </div>
          {!viewOnly && (
            <AdminActionButton variant="primary" onClick={onSave} disabled={saving || (!isNew && !isDirty)}>
              {saving ? 'Saving…' : isNew ? 'Create' : 'Update'}
            </AdminActionButton>
          )}
        </div>

        <DetailAuditTabList activeTab={tab} onChange={setTab} />

        {tab === 'details' && (
          <div className="space-y-4 rounded-lg border border-gray-200 dark:border-gray-700 bg-white dark:bg-gray-800 p-4">
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.support_scope_packs.name" htmlFor="ssp-name">Name</AdminFieldLabelWithHelp>
              <input
                id="ssp-name"
                disabled={viewOnly}
                className="mt-1 w-full max-w-xl rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-900 px-3 py-2 text-sm text-gray-900 dark:text-gray-100"
                value={name}
                onChange={(e) => setName(e.target.value)}
              />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.support_scope_packs.description" htmlFor="ssp-desc">Description</AdminFieldLabelWithHelp>
              <textarea
                id="ssp-desc"
                disabled={viewOnly}
                rows={3}
                className="mt-1 w-full max-w-xl rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-900 px-3 py-2 text-sm text-gray-900 dark:text-gray-100"
                value={description}
                onChange={(e) => setDescription(e.target.value)}
              />
            </div>
            <div>
              <AdminFieldLabelWithHelp helpKey="admin.support_scope_packs.is_active" htmlFor="ssp-active">Active</AdminFieldLabelWithHelp>
              <label className="mt-1 inline-flex items-center gap-2 text-sm text-gray-900 dark:text-gray-100">
                <input
                  id="ssp-active"
                  type="checkbox"
                  disabled={viewOnly}
                  checked={isActive}
                  onChange={(e) => setIsActive(e.target.checked)}
                />
                Pack grants scope when active
              </label>
            </div>

            <div>
              <AdminFieldLabelWithHelp helpKey="admin.support_scope_packs.continents">Continents</AdminFieldLabelWithHelp>
              <div className="mt-2 flex flex-wrap gap-2">
                {allContinents.map((c) => (
                  <label key={c} className="inline-flex items-center gap-1.5 rounded-md border border-gray-200 dark:border-gray-600 px-2 py-1 text-sm text-gray-800 dark:text-gray-200">
                    <input
                      type="checkbox"
                      disabled={viewOnly}
                      checked={continents.includes(c)}
                      onChange={() => toggle(setContinents, c)}
                    />
                    {c}
                  </label>
                ))}
                {!allContinents.length && (
                  <p className="text-sm text-gray-600 dark:text-gray-300">No continents found in active countries.</p>
                )}
              </div>
            </div>

            <div>
              <AdminFieldLabelWithHelp helpKey="admin.support_scope_packs.countries">Countries</AdminFieldLabelWithHelp>
              <input
                type="search"
                data-help="exempt"
                placeholder="Filter countries…"
                className="mt-1 mb-2 w-full max-w-md rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-900 px-3 py-1.5 text-sm text-gray-900 dark:text-gray-100"
                value={countryFilter}
                onChange={(e) => setCountryFilter(e.target.value)}
                disabled={viewOnly}
              />
              <div className="max-h-48 overflow-y-auto rounded-md border border-gray-200 dark:border-gray-700 p-2 space-y-1">
                {filteredCountries.slice(0, 120).map((c) => {
                  const code = String(c.code).toUpperCase()
                  return (
                    <label key={code} className="flex items-center gap-2 text-sm text-gray-800 dark:text-gray-200">
                      <input
                        type="checkbox"
                        disabled={viewOnly}
                        checked={countries.includes(code)}
                        onChange={() => toggle(setCountries, code)}
                      />
                      <span className="font-mono">{code}</span> — {c.name}
                      <span className="text-gray-600 dark:text-gray-300">({c.continent})</span>
                    </label>
                  )
                })}
              </div>
            </div>

            <div>
              <AdminFieldLabelWithHelp helpKey="admin.support_scope_packs.admins" listOptions={false}>Assigned admins</AdminFieldLabelWithHelp>
              <div className="mt-2 max-h-48 overflow-y-auto rounded-md border border-gray-200 dark:border-gray-700 p-2 space-y-1">
                {allAdmins.map((u) => (
                  <label key={u.id} className="flex items-center gap-2 text-sm text-gray-800 dark:text-gray-200">
                    <input
                      type="checkbox"
                      disabled={viewOnly}
                      checked={adminIds.includes(u.id)}
                      onChange={() => toggle(setAdminIds, u.id)}
                    />
                    {u.full_name || u.email} <span className="text-gray-600 dark:text-gray-300">({u.role})</span>
                  </label>
                ))}
              </div>
            </div>

            {meta.unassigned_org_count > 0 && (
              <p className="text-xs text-amber-700 dark:text-amber-300">
                {meta.unassigned_org_count} organisation(s) have no country — visible to all scoped admins (D8).
              </p>
            )}
          </div>
        )}

        {tab === 'audit' && (
          <AuditDetailsPanel>
            {!packId ? (
              <p className="text-sm text-gray-600 dark:text-gray-300">Audit details appear after this pack is saved.</p>
            ) : (
              <>
                <AuditCard title="Identity">
                  <AuditField label="Display ID" value={meta.display_id || '—'} />
                  <AuditField label="Name" value={meta.name} />
                </AuditCard>
                <AuditCard title="Classification">
                  <AuditField label="Active" value={meta.is_active ? 'Yes' : 'No'} />
                  <AuditField label="Continents" value={(meta.continents || []).join(', ') || '—'} />
                  <AuditField label="Countries" value={(meta.country_codes || []).join(', ') || '—'} />
                </AuditCard>
                <AuditCard title="Record history">
                  <AuditTimestampPair dateLabel="Created" value={meta.created_at} />
                  <AuditTimestampPair dateLabel="Updated" value={meta.updated_at} />
                </AuditCard>
              </>
            )}
          </AuditDetailsPanel>
        )}
      </div>
    </AdminFieldHelpScope>
  )
}
