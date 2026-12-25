// One of the three verticals (מקום / אוכל / תוכן): a tinted title with its brand icon and sum,
// then its lines, each with its own thread. `paper`: as the PDF prints it, the lines alone.
import { Fragment } from 'react'
import { Each, LineSum, Nis, Off } from './format'
import { useT } from './i18n'
import { IMG } from './icons'
import { lineAnchor, useLink } from './store'
import { Thread, ThreadButton } from './Thread'
import type { QuoteLine, QuoteVertical } from './types'

function Line({ line, paper }: { line: QuoteLine; paper: boolean }) {
  const { t, tn } = useT()
  const { s } = useLink()
  const meta = [
    line.desc,
    line.qty > 1 && <Each qty={line.qty} price={line.price} />,
    line.disc && <span className="line-off">{tn('lineOff', { d: <Off d={line.disc} /> })}</span>,
  ].filter(Boolean)
  const anchor = lineAnchor(line.id)
  return (
    <div className="line" id={paper ? undefined : `ln-${anchor}`}>
      <div className="line-top">
        <span className="line-name">{line.name}</span>
        <span className="line-total"><LineSum line={line} /></span>
      </div>
      {meta.length > 0 && (
        <div className="line-meta">
          {meta.map((m, i) => (
            <Fragment key={i}>
              {i > 0 && ' · '}
              {m}
            </Fragment>
          ))}
        </div>
      )}
      {!paper && <ThreadButton id={anchor} />}
      {!paper && s.open === anchor && <Thread id={anchor} placeholder={t('write')} />}
    </div>
  )
}

export function Vertical({ vertical, paper = false }: { vertical: QuoteVertical; paper?: boolean }) {
  const { lang } = useT()
  const { tot } = useLink()
  return (
    <section className="sheet vert" data-v={vertical.key}>
      <div className="vert-h">
        <img className="vert-i" src={IMG[vertical.key]} alt="" />
        <h3>{vertical[lang]}</h3>
        <span className="vert-sum"><Nis n={tot.byVertical[vertical.key] ?? 0} /></span>
      </div>
      {vertical.lines.map((l) => (
        <Line key={l.id} line={l} paper={paper} />
      ))}
    </section>
  )
}
