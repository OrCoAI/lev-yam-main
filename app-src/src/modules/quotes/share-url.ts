// The customer's private page and a WhatsApp message that carries it.

// its own dev server locally, the same site as /app on a tier
const LINK_BASE = import.meta.env.DEV ? 'http://localhost:5174/quote/' : `${window.location.origin}/quote/`

export const linkUrl = (token: string): string => `${LINK_BASE}#${token}`

/** A phone number as wa.me takes it: digits, with Israel's code for a local 0… number; '' for none. */
const waPhone = (phone: string): string => {
  const d = phone.replace(/\D/g, '')
  return d.startsWith('0') ? `972${d.slice(1)}` : d
}

export const waUrl = (phone: string, text: string): string => `https://wa.me/${waPhone(phone)}?text=${encodeURIComponent(text)}`
