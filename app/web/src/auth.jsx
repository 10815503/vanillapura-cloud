import { createContext, useContext, useEffect, useState } from 'react'
import { api } from './api'

const AuthContext = createContext(null)
export const useAuth = () => useContext(AuthContext)
export const homeFor = (user) => (user?.role === 'Leadership' ? '/dashboard' : '/inventory')

export function AuthProvider({ children }) {
  const [user, setUser] = useState(undefined)   // undefined = still checking

  useEffect(() => { api('/auth/me').then(setUser).catch(() => setUser(null)) }, [])

  const login = async (email, password) => {
    const u = await api('/auth/login', { method: 'POST', body: { email, password } })
    setUser(u)
    return u
  }
  const logout = async () => { await api('/auth/logout', { method: 'POST' }).catch(() => {}); setUser(null) }

  return <AuthContext.Provider value={{ user, login, logout }}>{children}</AuthContext.Provider>
}
