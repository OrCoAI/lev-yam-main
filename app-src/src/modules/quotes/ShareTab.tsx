// The quote screen's שיתוף tab: what the customer sees and how they get to it (65_quotes_share.sql).
// Publishing copies the quote as it is stored into the next version — the customer's link shows
// that copy, never the working one. The link is made once, can be switched off and on, and can be
// replaced (the old address stops at once). Validity is extended here, also after it passed.
// Every action is one database function, which checks the permissions and the rules itself; the
// buttons only wait for each other and for the screen's own saves.
import { useEffect, useState } from 'react'
import { extendValidity, getQuote, getSharing, publishVersion, setShareLink, type Sharing } from './api'
import { dbDate, formatDate, parseDbDate } from './format'
import { useQT } from './i18n'
import type { LinkAction, QuoteRow } from './types'
import { useToday } from './useToday'

const NOTE_MAX = 300

// the customer's page: its own dev server locally, the same site as /app on a tier
const LINK_BASE = import.meta.env.DEV ? 'http://localhost:5174/quote/' : `${window.location.origin}/quote/`

/** A phone number as wa.me takes it: digits, with Israel's code for a local 0… number; '' for none. */
const waPhone = (phone: string): string => {
  const d = phone.replace(/\D/g, '')
  return d.startsWith('0') ? `972${d.slice(1)}` : d
}

/** 365 days after a YYYY-MM-DD date: the furthest validity extend_validity accepts */
const yearAfter = (day: string): string => {
  const d = parseDbDate(day) as Date
  d.setDate(d.getDate() + 365)
  return dbDate(d)
}

/** a timestamp as the screen writes dates, with the time */
const when = (iso: string): string => {
  const at = new Date(iso)
  return `${formatDate(dbDate(at))} ${at.toTimeString().slice(0, 5)}`
}

interface Props {
  row: QuoteRow
  /** the quote has at least one line */
  hasLines: boolean
  /** nothing on the screen is waiting to be saved, and no form is open */
  ready: boolean
  /** signed, paid, declined or archived: nothing is published any more */
  locked: boolean
  sharingOn: boolean
  validityDays: number
  /** the quote as the database now stores it (publishing sends it; extending moves its date) */
  onRow: (row: QuoteRow) => void
}

export default function ShareTab({ row, hasLines, ready, locked, sharingOn, validityDays, onRow }: Props) {
  const qt = useQT()
  // the database's day is Israel's (quotes.local_today), whatever the device's zone
  const today = useToday().toLocaleDateString('en-CA', { timeZone: 'Asia/Jerusalem' })
  const [sharing, setSharing] = useState<Sharing | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [note, setNote] = useState('')
  const [until, setUntil] = useState(row.valid_until ?? '')
  const [copied, setCopied] = useState(false)

  useEffect(() => {
    let alive = true
    getSharing(row.id)
      .then((s) => alive && setSharing(s))
      .catch((e: Error) => alive && setError(e.message))
    return () => {
      alive = false
    }
  }, [row.id])

  if (!sharing) return <div className="qe-card muted">{error || qt.loading}</div>

  /** One action at a time. A refusal is shown as the database said it, and the tab reads again
   *  what is stored, so it never shows a state that is not there. */
  const run = async (fn: () => Promise<void>) => {
    setBusy(true)
    setError('')
    try {
      await fn()
    } catch (e) {
      setError((e as Error).message)
      // an action may have landed before the failure (a publish, then its reload): read both again
      await Promise.all([getSharing(row.id).then(setSharing, () => undefined), getQuote(row.id).then(onRow, () => undefined)])
    } finally {
      setBusy(false)
    }
  }

  const { latest, link } = sharing
  const next = (latest?.version ?? 0) + 1
  const publish = () =>
    run(async () => {
      const v = await publishVersion(row.id, latest?.version ?? 0, note)
      setSharing((s) => s && { ...s, latest: v })
      setNote('')
      const fresh = await getQuote(row.id)
      onRow(fresh)
      setUntil(fresh.valid_until ?? '')
    })
  const linkDo = (action: LinkAction) =>
    run(async () => {
      const l = await setShareLink(row.id, action)
      setSharing((s) => s && { ...s, link: l })
      setCopied(false)
    })
  const extend = () =>
    run(async () => {
      onRow(await extendValidity(row.id, until))
    })

  const url = link ? `${LINK_BASE}#${link.token}` : ''
  const waHref = `https://wa.me/${waPhone(row.phone)}?text=${encodeURIComponent(qt.shWaText(row.contact_person.trim(), url))}`
  const yearOn = yearAfter(today)
  const idle = ready && !busy
  const validLine = row.valid_until
    ? (row.valid_until < today ? qt.shValidPast : qt.shValidUntil)(formatDate(row.valid_until))
    : qt.shValidUnset(validityDays)

  return (
    <>
      {error && (
        <div className="qe-note" role="alert">
          {error}
        </div>
      )}
      {!sharingOn && <div className="qe-note">{qt.shSharingOff}</div>}

      <section className="qe-card qe-stack">
        <h2 className="qe-h">{qt.shVersionTitle}</h2>
        <p className="qe-hint">{latest ? qt.shPublished(latest.version, when(latest.published_at)) : qt.shNone}</p>
        {locked ? (
          <p className="qe-hint">{qt.shLocked}</p>
        ) : (
          <>
            <label className="qe-field">
              {qt.shNoteLabel}
              <textarea rows={2} maxLength={NOTE_MAX} value={note} onChange={(e) => setNote(e.target.value)} />
            </label>
            <div className="qe-row">
              <button type="button" className="btn-primary qe-sm" disabled={!idle || !hasLines} onClick={publish}>
                {qt.shPublishBtn(next)}
              </button>
              {!hasLines ? <span className="qe-hint">{qt.shNoLines}</span> : !ready && <span className="qe-hint">{qt.shWaitSave}</span>}
            </div>
          </>
        )}
      </section>

      <section className="qe-card qe-stack">
        <h2 className="qe-h">{qt.shLinkTitle}</h2>
        {!link ? (
          <>
            <p className="qe-hint">{qt.shLinkNone}</p>
            <div className="qe-row">
              <button type="button" className="btn-primary qe-sm" disabled={!idle || !latest} onClick={() => linkDo('create')}>
                {qt.shLinkCreate}
              </button>
            </div>
          </>
        ) : (
          <>
            <label className="qe-field">
              {qt.shLinkLabel}
              <input readOnly dir="ltr" value={url} onFocus={(e) => e.target.select()} />
            </label>
            <p className="qe-hint">
              {link.enabled ? qt.shLinkOn : qt.shLinkOff}{' '}
              {link.seen_version && link.seen_at ? qt.shSeen(link.seen_version, when(link.seen_at)) : qt.shNotSeen}
            </p>
            <div className="qe-row">
              <button
                type="button"
                className="btn-primary qe-sm"
                onClick={() => {
                  navigator.clipboard.writeText(url).then(
                    () => setCopied(true),
                    () => setCopied(false),
                  )
                }}
              >
                {copied ? qt.shCopied : qt.shCopy}
              </button>
              <a className="btn-ghost qe-sm" href={waHref} target="_blank" rel="noopener noreferrer">
                {qt.shWhatsApp}
              </a>
            </div>
            <div className="qe-row">
              <button type="button" className="btn-ghost qe-sm" disabled={!idle} onClick={() => linkDo(link.enabled ? 'disable' : 'enable')}>
                {link.enabled ? qt.shTurnOff : qt.shTurnOn}
              </button>
              <button
                type="button"
                className="btn-ghost qe-sm qe-danger"
                disabled={!idle}
                onClick={() => {
                  if (confirm(qt.shReplaceConfirm)) linkDo('replace')
                }}
              >
                {qt.shReplace}
              </button>
            </div>
          </>
        )}
      </section>

      <section className="qe-card qe-stack">
        <h2 className="qe-h">{qt.shValidTitle}</h2>
        <p className="qe-hint">{validLine}</p>
        {!locked && (
          <>
            <div className="qe-row">
              <label className="qe-field">
                {qt.shValidLabel}
                <input type="date" dir="ltr" min={today} max={yearOn} value={until} onChange={(e) => setUntil(e.target.value)} />
              </label>
              <button
                type="button"
                className="btn-ghost qe-sm"
                disabled={!idle || !until || until < today || until > yearOn || until === row.valid_until}
                onClick={extend}
              >
                {qt.shValidSet}
              </button>
            </div>
            <p className="qe-hint">{qt.shValidHint}</p>
          </>
        )}
      </section>
    </>
  )
}
