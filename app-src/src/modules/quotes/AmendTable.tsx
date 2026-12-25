// What an update changes, before and after: on the card that asks for it and approves it, and on the
// paper kept beside the signed contract (in Hebrew there, whatever language the screen is in).
import type { ReactNode } from 'react'
import type { QuotesStrings } from './i18n'
import { Each, Nis, Num, Off } from './link/format'
import type { Amendment, AmendView } from './types'

const lineText = (l: AmendView['lines'][number], qt: QuotesStrings): ReactNode => (
  <>
    <Each qty={l.qty} price={l.price} />
    {l.disc && (
      <>
        {' '}
        · {qt.lineDisc} <Off d={l.disc} />
      </>
    )}
  </>
)

export default function AmendTable({ a, qt }: { a: Pick<Amendment, 'before' | 'after'>; qt: QuotesStrings }) {
  const { before, after } = a
  const rows: ReactNode[] = []
  const say = (label: string, was: ReactNode, now: ReactNode) =>
    rows.push(
      <tr key={rows.length}>
        <th scope="row">{label}</th>
        <td>{was}</td>
        <td>
          <b>{now}</b>
        </td>
      </tr>,
    )
  if (before.guests !== after.guests) say(qt.fact.guests, <Num>{before.guests || '—'}</Num>, <Num>{after.guests}</Num>)
  after.lines.forEach((l, i) => {
    const was = before.lines[i]
    if (was && JSON.stringify(was) !== JSON.stringify(l)) say(l.name, lineText(was, qt), lineText(l, qt))
  })
  // a waiver leaves the total alone: there the deposit is what changes
  if (before.total === after.total && before.deposit !== after.deposit) say(qt.pyDeposit, <Nis n={before.deposit} />, <Nis n={after.deposit} />)
  else say(qt.amTotal, <Nis n={before.total} />, <Nis n={after.total} />)
  return (
    <table className="am-table">
      <thead>
        <tr>
          <td />
          <th scope="col">{qt.amWas}</th>
          <th scope="col">{qt.amNow}</th>
        </tr>
      </thead>
      <tbody>{rows}</tbody>
    </table>
  )
}
