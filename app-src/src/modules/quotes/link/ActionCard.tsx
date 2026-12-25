// The raised card: what to do now, how much it costs, the one action. Also the pieces the
// dock, the price summary and the approval sheet share with it (the action button, a payment
// row, the quote's two payments).
import type { ReactNode } from 'react'
import { Nis, Num, WaLink } from './format'
import { useT, type DictKey } from './i18n'
import { FwdIcon, TickIcon } from './icons'
import { useLink } from './store'
import { hasNew } from './Thread'
import type { FactKey, View } from './types'
import { hasDeposit, useDue, usePayLines, useSteps } from './view'

/** What the card's WhatsApp button has already typed, per step: the one thing the customer comes to ask. */
const WA_CTA: Record<'signed' | 'deposit' | 'paid' | 'expired', readonly [text: DictKey, label: DictKey]> = {
  signed: ['waPay', 'payWa'],
  deposit: ['waBalance', 'payWa'],
  paid: ['waAskContract', 'writeWa'],
  expired: ['waExtend', 'askExtend'],
}

/** Where the open quote stands for the customer, as the function's answer has it: their approval
 *  is in and Lev Yam's is not yet; they can approve here; or the page cannot take it (WhatsApp). */
type QuoteStep = 'waitUs' | 'approve' | 'wa'
const quoteStep = (you: boolean, canApprove: boolean): QuoteStep => (you ? 'waitUs' : canApprove ? 'approve' : 'wa')

/** The page's single action. Payment happens outside the page, so after signing it is WhatsApp —
 *  and so is approving when the page cannot take it (the function's answer says whether it can),
 *  and so is the wait for Lev Yam once the customer has approved. */
export function Cta({ wide = false }: { wide?: boolean }) {
  const { t } = useT()
  const { s, q, tot, canApprove, act } = useLink()
  const cls = `btn cta${wide ? ' wide' : ''}`
  if (s.view === 'quote') {
    const step = quoteStep(s.agreement.you, canApprove)
    if (step === 'approve') {
      return (
        <button className={cls} type="button" onClick={act.openApprove}>
          {t('approveCta')}
          <FwdIcon />
        </button>
      )
    }
    return (
      <WaLink className={cls} text={t(step === 'waitUs' ? 'waWaitUs' : 'waApprove', { n: q.number, v: q.version })}>
        {t(step === 'waitUs' ? 'writeWa' : 'approveWa')}
      </WaLink>
    )
  }
  if (s.view === 'contract') {
    return (
      <button className={cls} type="button" onClick={act.toSign}>
        {t('signFirst')}
        <FwdIcon />
      </button>
    )
  }
  const [text, label] = WA_CTA[s.view]
  return (
    <WaLink className={cls} text={t(s.view === 'deposit' && !hasDeposit(tot, s.payment) ? 'waFull' : text, { n: q.number })}>
      {t(label)}
    </WaLink>
  )
}

export function PayRow({ label, n }: { label: ReactNode; n: number }) {
  return (
    <div className="pay-row">
      <span>{label}</span>
      <span className="v"><Nis n={n} /></span>
    </div>
  )
}

/** The quote's payments as agreed (usePayLines). */
export function PayRows() {
  return usePayLines().map((row) => <PayRow key={row.key} label={row.label} n={row.n} />)
}

function Ok({ children }: { children: ReactNode }) {
  return (
    <li className="ok">
      <i><TickIcon /></i>
      {children}
    </li>
  )
}

function Waiting({ children }: { children: ReactNode }) {
  return (
    <li>
      <i />
      {children}
    </li>
  )
}

/** The card's title and body in each state. Only the expired title has a slot: the date the quote ran out. */
const NOW: Record<View, readonly [title: DictKey, body: DictKey | null]> = {
  // the title says it all: the lines below offer their own "question or note"
  quote: ['nowQuoteT', null],
  contract: ['nowContractT', 'nowContractB'],
  signed: ['nowSignedT', 'nowSignedB'],
  deposit: ['nowDepositT', 'nowDepositB'],
  paid: ['nowPaidT', 'nowPaidB'],
  expired: ['nowExpiredT', 'nowExpiredB'],
}

/** The open quote's title and body, by where it stands. */
const NOW_QUOTE: Record<QuoteStep, readonly [title: DictKey, body: DictKey | null]> = {
  approve: NOW.quote,
  waitUs: ['nowWaitUsT', 'nowWaitUsB'],
  wa: ['nowQuoteT', 'nowQuoteBWa'],
}

export function ActionCard() {
  const { t, tn } = useT()
  const { s, q, tot, isDemo, canWrite, canApprove, isSigned, updated, label, act } = useLink()
  const due = useDue()
  const steps = useSteps()
  const v = s.view
  const { us, you } = s.agreement
  const [title, body] = v === 'quote' ? NOW_QUOTE[quoteStep(you, canApprove)]
    // more to pay after all was received, or a waived deposit: said by what is left, not by the deposit
    : v === 'deposit' && s.payment?.extra ? (['nowMoreT', 'nowSignedB'] as const)
    : v === 'deposit' && !hasDeposit(tot, s.payment) ? (['nowFullT', 'nowFullB'] as const)
    : v === 'expired' && you ? (['nowExpiredT', 'nowExpiredYouB'] as const) : NOW[v]
  // Lev Yam's signature joins the customer's only if one was saved then; a paper copy carries both
  const alone = s.signed?.method === 'owner'
  const bothSigned = isDemo || s.signed?.method === 'paper' || !!s.signed?.us

  const fresh = canWrite ? Object.keys(s.threads).filter((id) => hasNew(s.threads[id])) : []
  const pending = Object.keys(s.requests) as FactKey[]

  return (
    <section className="now" data-tone={v === 'expired' ? 'warm' : ''}>
      <div className="now-top">
        <span className="eyebrow">{v === 'paid' ? t('stepsDone') : t('stepOf', { n: steps.now + 1, m: steps.labels.length })}</span>
        <h2>{tn(title, { d: <Num>{q.validUntil}</Num> })}</h2>
        {body && <p>{isSigned && alone && `${t('aloneOk')}. `}{t(body)}{isSigned && ` ${t('signedKeep')}`}</p>}
        {updated && canWrite && (
          <div className="notice" role="status">
            <span className="dot" />
            <span>{t('updatedNote')}</span>
          </div>
        )}
        {isSigned && s.payment?.update && (
          <p className="small soft valid">
            {tn(s.payment.update.guests ? 'updateLine' : 'updateLineBare', { d: <Num>{s.payment.update.d}</Num>, g: <Num>{s.payment.update.guests}</Num>, a: <Nis n={s.payment.total ?? tot.total} /> })}
          </p>
        )}
        {v === 'quote' && q.validUntil && <p className="small soft valid">{tn('validLine', { d: <Num>{q.validUntil}</Num> })}</p>}
        {fresh.map((id) => (
          <button key={id} className="notice" type="button" onClick={() => act.gotoThread(id)}>
            <span className="dot" />
            <span>{t('newReply', { l: label(id) })}</span>
            <FwdIcon />
          </button>
        ))}
        {v === 'quote' && pending.length > 0 && (
          <div className="notice">
            <span className="dot" />
            <span>{t('pendingReq', { l: pending.map((k) => t(k)).join(', ') })}</span>
          </div>
        )}
      </div>
      <div className="now-body">
        <div>
          <div className="amt-row">
            <span className="amt-lab">{due.label}</span>
            <span className="amt"><Nis n={due.amount} /></span>
          </div>
          <p className="amt-sub">{due.sub}</p>
        </div>
        {due.rows.length > 0 && (
          <div className="pay">
            {due.rows.map((row) => (
              <PayRow key={row.key} label={row.label} n={row.n} />
            ))}
          </div>
        )}
        <div className="desk-cta">
          <Cta wide />
        </div>
        {/* Before the quote is agreed the ticks say who has approved it, as the function's answer has it,
            in either order. Publishing is not an approval. */}
        {(isSigned || v === 'contract' || canApprove || you || (us && v === 'quote')) && (
          <ul className="oks">
            {v === 'contract' ? (
              <Ok>{t('bothOk')}</Ok>
            ) : isSigned ? (
              <>
                <Ok>{t(alone ? 'sSigned' : bothSigned ? 'bothSigned' : 'youSigned')}</Ok>
                {v === 'paid' ? <Ok>{t('paidOk')}</Ok> : v === 'deposit' && hasDeposit(tot, s.payment) && <Ok>{t('depositOk')}</Ok>}
              </>
            ) : (
              <>
                {us ? <Ok>{t('usOk')}</Ok> : <Waiting>{t('usWait')}</Waiting>}
                {you ? <Ok>{t('youOk')}</Ok> : <Waiting>{t('yourOk')}</Waiting>}
              </>
            )}
          </ul>
        )}
      </div>
    </section>
  )
}
