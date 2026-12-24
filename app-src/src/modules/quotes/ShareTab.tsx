// The quote screen's שיתוף tab: what the customer sees and how they get to it (65_quotes_share.sql).
// Publishing copies the quote as it is stored into the next version — the customer's link shows
// that copy, never the working one. The link is made once, can be switched off and on, and can be
// replaced (the old address stops at once). Validity is extended here, also after it passed.
// Both sides approve the version the customer sees, in either order (67_quotes_agreement.sql):
// Lev Yam here, the customer on the link — or by phone, which Lev Yam records here with how. Once
// both have, the database marks the quote approved and builds its contract from that version.
// Every action is one database function, which checks the permissions and the rules itself; the
// buttons only wait for each other and for the screen's own saves.
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { approveVersion, extendValidity, getContractByQuote, getQuote, getSharing, publishVersion, setShareLink, type Sharing } from './api'
import { dbDate, formatDate, parseDbDate } from './format'
import { useI18n } from '../../lib/i18n'
import { useQT } from './i18n'
import { whyIn } from './link/store'
import PaymentsCard from './PaymentsCard'
import { linkUrl, waUrl } from './share-url'
import type { Money } from './useMoney'
import type { ContractRow, LinkAction, QuoteRow } from './types'
import { useIsraelToday } from './useToday'
import { NOTE_MAX } from './what-changed'

/** how the customer approved outside the link, as Lev Yam records it (quotes.approvals.note) */
const HOW_MAX = 140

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
  /** the board's mark: the tab reads the sharing again when it moves */
  rev: string
  /** the quote has at least one line */
  hasLines: boolean
  /** it has a cancellation policy: the contract's clause points at it */
  hasCancellation: boolean
  /** nothing on the screen is waiting to be saved, and no form is open */
  ready: boolean
  /** signed, paid, declined or archived: nothing is published any more */
  locked: boolean
  sharingOn: boolean
  validityDays: number
  /** the quote as the database now stores it (publishing sends it; extending moves its date) */
  onRow: (row: QuoteRow) => void
  /** the quote's contract, if any: the agreement builds it, a new version deletes one not signed */
  contract: ContractRow | null
  onContract: (c: ContractRow | null) => void
  /** a new version was published: it may have granted what the customer asked for */
  onPublished: () => void
  /** Lev Yam's own approval puts its name to a contract: quotes.contracts too */
  canContracts: boolean
  /** the payments show to whoever sees the books, and are recorded with finance.manage too */
  books: Money
  canSeeMoney: boolean
  canWriteMoney: boolean
}

export default function ShareTab({ row, rev, hasLines, hasCancellation, ready, locked, sharingOn, validityDays, onRow, contract, onContract, onPublished, books, canContracts, canSeeMoney, canWriteMoney }: Props) {
  const qt = useQT()
  const { lang } = useI18n()
  const today = useIsraelToday()
  const [sharing, setSharing] = useState<Sharing | null>(null)
  // said only while there is nothing to show: a later read that fails leaves the tab as it was
  const [loadError, setLoadError] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  // what Lev Yam wrote in the "what changed" note; null: the one written from the changes stands
  const [note, setNote] = useState<string | null>(null)
  const [until, setUntil] = useState(row.valid_until ?? '')
  const [copied, setCopied] = useState(false)
  // the form that records the customer's approval by phone: closed (null) or what is typed in it
  const [how, setHow] = useState<string | null>(null)

  useEffect(() => {
    let alive = true
    getSharing(row.id)
      .then((s) => alive && setSharing(s))
      .catch((e: Error) => alive && setLoadError(e.message))
    return () => {
      alive = false
    }
    // `ready`: a change just saved is in what the note says, without waiting for the next ask
  }, [row.id, rev, ready])

  if (!sharing) return <div className="qe-card muted">{loadError || qt.loading}</div>

  /** What the tab shows, read again as stored: the sharing, the quote, its contract. */
  const reload = () =>
    Promise.all([
      getSharing(row.id).then(setSharing, () => undefined),
      getQuote(row.id).then(onRow, () => undefined),
      getContractByQuote(row.id).then(onContract, () => undefined),
    ])

  /** One action at a time, then the tab reads again what is stored — also after a refusal, which
   *  is shown as the database said it (an action may have landed before it failed). */
  const run = async (fn: () => Promise<void>) => {
    setBusy(true)
    setError('')
    try {
      await fn()
    } catch (e) {
      setError((e as Error).message)
    }
    await reload()
    setBusy(false)
  }

  const { latest, link, approvals, blocker, gaps, autoNote, due } = sharing
  const next = (latest?.version ?? 0) + 1
  const ours = approvals.find((a) => a.side === 'owner')
  const theirs = approvals.find((a) => a.side === 'customer')
  const unsigned = contract && contract.status !== 'signed'
  // what the contract would lack, said before it is agreed; it stops nothing (ADR 0096)
  const missing =
    locked || (ours && theirs)
      ? []
      : [
          gaps.fees.length > 0 && qt.apGapFees(gaps.fees.join(', ')),
          !hasCancellation && qt.apGapCancellation,
          gaps.signature && qt.apGapSignature,
        ].filter((m) => m !== false)
  const publish = () => {
    // what the new version undoes, said before it is done
    if ((approvals.length > 0 || unsigned) && !confirm(qt.apPublishConfirm)) return
    return run(async () => {
      // the note goes out as the quote is stored this moment, not as the tab last read it
      await publishVersion(row.id, latest?.version ?? 0, note ?? (await getSharing(row.id)).autoNote)
      onPublished()
      setNote(null)
      setHow(null)
      // publishing sets the validity on the first version
      setUntil((await getQuote(row.id)).valid_until ?? '')
    })
  }
  const approve = (byPhone: string | null) =>
    run(async () => {
      if (!latest) return
      await approveVersion(row.id, latest.version, byPhone)
      setHow(null)
    })
  const linkDo = (action: LinkAction) =>
    run(async () => {
      await setShareLink(row.id, action)
      setCopied(false)
    })
  const extend = () =>
    run(async () => {
      await extendValidity(row.id, until)
    })

  const url = link ? linkUrl(link.token) : ''
  const waHref = waUrl(row.phone, qt.shWaText(row.contact_person.trim(), url))
  const yearOn = yearAfter(today)
  const idle = ready && !busy
  // the database says what stands in the way (quotes.approve_blocker); the buttons wait for it and for the screen's saves
  const canApprove = idle && !locked && blocker === null
  const validLine = row.valid_until
    ? (row.valid_until < today ? qt.shValidPast : qt.shValidUntil)(formatDate(row.valid_until))
    : qt.shValidUnset(validityDays)

  // why publishing is off
  const why = !hasLines ? qt.shNoLines : !ready ? qt.shWaitSave : !due && latest ? qt.shNoChanges(latest.version) : ''
  return (
    <>
      {error && (
        <div className="qe-note" role="alert">
          {error}
        </div>
      )}
      {contract?.status === 'signed' && canSeeMoney && <PaymentsCard row={row} books={books} canWrite={canWriteMoney} ready={ready} onChanged={() => getQuote(row.id).then(onRow, () => undefined)} />}
      {!sharingOn && <div className="qe-note">{qt.shSharingOff}</div>}

      <section className="qe-card qe-stack">
        <h2 className="qe-h">{qt.shVersionTitle}</h2>
        {latest ? (
          <>
            <p className="qe-hint">{qt.shPublished(latest.version, when(latest.published_at))}</p>
            {!locked && <p>{qt.shNextOnly}</p>}
          </>
        ) : (
          <p className="qe-hint">{qt.shNone}</p>
        )}
        {locked ? (
          <p className="qe-hint">{qt.shLocked}</p>
        ) : (
          <>
            {due && (
              <>
                <label className="qe-field">
                  {qt.shNoteLabel}
                  <textarea rows={3} dir="rtl" maxLength={NOTE_MAX} value={note ?? autoNote} onChange={(e) => setNote(e.target.value)} />
                </label>
                {autoNote && (
                  <div className="qe-row">
                    <span className="qe-hint">{note === null ? qt.shNoteAuto : qt.shNoteByHand}</span>
                    {note !== null && (
                      <button type="button" className="btn-ghost qe-sm" onClick={() => setNote(null)}>
                        {qt.shNoteReset}
                      </button>
                    )}
                  </div>
                )}
              </>
            )}
            <div className="qe-row">
              <button type="button" className="btn-primary qe-sm" disabled={!idle || !hasLines || !due} onClick={publish}>
                {qt.shPublishBtn(next)}
              </button>
              {why && <span className="qe-hint">{why}</span>}
            </div>
          </>
        )}
      </section>

      {latest && (
        <section className="qe-card qe-stack">
          <h2 className="qe-h">{qt.apTitle(latest.version)}</h2>
          {blocker && !(ours && theirs) && <p className="qe-note">{whyIn(lang, blocker)}</p>}
          {missing.map((m) => (
            <p key={m} className="qe-note">{m}</p>
          ))}
          <div className="qe-ap-row">
            <span className="qe-ap-who">{qt.apUs}</span>
            {ours ? (
              <span className="qe-ap-ok">{qt.apUsDone(when(ours.created_at))}</span>
            ) : (
              <button type="button" className="btn-primary qe-sm" disabled={!canApprove || !canContracts} onClick={() => approve(null)}>
                {qt.apUsBtn}
              </button>
            )}
          </div>
          <div className="qe-ap-row">
            <span className="qe-ap-who">{qt.apThem}</span>
            {theirs ? (
              <span className="qe-ap-ok">
                {theirs.method === 'link' ? qt.apThemLink(theirs.name ?? '', when(theirs.created_at)) : qt.apThemPhone(when(theirs.created_at))}
              </span>
            ) : (
              <span className="qe-hint">{qt.apWaiting}</span>
            )}
            {theirs?.note && <span className="qe-hint">{qt.apHowShown(theirs.note)}</span>}
          </div>
          {!ours && !canContracts && <p className="qe-hint">{qt.apUsPerm}</p>}
          {!theirs &&
            (how === null ? (
              <div className="qe-row">
                <button type="button" className="btn-ghost qe-sm" disabled={!canApprove} onClick={() => setHow('')}>
                  {qt.apPhoneBtn}
                </button>
              </div>
            ) : (
              <form
                className="qe-stack"
                onSubmit={(e) => {
                  e.preventDefault()
                  if (how.trim()) approve(how.trim())
                }}
              >
                <label className="qe-field">
                  {qt.apHowLabel}
                  <input required maxLength={HOW_MAX} value={how} onChange={(e) => setHow(e.target.value)} placeholder={qt.apHowExample} />
                </label>
                <div className="qe-row">
                  <button type="submit" className="btn-primary qe-sm" disabled={!canApprove || !how.trim()}>
                    {qt.apHowSave}
                  </button>
                  <button type="button" className="btn-ghost qe-sm" disabled={busy} onClick={() => setHow(null)}>
                    {qt.apHowCancel}
                  </button>
                </div>
              </form>
            ))}
          {!ours || !theirs ? <p className="qe-hint">{qt.apHint}</p> : null}
        </section>
      )}

      {contract && ours && theirs && (
        <section className="qe-card qe-stack">
          <h2 className="qe-h">{qt.apContractTitle}</h2>
          <p className="qe-hint">{contract.status === 'signed' ? qt.apContractSigned : qt.apContractBuilt(latest?.version ?? 0)}</p>
          <div className="qe-row">
            <Link className="btn-ghost qe-sm" to={`/quotes/${row.id}/contract`}>
              {qt.apContractOpen}
            </Link>
          </div>
        </section>
      )}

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
            <div className="qe-two qe-btns">
              <button
                type="button"
                className="btn-primary"
                onClick={() => {
                  navigator.clipboard.writeText(url).then(
                    () => setCopied(true),
                    () => setCopied(false),
                  )
                }}
              >
                {copied ? qt.shCopied : qt.shCopy}
              </button>
              <a className="btn-ghost" href={waHref} target="_blank" rel="noopener noreferrer">
                {qt.shWhatsApp}
              </a>
            </div>
            <div className="qe-two qe-btns qe-btns-more">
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
            <div className="qe-date">
              <label className="qe-field">
                {qt.shValidLabel}
                <input type="date" dir="ltr" min={today} max={yearOn} value={until} onChange={(e) => setUntil(e.target.value)} />
              </label>
              <button
                type="button"
                className="btn-ghost"
                disabled={!idle || !until || until < today || until > yearOn || (until === row.valid_until && row.status !== 'expired')}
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
