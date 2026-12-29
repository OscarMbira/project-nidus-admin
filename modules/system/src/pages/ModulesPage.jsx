/**
 * v280 (monorepo v1363 Step 0) — System › Modules: the add-on modules, whether each is switched on,
 * how many plans include it and how many organisations have early access. Opens the routed detail
 * page /system/modules/:code for the plan grid and organisation overrides.
 */
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { fetchModuleAccessOverview, moduleAppsLabel } from '@nidus-admin/shared'
import { AdminBadge, AdminCard, AdminIconActionButton, AdminTable, EmptyState, LoadingState, SearchBar } from '@nidus-admin/ui'

export default function ModulesPage() {
  const navigate = useNavigate()
  const [rows, setRows] = useState([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [search, setSearch] = useState('')

  useEffect(() => {
    let cancelled = false
    fetchModuleAccessOverview().then(({ data, error: e }) => {
      if (cancelled) return
      setRows(data)
      setError(e)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase()
    const list = q
      ? rows.filter((r) => [r.label, r.module_code, r.description].some((v) => String(v || '').toLowerCase().includes(q)))
      : rows
    return [...list].sort((a, b) => String(a.label).localeCompare(String(b.label), undefined, { sensitivity: 'base' }))
  }, [rows, search])

  const open = (r) => navigate(`/system/modules/${encodeURIComponent(r.module_code)}`)

  if (loading) return <LoadingState message="Loading modules..." />

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Modules</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          Add-on modules for Platform, Simulator and Project Planner. A module is used by an organisation when it is switched on
          and their plan includes it, or when the organisation has early access.
        </p>
      </div>
      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <div className="grid gap-4 sm:grid-cols-3">
        <AdminCard title="Modules" value={rows.length} />
        <AdminCard title="Switched on" value={rows.filter((r) => r.flag_enabled).length} />
        <AdminCard title="Organisations with early access" value={rows.reduce((n, r) => n + Number(r.early_access_count || 0), 0)} />
      </div>

      <SearchBar value={search} onChange={setSearch} placeholder="Search modules..." />

      {filtered.length === 0 ? (
        <EmptyState title="No modules" description="Run monorepo SQL v1684 to create the module catalogue." />
      ) : (
        <AdminTable
          rows={filtered}
          idKey="module_code"
          columns={[
            { key: 'label', label: 'Module' },
            { key: 'apps', label: 'Apps', render: (r) => moduleAppsLabel(r.apps) },
            {
              key: 'flag_enabled',
              label: 'Status',
              render: (r) => <AdminBadge label={r.flag_enabled ? 'On' : 'Off'} variant={r.flag_enabled ? 'active' : 'suspended'} />,
            },
            { key: 'plans_included', label: 'Plans including it' },
            { key: 'early_access_count', label: 'Early access' },
            { key: 'switched_off_count', label: 'Switched off for' },
            {
              key: 'actions',
              label: 'Actions',
              sortable: false,
              render: (r) => <AdminIconActionButton variant="view" label={`Open ${r.label}`} onClick={() => open(r)} />,
            },
          ]}
        />
      )}
    </div>
  )
}
