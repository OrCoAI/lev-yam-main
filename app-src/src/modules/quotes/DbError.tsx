import { useI18n } from '../../lib/i18n'
import { whyIn } from './link/store'

/** The database's reason, in the screen's language. */
export function DbError({ text }: { text: string }) {
  const { lang } = useI18n()
  return (
    <p className="qe-error" role="alert">
      {whyIn(lang, text)}
    </p>
  )
}
