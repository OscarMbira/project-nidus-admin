/**
 * v283 (monorepo v1365) — System › Early Warning Defaults: the twelve early-warning signals with their
 * system defaults. Organisations and projects can set their own values (Platform / Simulator); switching a
 * signal off here stops it everywhere. Edit opens the routed page /system/early-warning/:code (Admin rule 18).
 */
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import {
  EARLY_WARNING_GROUP_LABELS,
  earlyWarningAppsLabel,
  earlyWarningDirectionLabel,
  fetchEarlyWarningSignals,
  useCurrentAdmin,
} from '@nidus-admin/shared'
import { AdminIconActionButton, AdminTable, EmptyState, LoadingState, SearchBar } from '@nidus-admin/ui'

const value = (v) => (v === null || v === undefined || v === '' ? '—' : String(v))

export default function EarlyWarningDefaultsPage() {
  const navigate = useNavigate()
  const { hasPermission } = useCurrentAdmin()
  const canEdit = hasPermission('system.early_warning.edit')
  const [rows, setRows] = useState([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [search, setSearch] = useState('')

  useEffect(() => {
    let cancelled = false
    fetchEarlyWarningSignals().then(({ data, error: e }) => {
      if (cancelled) return
      setRows(data)
      setError(e)
      setLoading(false)
    })
    return () => { cancelled = true }
  }, [])

  const visible = useMemo(() => {
    const q = search.trim().toLowerCase()
    const list = q
      ? rows.filter((r) => [r.label, r.description, r.signal_code, EARLY_WARNING_GROUP_LABELS[r.signal_group]]
        .some((v) => String(v || '').toLowerCase().includes(q)))
      : rows
    return [...list].sort((a, b) => String(a.label).localeCompare(String(b.label), undefined, { sensitivity: 'base' })
      || String(a.created_at || '').localeCompare(String(b.created_at || '')))
  }, [rows, search])

  const open = (r) => navigate(`/system/early-warning/${encodeURIComponent(r.signal_code)}`)

  if (loading) return <LoadingState message="Loading early-warning signals..." />

  return (
    <div className="space-y-6 p-4 md:p-6">
      <div>
        <h1 className="text-2xl font-semibold text-gray-900 dark:text-gray-100">Early Warning Defaults</h1>
        <p className="text-sm text-gray-600 dark:text-gray-400">
          System defaults for the early-warning signals. Organisations and projects can set their own values; a signal switched off here is off everywhere.
        </p>
      </div>
      {error && <div className="rounded border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-700 dark:border-red-800 dark:bg-red-900/30 dark:text-red-300">{error}</div>}

      <SearchBar value={search} onChange={setSearch} placeholder="Search signals..." />

      {visible.length === 0 ? (
        <EmptyState title="No signals" description={search ? 'No signals match your search.' : 'Run monorepo SQL v1689 to add the signal catalogue.'} />
      ) : (
        <AdminTable
          rows={visible}
          idKey="signal_code"
          columns={[
            { key: 'label', label: 'Signal' },
            { key: 'signal_group', label: 'Group', render: (r) => EARLY_WARNING_GROUP_LABELS[r.signal_group] || r.signal_group },
            { key: 'apps', label: 'Apps', render: (r) => earlyWarningAppsLabel(r.apps) },
            {
              key: 'is_enabled', label: 'Status',
              render: (r) => (
                <span className={`rounded-full px-2 py-0.5 text-xs ${r.is_enabled
                  ? 'bg-green-100 text-green-800 dark:bg-green-900/40 dark:text-green-300'
                  : 'bg-gray-100 text-gray-700 dark:bg-gray-800 dark:text-gray-300'}`}>
                  {r.is_enabled ? 'On' : 'Off'}
                </span>
              ),
            },
            { key: 'default_watch', label: 'Watch at', render: (r) => value(r.default_watch) },
            { key: 'default_at_risk', label: 'At risk at', render: (r) => value(r.default_at_risk) },
            { key: 'comparison', label: 'Direction', render: (r) => earlyWarningDirectionLabel(r.comparison) },
            { key: 'organisation_overrides', label: 'Organisation overrides' },
            { key: 'project_overrides', label: 'Project overrides' },
            {
              key: 'actions', label: 'Actions', sortable: false,
              render: (r) => (
                <AdminIconActionButton
                  variant={canEdit ? 'edit' : 'view'}
                  label={`${canEdit ? 'Edit' : 'View'} ${r.label}`}
                  onClick={() => open(r)}
                />
              ),
            },
          ]}
        />
      )}
    </div>
  )
}
