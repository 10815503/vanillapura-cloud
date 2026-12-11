import { NavLink, Outlet, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth'

const roleLabel = { InventoryStaff: 'Inventory staff', Leadership: 'Leadership' }

export default function Layout() {
  const { user, logout } = useAuth()
  const navigate = useNavigate()
  const link = ({ isActive }) =>
    `rounded-lg px-3 py-2 text-sm font-medium ${isActive ? 'bg-bean-100 text-bean-900' : 'text-bean-600 hover:text-bean-900'}`

  return (
    <div className="min-h-screen">
      <header className="border-b border-bean-200 bg-white">
        <div className="mx-auto flex max-w-6xl items-center gap-6 px-4 py-3">
          <span className="text-lg font-semibold text-bean-800">VanillaPura</span>
          <nav className="flex gap-1">
            {user?.role === 'Leadership' && <NavLink to="/dashboard" className={link}>Dashboard</NavLink>}
            {user && <NavLink to="/inventory" className={link}>Inventory</NavLink>}
          </nav>
          {user && (
            <div className="ml-auto flex items-center gap-3 text-sm">
              <span className="text-bean-700">{user.displayName}</span>
              <span className="rounded-full bg-bean-100 px-2 py-0.5 text-xs text-bean-700">{roleLabel[user.role] ?? user.role}</span>
              <button className="btn-ghost" onClick={async () => { await logout(); navigate('/login') }}>Sign out</button>
            </div>
          )}
        </div>
      </header>
      <main className="mx-auto max-w-6xl px-4 py-6">
        <Outlet />
      </main>
    </div>
  )
}
