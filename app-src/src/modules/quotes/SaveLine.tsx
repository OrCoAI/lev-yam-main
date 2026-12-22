// The top line of a screen that saves as it goes (useSaveQueue): the way back — which asks first
// when a change could not be saved — what the writes are doing, and "try again".
import { Link } from 'react-router-dom'
import { useQT } from './i18n'
import type { SaveState } from './useSaveQueue'

export default function SaveLine<Row>({
  to,
  back,
  state: { save, pending, saved, saveError },
  busy = false,
  notSaved,
  saveFailed,
}: {
  to: string
  back: string
  state: SaveState<Row>
  /** the screen is replacing the row some other way (a build, a status change): no retry meanwhile */
  busy?: boolean
  /** the write failed and its changes are still on the screen, unsaved */
  notSaved: (why: string) => string
  /** the write failed and the screen shows what is stored */
  saveFailed: (why: string) => string
}) {
  const qt = useQT()
  return (
    <div className="qe-top">
      <Link
        to={to}
        className="ql-back"
        onClick={(e) => {
          // another screen: what is kept here, unsaved, would be dropped
          if (saveError?.kept && !window.confirm(qt.edLeaveUnsaved)) e.preventDefault()
        }}
      >
        → {back}
      </Link>
      <span className={saveError ? 'qe-save error' : 'qe-save'} role="status">
        {saveError ? (saveError.kept ? notSaved : saveFailed)(saveError.why) : pending ? qt.saving : saved ? qt.edSaved : ''}
      </span>
      {saveError?.kept && !pending && !busy && (
        <button type="button" className="btn-ghost qe-sm" onClick={() => save({})}>
          {qt.edRetry}
        </button>
      )}
    </div>
  )
}
