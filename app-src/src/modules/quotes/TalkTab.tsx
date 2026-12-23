// The quote screen's שיחה tab (66_quotes_comments.sql): what the customer wrote on the link and
// asked to change, from the owner's approved mock. The change requests first, each beside the
// value it would replace; then the open threads, each with a reply; the handled ones last.
// Accepting a request writes the detail into the quote (the customer sees it in the next
// published version); declining changes nothing. Every action is one database function that
// checks the permissions itself; after each the tab reads the conversation again.
import { useEffect, useState, type FormEvent } from 'react'
import { decideRequest, getTalk, postReply, setThreadResolved, type OwnerTalk } from './api'
import { FACT_COL, type VerticalContent } from './content'
import { factValue, requestValue } from './factview'
import { useQT } from './i18n'
import { ChatIcon } from './link/icons'
import type { TalkThread } from './talk'
import type { ChangeRequestRow, QuoteRow, RequestField } from './types'

const REPLY_MAX = 2000

export interface TalkProps {
  row: QuoteRow
  content: VerticalContent
  talk: OwnerTalk
  threads: TalkThread[]
  /** may answer and decide (quotes.manage) */
  canManage: boolean
  /** none of the screen's own writes is on its way, so a decision cannot cross one */
  ready: boolean
  /** the thread to bring into view when the tab opens (a jump from a line) */
  focus: string | null
  onTalk: (t: OwnerTalk) => void
  /** the quote as stored after a request was accepted, the detail that changed, and its value on
   *  the screen when "accept" was tapped */
  onAccepted: (q: QuoteRow, field: RequestField, before: QuoteRow[keyof QuoteRow]) => void
}

export default function TalkTab({ row, content, talk, threads, canManage, ready, focus, onTalk, onAccepted }: TalkProps) {
  const qt = useQT()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [done, setDone] = useState('')
  // the replies being typed, by thread: the tab reads itself again while they are
  const [drafts, setDrafts] = useState<Record<string, string>>({})

  useEffect(() => {
    if (focus) document.getElementById(`tk-${focus}`)?.scrollIntoView({ block: 'center' })
  }, [focus])

  /** One action at a time; a refusal is shown as the database said it, and the tab reads again. */
  const run = async (fn: () => Promise<void>, after = '') => {
    setBusy(true)
    setError('')
    setDone('')
    try {
      await fn()
      setDone(after)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
    try {
      onTalk(await getTalk(row.id))
    } catch {
      // the next visit to the tab reads it again
    }
    setBusy(false)
  }

  const decide = (r: ChangeRequestRow, accept: boolean) => {
    const before = row[FACT_COL[r.field]]
    return run(async () => {
      const q = await decideRequest(r.id, accept)
      if (accept) onAccepted(q, r.field, before)
    }, accept ? qt.tkAccepted : qt.tkDeclined)
  }

  const title = (t: TalkThread): string => {
    if (t.anchor === 'general') return qt.tkGeneral
    if (t.anchor.startsWith('clause:')) return qt.tkClause
    const line = content.items.find((l) => l.id === t.lineId)
    return line ? `${qt.vertical[line.vertical]} · ${line.name}` : qt.tkGone
  }

  // one marked handled on another screen stays in its place while a reply to it is being typed here
  const isOpen = (t: TalkThread) => !t.resolved || !!drafts[t.anchor]
  const open = threads.filter(isOpen)
  const handled = threads.filter((t) => !isOpen(t))
  const canAct = canManage && ready && !busy
  const card = (t: TalkThread) => (
    <ThreadCard
      key={t.anchor}
      t={t}
      title={title(t)}
      canManage={canManage}
      disabled={!canAct}
      run={run}
      quoteId={row.id}
      draft={drafts[t.anchor] ?? ''}
      onDraft={(text) => setDrafts((d) => ({ ...d, [t.anchor]: text }))}
    />
  )

  return (
    <>
      {done && <div className="qe-note ok">{done}</div>}
      {error && <div className="qe-note">{error}</div>}
      {talk.requests.length > 0 && (
        <section className="qe-card qe-stack" id="tk-requests">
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
      {open.map(card)}
      {handled.length > 0 && <h2 className="qe-h qe-grp">{qt.tkHandled}</h2>}
      {handled.map(card)}
    </>
  )
}

function ThreadCard({
  t,
  title,
  quoteId,
  canManage,
  disabled,
  run,
  draft,
  onDraft,
}: {
  t: TalkThread
  title: string
  quoteId: string
  canManage: boolean
  disabled: boolean
  run: (fn: () => Promise<void>, after?: string) => Promise<void>
  draft: string
  onDraft: (text: string) => void
}) {
  const qt = useQT()
  const id = `tk-rp-${t.anchor}`

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    const body = draft.trim()
    if (!body) return
    void run(async () => {
      await postReply(quoteId, t.anchor, body)
      // what was typed stays until the answer landed
      onDraft('')
    })
  }

  return (
    <section className="qe-card qe-stack" id={`tk-${t.anchor}`}>
      <div className="qe-h-row">
        <h3 className="qe-h">
          <ChatIcon />
          {title}
        </h3>
        {canManage && (
          <button type="button" className="btn-ghost qe-sm" disabled={disabled} onClick={() => void run(() => setThreadResolved(quoteId, t.anchor, !t.resolved))}>
            {t.resolved ? qt.tkReopen : qt.tkResolve}
          </button>
        )}
      </div>
      <div className="qe-thread">
        {t.msgs.map((m) => (
          <div key={m.id} className={m.side === 'owner' ? 'qe-msg us' : 'qe-msg'}>
            <div className="qe-msg-who">
              {m.side === 'owner' ? qt.tkLevYam : m.author_name}
              {m.isNew && <span className="badge qe-badge-new">{qt.tkNew}</span>}
            </div>
            {m.body}
          </div>
        ))}
      </div>
      {canManage && (!t.resolved || draft) && (
        <form className="qe-stack" onSubmit={submit}>
          <label className="qe-field" htmlFor={id}>
            {qt.tkReplyLabel}
            <textarea id={id} required maxLength={REPLY_MAX} rows={2} value={draft} onChange={(e) => onDraft(e.target.value)} />
          </label>
          <div className="qe-row">
            <button type="submit" className="btn-primary qe-sm" disabled={disabled}>
              {qt.tkSend}
            </button>
          </div>
        </form>
      )}
    </section>
  )
}
