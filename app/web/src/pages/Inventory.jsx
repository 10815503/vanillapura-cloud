import { useEffect, useMemo, useState } from 'react'
import { api, num, when } from '../api'
import { useAuth } from '../auth'

export default function Inventory() {
  const { user } = useAuth()
  const canEdit = user?.role === 'InventoryStaff'
  const [items, setItems] = useState([])
  const [history, setHistory] = useState([])
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const [search, setSearch] = useState('')
  const [category, setCategory] = useState('All')
  const [lowOnly, setLowOnly] = useState(false)
  const [editing, setEditing] = useState(null)   // { productId, qty, reason }
  const [saving, setSaving] = useState(false)

  const load = () => Promise.all([api('/inventory'), api('/inventory/adjustments?limit=8')])
    .then(([inv, adj]) => { setItems(inv); setHistory(adj) })
    .catch((e) => setError(e.message))
  useEffect(() => { load() }, [])

  const categories = useMemo(() => ['All', ...new Set(items.map((i) => i.category))], [items])
  const shown = items.filter((i) =>
    (category === 'All' || i.category === category) &&
    (!lowOnly || i.isLowStock) &&
    (i.name + ' ' + i.sku).toLowerCase().includes(search.toLowerCase()))
  const lowCount = items.filter((i) => i.isLowStock).length

  const save = async () => {
    setSaving(true); setError('')
    try {
      const r = await api(`/inventory/${editing.productId}`, {
        method: 'PUT', body: { newQuantity: Number(editing.qty), reason: editing.reason }
      })
      const item = items.find((i) => i.productId === editing.productId)
      setNotice(r.change === 0 ? 'No change made.' : `${item.name}: ${r.change > 0 ? '+' : ''}${r.change} (now ${r.quantityOnHand}).`)
      setEditing(null)
      await load()
    } catch (e) { setError(e.message) } finally { setSaving(false) }
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-semibold">Inventory</h1>
          <p className="text-sm text-bean-600">
            {items.length} products · <span className={lowCount ? 'font-medium text-red-700' : ''}>{lowCount} below reorder level</span>
            {!canEdit && ' · view only'}
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input className="input !w-56" placeholder="Search name or SKU" value={search} onChange={(e) => setSearch(e.target.value)} />
          <select className="input !w-44" value={category} onChange={(e) => setCategory(e.target.value)}>
            {categories.map((c) => <option key={c}>{c}</option>)}
          </select>
          <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={lowOnly} onChange={(e) => setLowOnly(e.target.checked)} /> Low stock only</label>
        </div>
      </div>

      {error && <p className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</p>}
      {notice && <p className="rounded-lg bg-green-50 px-3 py-2 text-sm text-green-800">{notice}</p>}

      <div className="card overflow-x-auto">
        <table className="w-full">
          <thead className="border-b border-bean-200 bg-bean-50">
            <tr><th className="th">SKU</th><th className="th">Product</th><th className="th">Category</th>
              <th className="th text-right">On hand</th><th className="th text-right">Reorder at</th><th className="th">Status</th>
              {canEdit && <th className="th"></th>}</tr>
          </thead>
          <tbody>
            {shown.map((i) => (
              <tr key={i.productId} className="border-b border-bean-100 last:border-0">
                <td className="td font-mono text-xs text-bean-600">{i.sku}</td>
                <td className="td">{i.name}</td>
                <td className="td text-bean-600">{i.category}</td>
                <td className="td text-right font-medium">{num(i.quantityOnHand)}</td>
                <td className="td text-right text-bean-600">{i.reorderThreshold}</td>
                <td className="td">
                  {i.isLowStock
                    ? <span className="rounded-full bg-red-100 px-2 py-0.5 text-xs font-medium text-red-700">Low stock</span>
                    : <span className="rounded-full bg-green-100 px-2 py-0.5 text-xs font-medium text-green-800">OK</span>}
                </td>
                {canEdit && (
                  <td className="td text-right">
                    {editing?.productId === i.productId ? (
                      <div className="flex items-center justify-end gap-2">
                        <input className="input !w-20" type="number" min="0" value={editing.qty}
                               onChange={(e) => setEditing({ ...editing, qty: e.target.value })} aria-label="New quantity" />
                        <input className="input !w-44" placeholder="Reason (required)" value={editing.reason} maxLength={100}
                               onChange={(e) => setEditing({ ...editing, reason: e.target.value })} aria-label="Reason" />
                        <button className="btn-primary" disabled={saving || editing.qty === '' || !editing.reason.trim()} onClick={save}>Save</button>
                        <button className="btn-ghost" onClick={() => setEditing(null)}>Cancel</button>
                      </div>
                    ) : (
                      <button className="btn-ghost" onClick={() => { setNotice(''); setEditing({ productId: i.productId, qty: i.quantityOnHand, reason: '' }) }}>Adjust</button>
                    )}
                  </td>
                )}
              </tr>
            ))}
            {shown.length === 0 && <tr><td className="td text-bean-600" colSpan={7}>No products match.</td></tr>}
          </tbody>
        </table>
      </div>

      <div className="card p-4">
        <h2 className="mb-2 font-semibold">Recent manual adjustments</h2>
        {history.length === 0 ? <p className="text-sm text-bean-600">None yet.</p> : (
          <table className="w-full">
            <thead><tr><th className="th">When</th><th className="th">Product</th><th className="th text-right">Change</th><th className="th">Reason</th><th className="th">By</th></tr></thead>
            <tbody>
              {history.map((h) => (
                <tr key={h.id} className="border-t border-bean-100">
                  <td className="td text-bean-600">{when(h.createdAt)}</td>
                  <td className="td">{h.productName}</td>
                  <td className={`td text-right font-medium ${h.changeQty < 0 ? 'text-red-700' : 'text-green-800'}`}>{h.changeQty > 0 ? '+' : ''}{h.changeQty}</td>
                  <td className="td">{h.reason}</td>
                  <td className="td text-bean-600">{h.adjustedBy ?? 'Unknown'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  )
}
