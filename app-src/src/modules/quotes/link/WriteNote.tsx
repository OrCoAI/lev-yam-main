// What a write that did not land says, under its form: the dictionary's sentence, or the
// database's own reason in the page's language. Nothing when it landed.
import { useState } from 'react'
import { useT } from './i18n'
import { whyIn, type WriteResult } from './store'

/** One write at a time from a form: whether one is on its way, and what the last one said
 *  (`clear` takes it back once the form is edited).
 *  `run` answers undefined when a write was still on its way and this one was not sent. */
export function useWrite() {
  const [sending, setSending] = useState(false)
  const [result, setResult] = useState<WriteResult>(null)
  const run = async (w: () => Promise<WriteResult>): Promise<WriteResult | undefined> => {
    if (sending) return undefined
    setSending(true)
    setResult(null)
    const r = await w()
    setSending(false)
    setResult(r)
    return r
  }
  return { sending, result, run, clear: () => setResult(null) }
}

export function WriteNote({ result }: { result: WriteResult }) {
  const { t, lang } = useT()
  if (result === null) return null
  return (
    <span className="small sign-hint" role="alert">
      {typeof result === 'string' ? t(result) : whyIn(lang, result.why)}
    </span>
  )
}
