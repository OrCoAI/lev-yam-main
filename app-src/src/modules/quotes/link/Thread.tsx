// A conversation under a line, a clause or the whole quote. The customer's name is asked once
// and then remembered for the session. Typed text is always rendered as text.
import type { FormEvent } from 'react'
import { useT, type DictKey } from './i18n'
import { ChatIcon } from './icons'
import { useLink } from './store'
import { useWrite, WriteNote } from './WriteNote'
import type { Message } from './types'

/** Who wrote a message: the customer by the name they gave, or Lev Yam. */
export const authorOf = (m: Message, t: (key: DictKey) => string): string =>
  m.who === 'you' ? m.name || t('you') : t('levyam')

/** A thread holds a reply from Lev Yam the customer has not opened yet. */
export const hasNew = (list: readonly Message[] | undefined): boolean => !!list?.some((m) => m.isNew)

/** The "question or note" / "n messages" link that opens a thread. */
export function ThreadButton({ id }: { id: string }) {
  const { t } = useT()
  const { s, canWrite, act } = useLink()
  const list = s.threads[id] ?? []
  const open = s.open === id
  if (!canWrite && !list.length) return null
  return (
    <button className="link-btn" type="button" aria-expanded={open} onClick={() => act.toggleThread(id)}>
      <ChatIcon />
      <span>{list.length === 0 ? t('ask') : list.length === 1 ? t('comments1') : t('comments', { n: list.length })}</span>
      {hasNew(list) && !open && <span className="tag">{t('isNew')}</span>}
    </button>
  )
}

export function Thread({ id, placeholder }: { id: string; placeholder: string }) {
  const { t } = useT()
  const { s, canWrite, act } = useLink()
  const list = s.threads[id] ?? []
  const { sending, result, run } = useWrite()

  const submit = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    const form = e.currentTarget
    const data = new FormData(form)
    const text = String(data.get('text') ?? '').trim()
    const name = s.custName || String(data.get('name') ?? '').trim()
    if (!text || !name) return
    const r = await run(() => act.sendMessage(id, text, name))
    // what was typed stays until the message landed
    if (r === null) form.reset()
  }

  return (
    <div className="thread" id={`th-${id}`}>
      {list.map((m, i) => (
        <div key={i} className={m.who === 'you' ? 'msg you' : 'msg'}>
          <div className="msg-who">
            {authorOf(m, t)}
            {m.isNew && <span className="tag">{t('isNew')}</span>}
          </div>
          {m.text}
        </div>
      ))}
      {canWrite && (
        <form className="compose" onSubmit={submit}>
          <label className="sr" htmlFor={`tx-${id}`}>{placeholder}</label>
          <textarea id={`tx-${id}`} name="text" required maxLength={2000} placeholder={placeholder} />
          <div className="row">
            {s.custName ? (
              <span className="small soft grow">{t('asName', { n: s.custName })}</span>
            ) : (
              <input className="grow name-in" id={`nm-${id}`} name="name" placeholder={t('name')} aria-label={t('name')} maxLength={80} required />
            )}
            <button className="btn blue sm" type="submit" disabled={sending}>{sending ? t('sending') : t('send')}</button>
          </div>
          <WriteNote result={result} />
        </form>
      )}
    </div>
  )
}
