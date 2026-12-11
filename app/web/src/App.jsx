import { Navigate, Route, Routes } from 'react-router-dom'
import { homeFor, useAuth } from './auth'
import Layout from './components/Layout'
import Login from './pages/Login'
import Inventory from './pages/Inventory'
import Dashboard from './pages/Dashboard'

// Only lets a user into a page if their role allows it (the API checks again).
function RequireRole({ roles, children }) {
  const { user } = useAuth()
  if (user === undefined) return <p className="p-8 text-bean-600">Loading…</p>
  if (!user) return <Navigate to="/login" replace />
  if (!roles.includes(user.role)) return <Navigate to={homeFor(user)} replace />
  return children
}

export default function App() {
  const { user } = useAuth()
  return (
    <Routes>
      <Route path="/login" element={user ? <Navigate to={homeFor(user)} replace /> : <Login />} />
      <Route element={<Layout />}>
        <Route path="/inventory" element={<RequireRole roles={['InventoryStaff', 'Leadership']}><Inventory /></RequireRole>} />
        <Route path="/dashboard" element={<RequireRole roles={['Leadership']}><Dashboard /></RequireRole>} />
      </Route>
      <Route path="*" element={user === undefined ? null : <Navigate to={user ? homeFor(user) : '/login'} replace />} />
    </Routes>
  )
}
