// What was agreed after the signing, on paper beside the signed contract (ADR 0100): the contract is
// printed as it was signed, and each approved update after it — its day, what it changed, and how the
// customer agreed. In Hebrew, like the contract.
import AmendTable from './AmendTable'
import { quotesStrings } from './i18n'
import { dmy, Num } from './link/format'
import { SheetFoot, SheetHead } from './QuoteSheet'
import type { Amendment, ContractRow } from './types'
import { israelDay } from './useToday'

const qt = quotesStrings('he')

/** The updates that belong beside a signed contract, the first one first. */
export const addenda = (list: Amendment[]): Amendment[] => list.filter((a) => a.state === 'approved' && a.afterSigning).reverse()

const dayOf = (a: Amendment) => dmy(israelDay(a.decidedAt ?? a.at))

export default function AddendumSheet({ list, row }: { list: Amendment[]; row: ContractRow }) {
  return (
    <div className="qs-wrap cs-wrap">
      <article className="qs cs" lang="he" dir="rtl">
        <div className="qs-top" />
        <div className="qs-body">
          <SheetHead title={qt.adTitle} number={row.contract_number} date={dayOf(list[list.length - 1])} />
          <p className="cs-parties">{qt.adText}</p>
          {list.map((a) => (
            <section key={a.id} className="cs-sect am-paper">
              <h2 className="cs-h">
                {a.kind === 'final' ? qt.amFinal : qt.amWaive} · {qt.adOn}
                <Num>{dayOf(a)}</Num>
              </h2>
              <AmendTable a={a} qt={qt} />
              {a.customerOk && (
                <p>
                  {qt.amAgreed}: {a.customerOk}
                </p>
              )}
            </section>
          ))}
        </div>
        <SheetFoot />
      </article>
    </div>
  )
}
