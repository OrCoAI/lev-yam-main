// The two pills every quote carries: where it stands, and whose turn it is.
import { useQT } from './i18n'
import type { NextStep, Stage } from './types'

export function StagePill({ stage }: { stage: Stage }) {
  return (
    <span className="q-pill" data-s={stage}>
      {useQT().stage[stage]}
    </span>
  )
}

export function TurnPill({ next }: { next: NextStep }) {
  return (
    <span className="q-turn" data-w={next.who} data-late={next.late || undefined}>
      {useQT().turn[next.who]}
    </span>
  )
}

/** The step's name, and that it is late. */
export function StepTitle({ next }: { next: NextStep }) {
  const qt = useQT()
  return (
    <>
      {qt.step[next.step].title}
      {next.late && <span className="q-late"> · {qt.late}</span>}
    </>
  )
}

/** How many things from the customer wait; nothing when none do. */
export function NewPill({ next }: { next: NextStep }) {
  const qt = useQT()
  return next.unseen > 0 ? <span className="q-new">{qt.newFrom(next.unseen)}</span> : null
}

/** The customer has another version than Lev Yam sees; nothing when they have the same. */
export function GapPill({ next }: { next: NextStep }) {
  const qt = useQT()
  return next.gap && <span className="q-gap">{qt.gapPill[next.gap]}</span>
}

/** The step on one line: whose turn, and what. */
export function StepLine({ next }: { next: NextStep }) {
  return (
    <span className="q-step">
      <TurnPill next={next} />
      <span>
        <StepTitle next={next} />
      </span>
    </span>
  )
}
