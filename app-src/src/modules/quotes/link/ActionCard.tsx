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
import { currentStep, useDue, usePayLines } from './view'

/** What the card's WhatsApp button has already typed, per step: the one thing the customer comes to ask. */
const WA_CTA: Record<'signed' | 'deposit' | 'expired', DictKey> = { signed: 'waPay', deposit: 'waBalance', expired: 'waExtend' }

/** Where the open quote stands for the customer, as the function's answer has it: their approval
 *  is in and Lev Yam's is not yet; they can approve here; or the page cannot take it (WhatsApp). */
type QuoteStep = 'waitUs' | 'approve' | 'wa'
const quoteStep = (you: boolean, canApprove: boolean): QuoteStep => (you ? 'waitUs' : canApprove ? 'approve' : 'wa')

/** The page's single action. Payment happens outside the page, so after signing it is WhatsApp —
 *  and so is approving when the page cannot take it (the function's answer says whether it can),
 *  and so is the wait for Lev Yam once the customer has approved. */
export function Cta({ wide = false }: { wide?: boolean }) {
  const { t } = useT()
  const { s, q, canApprove, canSign, act } = useLink()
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
    return canSign ? (
      <button className={cls} type="button" onClick={act.toSign}>
        {t('signFirst')}
        <FwdIcon />
      </button>
    ) : (
      <WaLink className={cls} text={t('waSign', { n: q.number })}>
        {t('signWa')}
      </WaLink>
    )
  }
  return (
    <WaLink className={cls} text={t(WA_CTA[s.view], { n: q.number })}>
      {s.view === 'expired' ? t('askExtend') : t('payWa')}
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

/** The quote's two payments: the deposit by its due date, the balance on the event day. */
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
const NOW: Record<View, readonly [title: DictKey, body: DictKey]> = {
  quote: ['nowQuoteT', 'nowQuoteB'],
  contract: ['nowContractT', 'nowContractB'],
  signed: ['nowSignedT', 'nowSignedB'],
  deposit: ['nowDepositT', 'nowDepositB'],
  expired: ['nowExpiredT', 'nowExpiredB'],
}

/** The open quote's title and body, by where it stands. */
const NOW_QUOTE: Record<QuoteStep, readonly [title: DictKey, body: DictKey]> = {
  approve: NOW.quote,
  waitUs: ['nowWaitUsT', 'nowWaitUsB'],
  wa: ['nowQuoteT', 'nowQuoteBWa'],
}

export function ActionCard() {
  const { t, tn } = useT()
  const { s, q, canWrite, canApprove, canSign, label, act } = useLink()
  const due = useDue()
  const v = s.view
  const { us, you } = s.agreement
  const [title, body] =
    v === 'quote' ? NOW_QUOTE[quoteStep(you, canApprove)] : v === 'contract' && !canSign ? [NOW.contract[0], 'nowContractBWa'] as const : NOW[v]

  const fresh = canWrite ? Object.keys(s.threads).filter((id) => hasNew(s.threads[id])) : []
  const pending = Object.keys(s.requests) as FactKey[]

  return (
    <section className="now" data-tone={v === 'expired' ? 'warm' : ''}>
      <div className="now-top">
        <span className="eyebrow">{t('stepOf', { n: currentStep(v) + 1 })}</span>
        <h2>{tn(title, { d: <Num>{q.validUntil}</Num> })}</h2>
        <p>{t(body)}</p>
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
        <div className="pay">
          {due.rows.map((row) => (
            <PayRow key={row.key} label={row.label} n={row.n} />
          ))}
        </div>
        <div className="desk-cta">
          <Cta wide />
        </div>
        {/* Before the quote is agreed the ticks say who has approved it, as the function's answer has it,
            in either order. Publishing is not an approval. */}
        {((v === 'quote' && (canApprove || us || you)) || (v !== 'quote' && v !== 'expired')) && (
          <ul className="oks">
            {v === 'contract' ? (
              <Ok>{t('bothOk')}</Ok>
            ) : v === 'signed' ? (
              <Ok>{t('bothSigned')}</Ok>
            ) : v === 'deposit' ? (
              <>
                <Ok>{t('bothSigned')}</Ok>
                <Ok>{t('depositOk')}</Ok>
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
