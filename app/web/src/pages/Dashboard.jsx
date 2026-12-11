import { useEffect, useState } from 'react'
import { CartesianGrid, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { api, money, num, when } from '../api'

const monthLabel = (m) => new Date(`${m}-01T12:00:00Z`).toLocaleString('en-US', { month: 'short', year: '2-digit' })

function Kpi({ label, value, tone }) {
  return (
    <div className="card p-4">
      <p className="text-xs font-medium uppercase tracking-wide text-bean-600">{label}</p>
      <p className={`mt-1 text-2xl font-semibold ${tone === 'alert' ? 'text-red-700' : 'text-bean-900'}`}>{value}</p>
    </div>
  )
}

export default function Dashboard() {
  const [data, setData] = useState(null)
  const [error, setError] = useState('')
  const [loadMs, setLoadMs] = useState(null)
  const [syncing, setSyncing] = useState(false)

  const load = async () => {
    const t0 = performance.now()
    try {
      const [kpis, trend, top, low, runs] = await Promise.all([
        api('/dashboard/kpis'), api('/dashboard/sales-trend'), api('/dashboard/top-products?limit=5'),
        api('/dashboard/low-stock'), api('/sync/runs?limit=5')
      ])
      setData({ kpis, trend, top, low, runs })
      setLoadMs(Math.round(performance.now() - t0))   // NFR-02: target is under 3,000 ms
    } catch (e) { setError(e.message) }
  }
  useEffect(() => { load() }, [])

  const runSync = async () => {
    setSyncing(true); setError('')
    try { await api('/sync/run-now', { method: 'POST' }); await load() }
    catch (e) { setError(e.message) } finally { setSyncing(false) }
  }

  if (error && !data) return <p className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</p>
  if (!data) return <p className="text-bean-600">Loading dashboard…</p>
  const { kpis, trend, top, low, runs } = data
  const last = runs[0]

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-2">
        <div>
          <h1 className="text-2xl font-semibold">Dashboard</h1>
          <p className="text-sm text-bean-600">
            Last sync: {last ? `${when(last.startedAt)} (${last.status})` : 'never'}
            {loadMs !== null && <> · Loaded in {num(loadMs)} ms</>}
          </p>
        </div>
      </div>
      {error && <p className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</p>}

      <div className="grid grid-cols-2 gap-4 md:grid-cols-4">
        <Kpi label="Total sales" value={money(kpis.totalSales)} />
        <Kpi label="Units sold" value={num(kpis.unitsSold)} />
        <Kpi label="Low-stock items" value={kpis.lowStockItems} tone={kpis.lowStockItems ? 'alert' : ''} />
        <Kpi label="Inventory value (cost)" value={money(kpis.inventoryValueAtCost)} />
      </div>

      <div className="grid gap-4 lg:grid-cols-3">
        <div className="card p-4 lg:col-span-2">
          <h2 className="font-semibold">Monthly revenue</h2>
          <p className="mb-3 text-xs text-bean-600">Last 12 months. The current month is only partly complete.</p>
          <div className="h-64">
            <ResponsiveContainer width="100%" height="100%">
              <LineChart data={trend} margin={{ left: 8, right: 8 }}>
                <CartesianGrid stroke="#e6d8c1" vertical={false} />
                <XAxis dataKey="month" tickFormatter={monthLabel} tick={{ fontSize: 12, fill: '#7c5230' }} />
                <YAxis tickFormatter={(v) => `$${v / 1000}k`} tick={{ fontSize: 12, fill: '#7c5230' }} width={48} />
                <Tooltip formatter={(v, n) => (n === 'revenue' ? money(v) : num(v))} labelFormatter={monthLabel} />
                <Line type="monotone" dataKey="revenue" stroke="#7c5230" strokeWidth={2.5} dot={{ r: 3 }} isAnimationActive={false} />
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>
        <div className="card p-4">
          <h2 className="mb-3 font-semibold">Top 5 products by revenue</h2>
          <ol className="space-y-3">
            {top.map((t) => (
              <li key={t.name}>
                <div className="flex justify-between gap-2 text-sm">
                  <span className="truncate" title={t.name}>{t.name}</span>
                  <span className="shrink-0 font-medium">{money(t.revenue)}</span>
                </div>
                <div className="mt-1 h-2 rounded-full bg-bean-100">
                  <div className="h-2 rounded-full bg-bean-500" style={{ width: `${(t.revenue / top[0].revenue) * 100}%` }} />
                </div>
                <p className="mt-0.5 text-xs text-bean-600">{num(t.unitsSold)} units</p>
              </li>
            ))}
          </ol>
        </div>
      </div>

      <div className="grid gap-4 lg:grid-cols-2">
        <div className="card p-4">
          <h2 className="mb-2 font-semibold">Low-stock alerts</h2>
          {low.length === 0 ? <p className="text-sm text-bean-600">Everything is above its reorder level.</p> : (
            <table className="w-full">
              <thead><tr><th className="th">Product</th><th className="th text-right">On hand</th><th className="th text-right">Reorder at</th><th className="th text-right">Short</th></tr></thead>
              <tbody>{low.map((l) => (
                <tr key={l.sku} className="border-t border-bean-100">
                  <td className="td">{l.name}</td><td className="td text-right">{l.quantityOnHand}</td>
                  <td className="td text-right text-bean-600">{l.reorderThreshold}</td>
                  <td className="td text-right font-medium text-red-700">{l.unitsShort}</td>
                </tr>))}</tbody>
            </table>
          )}
        </div>
        <div className="card p-4">
          <div className="mb-2 flex items-center justify-between">
            <h2 className="font-semibold">Store sync (hourly)</h2>
            <button className="btn-primary" onClick={runSync} disabled={syncing}>{syncing ? 'Syncing…' : 'Run sync now'}</button>
          </div>
          {runs.length === 0 ? <p className="text-sm text-bean-600">No sync runs yet.</p> : (
            <table className="w-full">
              <thead><tr><th className="th">Run</th><th className="th">Started</th><th className="th">Status</th><th className="th text-right">Orders</th></tr></thead>
              <tbody>{runs.map((r) => (
                <tr key={r.id} className="border-t border-bean-100" title={r.notes ?? ''}>
                  <td className="td text-bean-600">#{r.id}</td><td className="td">{when(r.startedAt)}</td>
                  <td className="td"><span className={`rounded-full px-2 py-0.5 text-xs font-medium ${r.status === 'Succeeded' ? 'bg-green-100 text-green-800' : r.status === 'Failed' ? 'bg-red-100 text-red-700' : 'bg-bean-100 text-bean-700'}`}>{r.status}</span></td>
                  <td className="td text-right">{r.ordersImported}</td>
                </tr>))}</tbody>
            </table>
          )}
        </div>
      </div>
    </div>
  )
}
