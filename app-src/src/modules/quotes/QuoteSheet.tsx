// A vertical quote as a document: the A4 sheet the document tab shows and "PDF / הדפסה" prints.
// Its type scales with its own width (quote-editor.css), so the screen preview and the paper are
// one layout. A long quote grows past one page; a block is never cut across two. The document is
// written in Hebrew whatever language the screen is in, with the customer page's own wording.
import { linesOf, vatPercent } from './content'
import type { VerticalContent } from './content'
import { quotesStrings } from './i18n'
import { dmy, Each, LineSum, Minus, Nis, Num, Off, WA_DISPLAY } from './link/format'
import { translate } from './link/i18n'
import type { DictKey } from './link/i18n'
import { ChatIcon, IMG, LOGO, LOGO_PAPER, MailIcon, Wave } from './link/icons'
import type { Totals } from './link/totals'
import { VERTICALS } from './types'
import type { QuoteRow } from './types'

const t = (key: DictKey, vars?: Record<string, string | number>) => translate('he', key, vars)
const AREA = quotesStrings('he').vertical

/** The letterhead every printed document opens with: the logo, and the document's name, number and date. */
export function SheetHead({ title, number, date }: { title: string; number: string; date: string }) {
  return (
    <header className="qs-head">
      <div className="qs-brand">
        <img src={LOGO_PAPER} alt="" />
        <div>
          <p className="qs-name">לב ים</p>
          <p className="qs-tag">{t('tag')}</p>
        </div>
      </div>
      <div className="qs-title">
        <b>{title}</b>
        <Wave />
        <Num>{number}</Num>
        {date && <Num>{date}</Num>}
      </div>
    </header>
  )
}

/** The foot every printed document closes with: how to reach Lev Yam. */
export function SheetFoot() {
  return (
    <footer className="qs-foot">
      <div className="qs-foot-b">
        <img src={LOGO} alt="" />
        לב ים
      </div>
      <div className="qs-foot-c">
        <span>
          <ChatIcon />
          <Num>{WA_DISPLAY}</Num>
        </span>
        <span>
          <MailIcon />
          <Num>info@levyam.com</Num>
        </span>
      </div>
    </footer>
  )
}

/** the quote's columns the sheet prints: a quote row, or the copy a contract keeps as its appendix */
export type SheetQuote = Pick<QuoteRow, 'quote_number' | 'issue_date' | 'customer_name' | 'event_type' | 'event_date' | 'hours' | 'guests'>

export default function QuoteSheet({ row, content, totals }: { row: SheetQuote; content: VerticalContent; totals: Totals }) {
  const client: [label: string, value: string, ltr: boolean][] = [
    [t('customer'), row.customer_name, false],
    [t('type'), row.event_type, false],
    [t('date'), row.event_date ? dmy(row.event_date) : '', true],
    [t('hours'), row.hours, true],
    [t('guests'), row.guests, true],
  ]
  return (
    <div className="qs-wrap">
      <article className="qs" lang="he" dir="rtl">
        <div className="qs-top" />
        <div className="qs-body">
          <SheetHead title={t('quote')} number={row.quote_number} date={dmy(row.issue_date)} />

          <div className="qs-client">
            <img src={IMG.details} alt="" />
            {client.map(
              ([label, value, ltr]) =>
                value && (
                  <div key={label}>
                    <small>{label}</small>
                    <b>{ltr ? <Num>{value}</Num> : value}</b>
                  </div>
                ),
            )}
          </div>

          {VERTICALS.map((v) => {
            const lines = linesOf(content, v)
            return lines.length === 0 ? null : (
              <section key={v} className="qs-v" data-v={v}>
                <div className="qs-vh">
                  <img src={IMG[v]} alt="" />
                  <span>{AREA[v]}</span>
                  <Nis n={totals.byVertical[v]} />
                </div>
                <table className="qs-table">
                  <tbody>
                    {lines.map((l) => (
                      <tr key={l.id}>
                        <td>
                          <div className="qs-ln">
                            <b>{l.name}</b>
                            {l.desc && <small>{l.desc}</small>}
                            {l.disc && (
                              <small className="line-off">
                                {t('lineOff')} <Off d={l.disc} />
                              </small>
                            )}
                          </div>
                        </td>
                        <td>
                          <Each qty={l.qty} price={l.price} />
                        </td>
                        <td>
                          <LineSum line={l} />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </section>
            )
          })}

          <div className="qs-end">
            <section className="qs-sum">
              <div className="qs-sum-h">
                <span>{t('summary')}</span>
                <Wave />
              </div>
              <div className="qs-sum-g">
                <div className="qs-sum-r">
                  {VERTICALS.map((v) => (
                    <div key={v}>
                      <span>{AREA[v]}</span>
                      <Nis n={totals.byVertical[v]} />
                    </div>
                  ))}
                </div>
                <div className="qs-sum-r">
                  {totals.discount > 0 && (
                    <>
                      <div>
                        <span>{t('subtotal')}</span>
                        <Nis n={totals.subtotal} />
                      </div>
                      <div>
                        <span>{t('discount', { p: content.discountPct })}</span>
                        <Minus n={totals.discount} />
                      </div>
                    </>
                  )}
                  <div>
                    <span>{t('before')}</span>
                    <Nis n={totals.net} />
                  </div>
                  {content.tweaks.showVat && (
                    <div>
                      <span>{t('vat', { p: vatPercent(content.vatRate) })}</span>
                      <Nis n={totals.vat} />
                    </div>
                  )}
                </div>
              </div>
              <div className="qs-tot">
                <span>{t('total')}</span>
                <Nis n={totals.total} />
              </div>
              <div className="qs-sum-p">
                {totals.deposit > 0 && (
                  <span>
                    {t('depositLab', { p: content.depositPct })} <b><Nis n={totals.deposit} /></b>
                  </span>
                )}
                <span>
                  {t('balanceNow')} <b><Nis n={totals.balance} /></b>
                </span>
              </div>
            </section>

            {(content.terms || content.cancellation) && (
              <div className="qs-fine">
                {content.terms && (
                  <div>
                    <h3>{t('terms')}</h3>
                    <p>{content.terms}</p>
                  </div>
                )}
                {content.cancellation && (
                  <div>
                    <h3>{t('cancel')}</h3>
                    <p>{content.cancellation}</p>
                  </div>
                )}
              </div>
            )}
          </div>
        </div>
        <SheetFoot />
      </article>
    </div>
  )
}
