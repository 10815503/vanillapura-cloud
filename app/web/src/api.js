// Small wrapper around fetch. The login cookie is sent automatically because
// the API and this app are served from the same address.
export class ApiError extends Error {
  constructor(status, message) { super(message); this.status = status }
}

export async function api(path, { method = 'GET', body } = {}) {
  const res = await fetch(`/api${path}`, {
    method,
    credentials: 'same-origin',
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined
  })
  if (!res.ok) {
    let msg = await res.text().catch(() => '')
    try { msg = JSON.parse(msg) } catch { /* plain text */ }
    if (typeof msg !== 'string') msg = msg?.title || msg?.detail || ''
    if (!msg) msg = res.status === 401 ? 'Please sign in.'
      : res.status === 403 ? 'Your role does not have access to this.'
      : res.status === 429 ? 'Too many attempts. Wait a minute and try again.'
      : `Request failed (${res.status})`
    throw new ApiError(res.status, msg)
  }
  return res.status === 204 ? null : res.json()
}

export const money = (n) => Number(n).toLocaleString('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 0 })
export const num = (n) => Number(n).toLocaleString('en-US')
export const when = (d) => d ? new Date(d).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }) : ''
