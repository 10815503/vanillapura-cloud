import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { homeFor, useAuth } from '../auth'

export default function Login() {
  const { login } = useAuth()
  const navigate = useNavigate()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  const submit = async (e) => {
    e.preventDefault()
    setBusy(true); setError('')
    try {
      const user = await login(email, password)
      navigate(homeFor(user), { replace: true })
    } catch (err) {
      setError(err.status === 401 ? 'Wrong email or password.' : err.message)
    } finally { setBusy(false) }
  }

  return (
    <div className="flex min-h-screen items-center justify-center px-4">
      <form onSubmit={submit} className="card w-full max-w-sm p-6">
        <h1 className="text-xl font-semibold text-bean-800">VanillaPura</h1>
        <p className="mb-6 text-sm text-bean-600">Inventory and BI system</p>
        <label className="mb-1 block text-sm font-medium">Email</label>
        <input className="input mb-4" type="email" autoComplete="username" value={email}
               onChange={(e) => setEmail(e.target.value)} required />
        <label className="mb-1 block text-sm font-medium">Password</label>
        <input className="input mb-4" type="password" autoComplete="current-password" value={password}
               onChange={(e) => setPassword(e.target.value)} required />
        {error && <p className="mb-4 rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</p>}
        <button className="btn-primary w-full" disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
      </form>
    </div>
  )
}
