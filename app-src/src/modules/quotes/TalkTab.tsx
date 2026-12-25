// The quote screen's שיחה tab (66_quotes_comments.sql): what the customer wrote on the link and
// asked to change, from the owner's approved mock. The change requests first, each beside the
// value it would replace; then the open threads, each under what it is about, with a way there and a
// reply; the handled ones last. Accepting a request writes the detail into the quote (the customer
// sees it in the next published version); declining changes nothing.
import { useEffect, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { decideRequest, setThreadResolved, type OwnerTalk } from './api'
import { FACT_COL, type VerticalContent } from './content'
import type { Clause } from './contract'
import { ResolveButton, ThreadBody, type Run, type Talking } from './Conversation'
import { DbError } from './DbError'
import { factValue, requestValue } from './factview'
import { useQT } from './i18n'
import { Each, Off } from './link/format'
import { ChatIcon } from './link/icons'
import { reveal, type Focus } from './reveal'
import { firstWaiting, REQUESTS, type TalkThread } from './talk'
import type { ChangeRequestRow, QuoteRow, RequestField } from './types'

export interface TalkProps {
  row: QuoteRow
  content: VerticalContent
  /** the contract's clauses, for a thread on one of them */
  clauses: Clause[]
  talk: OwnerTalk
  threads: TalkThread[]
  /** may answer and decide (quotes.manage) */
  canManage: boolean
  /** none of the screen's own writes is on its way, so a decision cannot cross one */
  ready: boolean
  talking: Talking
  /** what to bring into view when the tab opens */
  focus: Focus | null
  /** to a line, on the edit tab */
  onLine: (id: string) => void
  /** the quote as stored after a request was accepted, the detail that changed, and its value on
   *  the screen when "accept" was tapped */
  onAccepted: (q: QuoteRow, field: RequestField, before: QuoteRow[keyof QuoteRow]) => void
}

export default function TalkTab({ row, content, clauses, talk, threads, canManage, ready, talking, focus, onLine, onAccepted }: TalkProps) {
  const qt = useQT()
  const { busy, error, drafts } = talking
  const [done, setDone] = useState('')
  const run: Run = (at, fn) => {
    setDone('')
    return talking.run(at, fn)
  }

  useEffect(() => {
    if (!focus) return
    const to = focus.to ?? firstWaiting(talk, threads)
    // in a long thread, the message itself
    const fresh = threads.find((t) => t.anchor === to)?.msgs.find((m) => m.isNew)
    if (to) reveal(fresh ? `tkm-${fresh.id}` : `tk-${to}`)
    // where the jump was to, not where a later message would lead
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [focus])

  const decide = async (r: ChangeRequestRow, accept: boolean) => {
    const before = row[FACT_COL[r.field]]
    const landed = await run(REQUESTS, async () => {
      const q = await decideRequest(r.id, accept)
      if (accept) onAccepted(q, r.field, before)
    })
    if (landed) setDone(accept ? qt.tkAccepted : qt.tkDeclined)
  }

  // one marked handled on another screen stays in its place while a reply to it is being typed here
  const isOpen = (t: TalkThread) => !t.resolved || !!drafts.of[t.anchor]
  const open = threads.filter(isOpen)
  const handled = threads.filter((t) => !isOpen(t))
  const unresolved = open.filter((t) => !t.resolved)
  const canAct = canManage && ready && !busy
  const card = (t: TalkThread) => (
    <section key={t.anchor} className="qe-card qe-stack" id={`tk-${t.anchor}`}>
      <div className="qe-h-row">
        <About t={t} quoteId={row.id} content={content} clauses={clauses} onLine={onLine} />
        {canManage && <ResolveButton t={t} quoteId={row.id} disabled={!canAct} run={run} />}
      </div>
      {error?.at === t.anchor && <DbError text={error.text} />}
      <ThreadBody t={t} quoteId={row.id} canManage={canManage} disabled={!canAct} run={run} drafts={drafts} />
    </section>
  )

  return (
    <>
      {done && <div className="qe-note ok">{done}</div>}
      {error && !threads.some((t) => t.anchor === error.at) && <DbError text={error.text} />}
      {talk.requests.length > 0 && (
        <section className="qe-card qe-stack" id={`tk-${REQUESTS}`}>
          <h2 className="qe-h">{qt.tkRequests}</h2>
          {talk.requests.map((r) => (
            <div key={r.id} className="qe-req">
              <span>
                <b>{qt.fact[r.field]}</b>: {factValue(r.field, row)} ← {requestValue(r.field, r.value_a, r.value_b)}
              </span>
              {canManage && (
                <span className="qe-row">
                  <button type="button" className="btn-primary qe-sm" disabled={!canAct} onClick={() => void decide(r, true)}>
                    {qt.tkAccept}
                  </button>
                  <button type="button" className="btn-ghost qe-sm" disabled={!canAct} onClick={() => void decide(r, false)}>
                    {qt.tkDecline}
                  </button>
                </span>
              )}
            </div>
          ))}
          {canManage && !ready && <span className="qe-hint">{qt.shWaitSave}</span>}
        </section>
      )}
      {open.length === 0 && talk.requests.length === 0 && (
        <section className="qe-card">
          <p className="qe-hint">{threads.length ? qt.tkEmpty : qt.tkNothing}</p>
        </section>
      )}
      {open.length > 0 && (
        <div className="qe-h-row qe-grp">
          <h2 className="qe-h">{qt.tkOpen}</h2>
          {canManage && unresolved.length > 0 && (
            <button
              type="button"
              className="btn-ghost qe-sm"
              disabled={!canAct}
              onClick={() =>
                void run('all', async () => {
                  // the threads on the screen; one that began meanwhile stays open
                  const ends = await Promise.allSettled(unresolved.map((t) => setThreadResolved(row.id, t.anchor, true)))
                  const refused = ends.find((e) => e.status === 'rejected')
                  if (refused) throw refused.reason
                })
              }
            >
              {qt.tkResolveAll}
            </button>
          )}
        </div>
      )}
      {open.map(card)}
      {handled.length > 0 && <h2 className="qe-h qe-grp">{qt.tkHandled}</h2>}
      {handled.map(card)}
    </>
  )
}

/** What a thread is about: the line or the clause it was written under, what that says, and a way to it. */
function About({ t, quoteId, content, clauses, onLine }: { t: TalkThread; quoteId: string; content: VerticalContent; clauses: Clause[]; onLine: (id: string) => void }) {
  const qt = useQT()
  const about = (title: string, more: ReactNode) => (
    <div className="qe-about">
      <h3 className="qe-h">
        <ChatIcon />
        {title}
      </h3>
      {more}
    </div>
  )
  const line = content.items.find((l) => l.id === t.lineId)
  if (line) {
    return about(
      `${qt.vertical[line.vertical]} · ${line.name}`,
      <>
        <p className="qe-hint">
          <Each qty={line.qty} price={line.price} />
          {line.disc && <> · {qt.lineDisc} <Off d={line.disc} /></>}
          {line.desc && <> · {line.desc}</>}
        </p>
        <button type="button" className="qe-to" onClick={() => onLine(line.id)}>
          {qt.tkToLine} ‹
        </button>
      </>,
    )
  }
  const at = clauses.findIndex((c) => c.id === t.clauseId)
  if (at >= 0) {
    return about(
      qt.tkClauseOf(at + 1, clauses[at].title),
      <>
        <p className="qe-hint qe-clamp">{clauses[at].text}</p>
        <Link className="qe-to" to={`/quotes/${quoteId}/contract`} state={{ clause: clauses[at].id }}>
          {qt.tkToClause} ‹
        </Link>
      </>,
    )
  }
  const [title, hint] = t.lineId !== null ? [qt.tkGone, qt.tkGoneHint] : t.clauseId !== null ? [qt.tkClause, qt.tkClauseGone] : [qt.tkGeneral, qt.tkGeneralHint]
  return about(title, <p className="qe-hint">{hint}</p>)
}
