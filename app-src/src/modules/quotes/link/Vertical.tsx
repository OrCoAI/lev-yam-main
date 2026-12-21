// One of the three verticals (מקום / אוכל / תוכן): a tinted title with its brand icon and sum,
// then its lines, each with its own thread. `paper`: as the PDF prints it, the lines alone.
import { money, Nis, Num } from './format'
import { useT } from './i18n'
import { IMG } from './icons'
import { useLink } from './store'
import { Thread, ThreadButton } from './Thread'
import { lineTotal } from './totals'
import type { QuoteLine, QuoteVertical } from './types'

function Line({ line, paper }: { line: QuoteLine; paper: boolean }) {
  const { t } = useT()
  const { s } = useLink()
  const each = line.qty > 1 ? <Num>{line.qty} × ₪{money(line.price)}</Num> : null
  return (
    <div className="line" id={paper ? undefined : `ln-${line.id}`}>
      <div className="line-top">
        <span className="line-name">{line.name}</span>
        <span className="line-total"><Nis n={lineTotal(line)} /></span>
      </div>
      {(line.desc || each) && (
        <div className="line-meta">
          {line.desc}
          {line.desc && each ? ' · ' : ''}
          {each}
        </div>
      )}
      {!paper && <ThreadButton id={line.id} />}
      {!paper && s.open === line.id && <Thread id={line.id} placeholder={t('write')} />}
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
