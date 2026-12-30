import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAdminAuth } from '../../context/AdminAuthContext.jsx'
import { AdminForm, AdminField, inputClass } from '@nidus-admin/ui'

function toggleTheme() {
  document.documentElement.classList.toggle('dark')
}

export default function AdminLogin() {
  const { login, verify2FA, pending2FA } = useAdminAuth()
  const navigate = useNavigate()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [code, setCode] = useState('')
  const [error, setError] = useState('')
  const [attempts, setAttempts] = useState(0)

  const handleLogin = async (e) => {
    e.preventDefault()
    setError('')
    const result = await login(email, password)
    if (result.error) {
      setAttempts((a) => a + 1)
      setError(result.error)
      return
    }
    if (result.requires2FA) return
    if (result.needs2FASetup) {
      navigate('/auth/2fa-setup')
      return
    }
    navigate('/dashboard')
  }

  const handle2FA = async (e) => {
    e.preventDefault()
    const result = await verify2FA(code)
    if (result.error) setError(result.error)
    else navigate('/dashboard')
  }

  return (
    <div className="flex min-h-screen items-center justify-center bg-gray-50 p-4 text-gray-900 dark:bg-gray-900 dark:text-gray-100">
      <div className="w-full max-w-sm">
        <div className="mb-6 flex items-start justify-between gap-3">
          <div>
            <p className="text-sm font-bold uppercase tracking-wide text-red-600 dark:text-red-400">Authorised operators only</p>
            <h1 className="mt-1 whitespace-nowrap text-xl font-extrabold tracking-tight sm:text-2xl">
              <span className="bg-gradient-to-r from-orange-400 via-red-500 to-red-600 bg-clip-text text-transparent">Nidus</span>
              {' '}
              <span className="bg-gradient-to-r from-blue-400 via-cyan-400 to-blue-500 bg-clip-text text-transparent">Admin</span>
            </h1>
            <p className="mt-2 text-sm text-gray-700 dark:text-gray-200">
              {pending2FA
                ? 'Enter the authentication code from your authenticator app.'
                : 'After email and password, an authentication code follows.'}
            </p>
          </div>
          <button
            type="button"
            onClick={toggleTheme}
            className="rounded-lg border border-gray-300 px-3 py-2 text-xs font-medium text-gray-700 hover:bg-gray-100 dark:border-gray-600 dark:text-gray-200 dark:hover:bg-gray-800"
            data-help="exempt"
          >
            Theme
          </button>
        </div>
        <div className="rounded-xl border border-gray-200 bg-white p-5 shadow-sm dark:border-gray-700 dark:bg-gray-800">
          {pending2FA ? (
            <AdminForm onSubmit={handle2FA}>
              <AdminField helpKey="admin.admin_sign_in.authentication_code" htmlFor="fh-admin-sign-in-authentication-code" label="Authentication code" required>
                <input id="fh-admin-sign-in-authentication-code" className={inputClass} value={code} onChange={(e) => setCode(e.target.value)} autoComplete="one-time-code" />
              </AdminField>
              {error && <p className="text-sm text-red-600 dark:text-red-400">{error}</p>}
              <button type="submit" className="w-full rounded bg-blue-600 py-2 text-sm text-white hover:bg-blue-700">Verify</button>
            </AdminForm>
          ) : (
            <AdminForm onSubmit={handleLogin}>
              <AdminField helpKey="admin.admin_sign_in.email" htmlFor="fh-admin-sign-in-email" label="Email" required>
                <input id="fh-admin-sign-in-email" type="email" className={inputClass} value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="username" />
              </AdminField>
              <AdminField helpKey="admin.admin_sign_in.password" htmlFor="fh-admin-sign-in-password" label="Password" required>
                <input id="fh-admin-sign-in-password" type="password" className={inputClass} value={password} onChange={(e) => setPassword(e.target.value)} autoComplete="current-password" />
              </AdminField>
              {error && <p className="text-sm text-red-600 dark:text-red-400">{error}</p>}
              {attempts > 0 && <p className="text-xs text-gray-600 dark:text-gray-300">Attempt {attempts} of 5</p>}
              <button type="submit" className="w-full rounded bg-blue-600 py-2 text-sm text-white hover:bg-blue-700">Continue</button>
            </AdminForm>
          )}
        </div>
        <p className="mt-4 text-sm text-gray-700 dark:text-gray-200">
          Locked out? Ask a Super Admin to restore access. This console is invite-only.
        </p>
      </div>
    </div>
  )
}
