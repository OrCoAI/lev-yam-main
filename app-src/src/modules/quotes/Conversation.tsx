// One conversation with the customer, as Lev Yam reads and answers it: the messages, the reply, and
// "handled". The שיחה tab (TalkTab) lists them all; the edit tab opens one under the line it is about
// (InlineThread), as the customer's page does. Every action is one database function that checks the
// permissions itself (66_quotes_comments.sql); after each the conversation is read again.
import { useState, type FormEvent, type ReactNode } from 'react'
import { getTalk, postReply, setThreadResolved, type OwnerTalk } from './api'
import { DbError } from './DbError'
import { useQT } from './i18n'
import { ChatIcon } from './link/icons'
import type { TalkThread } from './talk'

const REPLY_MAX = 2000

/** `at` is where it was asked for (a thread's anchor, …): its refusal is shown there. */
export type Run = (at: string, fn: () => Promise<void>) => Promise<boolean>

/** The replies being typed, by thread. */
export interface Drafts {
  of: Record<string, string>
  set: (anchor: string, text: string) => void
}

/** What both tabs share of the conversation's work: held by the quote screen, so going from one tab
 *  to the other loses no reply being typed, and a reply on its way is not sent twice. */
export interface Talking {
  busy: boolean
  error: { at: string; text: string } | null
  run: Run
  drafts: Drafts
}

/** One action at a time; a refusal is kept as the database said it, and the conversation is read
 *  again either way. `run` answers whether the action landed. */
export function useTalking(quoteId: string, onTalk: (t: OwnerTalk) => void): Talking {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<Talking['error']>(null)
  const [of, setOf] = useState<Record<string, string>>({})
  const run: Run = async (at, fn) => {
    setBusy(true)
    setError(null)
    let landed = true
    try {
      await fn()
    } catch (e) {
      landed = false
      setError({ at, text: e instanceof Error ? e.message : String(e) })
    }
    try {
      onTalk(await getTalk(quoteId))
    } catch {
      // the next ask reads it again
    }
    setBusy(false)
    return landed
  }
  return { busy, error, run, drafts: { of, set: (anchor, text) => setOf((d) => ({ ...d, [anchor]: text })) } }
}

interface ThreadProps {
  t: TalkThread
  quoteId: string
  /** may answer (quotes.manage) */
  canManage: boolean
  disabled: boolean
  run: Run
  drafts: Drafts
  /** another action, beside "send" */
  children?: ReactNode
}

export function ResolveButton({ t, quoteId, disabled, run }: Pick<ThreadProps, 't' | 'quoteId' | 'disabled' | 'run'>) {
  const qt = useQT()
  return (
    <button type="button" className="btn-ghost qe-sm" disabled={disabled} onClick={() => void run(t.anchor, () => setThreadResolved(quoteId, t.anchor, !t.resolved))}>
      {t.resolved ? qt.tkReopen : qt.tkResolve}
    </button>
  )
}

export function ThreadBody({ t, quoteId, canManage, disabled, run, drafts, children }: ThreadProps) {
  const qt = useQT()
  const draft = drafts.of[t.anchor] ?? ''
  const onDraft = (text: string) => drafts.set(t.anchor, text)
  const id = `tk-rp-${t.anchor}`
  // a handled thread takes no reply, but one being typed when it was handled is not lost
  const writes = canManage && (!t.resolved || draft !== '')
  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    const body = draft.trim()
    if (!body) return
    void run(t.anchor, async () => {
      await postReply(quoteId, t.anchor, body)
      // what was typed stays until the answer landed
      onDraft('')
    })
  }
  return (
    <>
      <div className="qe-thread">
        {t.msgs.map((m) => (
          <div key={m.id} id={`tkm-${m.id}`} className={m.side === 'owner' ? 'qe-msg us' : 'qe-msg'}>
            <div className="qe-msg-who">
              {m.side === 'owner' ? qt.tkLevYam : m.author_name}
              {m.isNew && <span className="badge qe-badge-new">{qt.tkNew}</span>}
            </div>
            {m.body}
          </div>
        ))}
      </div>
      {canManage && !writes && children && <div className="qe-row">{children}</div>}
      {writes && (
        <form className="qe-stack" onSubmit={submit}>
          <label className="qe-field" htmlFor={id}>
            {qt.tkReplyLabel}
            <textarea id={id} required maxLength={REPLY_MAX} rows={2} value={draft} onChange={(e) => onDraft(e.target.value)} />
          </label>
          <div className="qe-row">
            <button type="submit" className="btn-primary qe-sm" disabled={disabled}>
              {qt.tkSend}
            </button>
            {children}
          </div>
        </form>
      )}
    </>
  )
}

/** A thread folded under what it is about: how many messages, whether one is new, and on a tap the
 *  thread itself, answered in place. */
export function InlineThread({ t, quoteId, canManage, ready, talking }: { t: TalkThread; quoteId: string; canManage: boolean; ready: boolean; talking: Talking }) {
  const qt = useQT()
  const { busy, error, run, drafts } = talking
  const [open, setOpen] = useState(!!drafts.of[t.anchor])
  const disabled = !ready || busy
  return (
    <div className="qe-inline">
      <button type="button" className="qe-cbtn" data-new={t.newCount > 0 || undefined} aria-expanded={open} onClick={() => setOpen(!open)}>
        <ChatIcon />
        <span>{t.msgs.length === 1 ? qt.tkCount1 : qt.tkCount(t.msgs.length)}</span>
        {t.newCount > 0 && <span className="badge qe-badge-new">{qt.tkNew}</span>}
      </button>
      {open && (
        <div className="qe-stack">
          {error?.at === t.anchor && <DbError text={error.text} />}
          <ThreadBody t={t} quoteId={quoteId} canManage={canManage} disabled={disabled} run={run} drafts={drafts}>
            <ResolveButton t={t} quoteId={quoteId} disabled={disabled} run={run} />
          </ThreadBody>
        </div>
      )}
    </div>
  )
}
