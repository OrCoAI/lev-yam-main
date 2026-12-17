// The phone dock, pinned to the bottom edge: the amount that matters now and the one action.
import { Cta } from './ActionCard'
import { Nis } from './format'
import { useDue } from './view'

export function Dock() {
  const due = useDue()
  return (
    <div className="wrap">
      <div className="dock-sum">
        <span>{due.dockLabel}</span>
        <b><Nis n={due.amount} /></b>
      </div>
      <Cta />
    </div>
  )
}
