/**
 * Admin v220 — Support Scope Packs list
 */
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { listScopePacks, PermissionGate, useCurrentAdmin } from '@nidus-admin/shared'
import {
  AdminActionButton,
  AdminBadge,
  AdminIconActionButton,
  EmptyState,
  ExportListMenu,
  LoadingState,
  SearchBar,
  useToast,
} from '@nidus-admin/ui'

const EXPORT_COLUMNS = [
  { key: 'display_id', label: 'ID' },
  { key: 'name', label: 'Name' },
  { key: 'geography', label: 'Geography' },
  { key: 'admin_count', label: 'Admins' },
  { key: 'status', label: 'Status' },
]

export default function ScopePackListPage() {
  const navigate = useNavigate()
  const { showError } = useToast()
  const { hasPermission } = useCurrentAdmin()
  const canManage = hasPermission?.('support.scopes.manage')

  const [rows, setRows] = useState([])
  const [loading, setLoading] = useState(true)
  const [search, setSearch] = useState('')
  const [error, setError] = useState(null)

  const load = async () => {
    setLoading(true)
    setError(null)
    const { data, error: err } = await listScopePacks()
    if (err) {
      setError(err)
      setRows([])
      showError(err)
    } else {
      setRows(data || [])
    }
    setLoading(false)
  }

  useEffect(() => { load() }, [])

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase()
    const sorted = [...rows].sort((a, b) =>
      String(a.name || '').localeCompare(String(b.name || ''), undefined, { sensitivity: 'base' })
      || new Date(a.created_at || 0) - new Date(b.created_at || 0),
    )
    if (!q) return sorted
    return sorted.filter((r) =>
      [r.name, r.description, r.display_id].some((v) => String(v || '').toLowerCase().includes(q)),
    )
  }, [rows, search])

  const exportRows = useMemo(
    () => filtered.map((r) => ({
      display_id: r.display_id || '',
      name: r.name || '',
      geography: [...(r.continents || []), ...(r.country_codes || [])].join(', '),
      admin_count: r.admin_count ?? 0,
      status: r.is_active ? 'Active' : 'Inactive',
    })),
    [filtered],
  )

  if (!canManage) {
    return (
      <div className="p-6">
        <EmptyState title="Permission required" description="You need support.scopes.manage to maintain scope packs." />
      </div>
    )
  }

  return (
    <PermissionGate permission="support.scopes.manage">
      <div className="p-4 sm:p-6 space-y-4">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Scope Packs</h1>
            <p className="text-sm text-gray-700 dark:text-gray-200 mt-1">
              Geography packs that limit which organisations, users and tickets support admins can see.
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <ExportListMenu
              columns={EXPORT_COLUMNS}
              data={exportRows}
              baseFilename="support_scope_packs"
              disabled={!exportRows.length}
            />
            <AdminActionButton variant="primary" onClick={() => navigate('/support/scope-pack-detail?new=1')}>
              Create pack
            </AdminActionButton>
          </div>
        </div>

        <SearchBar value={search} onChange={setSearch} placeholder="Search packs…" />

        {loading && <LoadingState />}
        {error && !loading && <p className="text-sm text-red-600 dark:text-red-400">{error}</p>}
        {!loading && !filtered.length && (
          <EmptyState title="No scope packs" description="Create a pack and assign support admins." />
        )}

        {!loading && filtered.length > 0 && (
          <div className="overflow-x-auto rounded-lg border border-gray-200 dark:border-gray-700 bg-white dark:bg-gray-800">
            <table className="min-w-full text-sm">
              <thead className="bg-gray-50 dark:bg-gray-700">
                <tr>
                  <th className="px-3 py-2 text-left text-gray-900 dark:text-gray-100">ID</th>
                  <th className="px-3 py-2 text-left text-gray-900 dark:text-gray-100">Name</th>
                  <th className="px-3 py-2 text-left text-gray-900 dark:text-gray-100">Geography</th>
                  <th className="px-3 py-2 text-left text-gray-900 dark:text-gray-100">Admins</th>
                  <th className="px-3 py-2 text-left text-gray-900 dark:text-gray-100">Status</th>
                  <th className="px-3 py-2 text-left text-gray-900 dark:text-gray-100">Actions</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((row) => (
                  <tr key={row.id} className="border-t border-gray-100 dark:border-gray-700 group">
                    <td className="px-3 py-2 font-mono text-blue-600 dark:text-blue-400">{row.display_id || row.id?.slice?.(0, 8)}</td>
                    <td className="px-3 py-2 text-gray-900 dark:text-gray-100">{row.name}</td>
                    <td className="px-3 py-2 text-gray-800 dark:text-gray-200">
                      {[...(row.continents || []), ...(row.country_codes || [])].join(', ') || '—'}
                    </td>
                    <td className="px-3 py-2 text-gray-800 dark:text-gray-200">{row.admin_count ?? 0}</td>
                    <td className="px-3 py-2">
                      <AdminBadge
                        label={row.is_active ? 'Active' : 'Inactive'}
                        variant={row.is_active ? 'active' : 'archived'}
                      />
                    </td>
                    <td className="px-3 py-2">
                      <div className="flex gap-1">
                        <AdminIconActionButton
                          variant="view"
                          label="View"
                          onClick={() => navigate(`/support/scope-pack-detail?id=${encodeURIComponent(row.display_id || row.id)}&view=1`)}
                        />
                        <AdminIconActionButton
                          variant="edit"
                          label="Edit"
                          onClick={() => navigate(`/support/scope-pack-detail?id=${encodeURIComponent(row.display_id || row.id)}`)}
                        />
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        {rows[0]?.unassigned_org_count > 0 && (
          <p className="text-xs text-amber-700 dark:text-amber-300">
            {rows[0].unassigned_org_count} organisation(s) have no country set — they remain visible to every scoped admin (D8).
          </p>
        )}
      </div>
    </PermissionGate>
  )
}
