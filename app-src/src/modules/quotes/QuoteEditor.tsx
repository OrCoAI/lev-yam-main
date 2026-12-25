// The quote screen (/quotes/:id): one working column, phone-first — who the quote is for and
// where it stands, then the tabs: עריכה (EditTab), for a holder of quotes.manage שיתוף (ShareTab:
// publishing, the customer's link, validity, and the payments once signed), מסמך (the A4 sheet, printed
// to a PDF), שיחה (TalkTab: what the customer wrote and asked to change on the link), and for a holder
// of finance.view רווח (MoneyTab: expenses and profit).
// Every change is saved at once; changes made while a write is on its way go out together in
// the next one. A quote built before the vertical
// editor (a flat body) opens read-only on the sheet it was designed on: view, print, status and
// notes; a change to its lines or prices is a new quote (ADR 0095).
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import type { ReactNode } from 'react'
import { useLocation, useNavigate, useParams } from 'react-router-dom'
import { PERM, useCan } from '../../lib/permissions'
import { getAmendments, getBoard, getContractByQuote, getOpenToken, getQuote, getSettings, getTalk, listAllLeadSources, listCatalog, setClosed, updateQuote, type OwnerTalk } from './api'
import AmendCard from './AmendCard'
import { canGo, doorsOf, stageOfStatus, STAFF_ASK_MS, type Place } from './board'
import { FACT_COL, hasLines, openBody, readDefaults, statusesFor, totalsOf } from './content'
import type { QuoteDefaults } from './content'
import { readContract } from './contract'
import EditTab, { TextBlock } from './EditTab'
import FlatSheet from './FlatSheet'
import { formatDate, ILS } from './format'
import { homePlace } from './home-place'
import { useQT } from './i18n'
import MoneyTab from './MoneyTab'
import NextCard, { GapAlert, Track } from './NextCard'
import { Num } from './link/format'
import { ChevIcon } from './link/icons'
import { usePoll } from './link/usePoll'
import PaymentsCard from './PaymentsCard'
import QuoteSheet from './QuoteSheet'
import { StagePill, TurnPill } from './StagePills'
import ShareTab from './ShareTab'
import { useMoney } from './useMoney'
import { whyIn } from './link/store'
import { useI18n } from '../../lib/i18n'
import { useTalking } from './Conversation'
import { reveal, type Focus } from './reveal'
import { REQUESTS, threadsOf, waitingCount } from './talk'
import TalkTab from './TalkTab'
import SaveLine from './SaveLine'
import type { AmendKind, Amendments, CatalogItem, ContractRow, LeadSource, NextStep, QuoteRow, QuoteStatus } from './types'
import './quotes.css'
import './quote-doc.css' // the page rules of a printed document, the old sheet's and the new one's
import './quote-editor.css'
import { useIsraelToday } from './useToday'
import { usePaperPage } from './usePaperPage'
import { useSaveQueue } from './useSaveQueue'

interface Loaded {
  contract: ContractRow | null
  defaults: QuoteDefaults
  sharingOn: boolean
  validityDays: number
  leads: LeadSource[]
  catalog: CatalogItem[]
}

const NOTES_MAX = 2000
/** the row on the screen when the one read again says the same */
const same = <T,>(was: T, now: T): T => (JSON.stringify(was) === JSON.stringify(now) ? was : now)

type Tab = 'edit' | 'talk' | 'share' | 'doc' | 'money'
/** where a place is on this screen: the payments are on the sharing tab */
const tabOf = (place: Exclude<Place, 'contract' | 'change'>): Tab => (place === 'pay' ? 'share' : place)

/** One screen per quote: a jump from one quote straight to another starts afresh, so nothing
 *  typed on the first (a change still waiting to be saved) can be written to the second. */
export default function QuoteEditor() {
  const { id = '' } = useParams()
  return <Editor key={id} id={id} />
}

function Editor({ id }: { id: string }) {
  const qt = useQT()
  const { lang } = useI18n()
  const canManage = useCan(PERM.quotesManage)
  const canContracts = useCan(PERM.quotesContracts)
  const canSeeMoney = useCan(PERM.financeView)
  const mayWriteMoney = useCan(PERM.financeManage) && canManage && canSeeMoney
  const canApprove = useCan(PERM.quotesApproveChanges)
  const [row, setRow] = useState<QuoteRow | null>(null)
  const [loaded, setLoaded] = useState<Loaded | null>(null)
  const [loadError, setLoadError] = useState(false)
  const navigate = useNavigate()
  // the table's status menu opens the quote where the stage picked there is recorded
  const from = useLocation().state as { place?: Exclude<Place, 'contract' | 'change'> } | null
  const [tab, setTab] = useState<Tab>(() => (from?.place ? tabOf(from.place) : 'edit'))
  const [talk, setTalk] = useState<OwnerTalk | null>(null)
  // the conversation could not be read: the tab says so and offers to try again
  const [talkFailed, setTalkFailed] = useState(false)
  const [talkAsk, setTalkAsk] = useState(0)
  const talking = useTalking(id, setTalk)
  // what a jump asked for, brought into view when its tab opens
  const [focus, setFocus] = useState<Focus | null>(() => (from?.place === 'talk' ? { to: null } : null))

  // the conversation on its own: a screen whose quote opens is not held up by it, and the tab
  // reads it again each time it opens (the customer may have written meanwhile)
  const onTalkTab = tab === 'talk'
  useEffect(() => {
    let alive = true
    getTalk(id).then(
      (t) => {
        if (!alive) return
        setTalk(t)
        setTalkFailed(false)
      },
      () => alive && setTalkFailed(true),
    )
    return () => {
      alive = false
    }
  }, [id, onTalkTab, talkAsk])
  const threads = useMemo(() => (talk ? threadsOf(talk) : []), [talk])
  const waiting = talk ? waitingCount(talk, threads) : 0

  useEffect(() => {
    let alive = true
    Promise.all([getQuote(id), getContractByQuote(id), getSettings(), listAllLeadSources(), listCatalog()])
      .then(([quote, contract, settings, leads, catalog]) => {
        if (!alive) return
        setRow(quote)
        setLoaded({
          contract,
          defaults: readDefaults(settings.quote_defaults),
          sharingOn: settings.sharing_enabled === true,
          validityDays: settings.validity_days,
          leads,
          catalog,
        })
      })
      .catch(() => alive && setLoadError(true))
    return () => {
      alive = false
    }
  }, [id])

  const [next, setNext] = useState<NextStep | null>(null)
  // the board answered once, or failed to
  const [asked, setAsked] = useState(false)
  // an old quote updated after it was paid: its payments are on the screen itself, it has no tabs
  const oldMoney = row !== null && row.paid_before !== null
  const showsMoney = canSeeMoney && (oldMoney || tab === 'money' || (tab === 'share' && loaded?.contract?.status === 'signed'))
  const books = useMoney(id, showsMoney ? `${tab} ${next?.rev ?? ''}` : null)

  usePaperPage(row?.quote_number)

  // show the change now and write it (useSaveQueue.ts, save-queue.ts)
  const saving = useSaveQueue<QuoteRow>(
    (patch) => updateQuote(id, patch),
    () => getQuote(id),
    setRow,
  )
  // counts the changes made here: a row read before one is never put over it
  const edits = useRef(0)
  const saveRow = saving.save
  const save = useCallback(
    (patch: Partial<QuoteRow>) => {
      edits.current++
      saveRow(patch)
    },
    [saveRow],
  )

  // The next step, read again after whatever may have moved it: the quote once it is stored, its
  // contract, the conversation, the payments, the day. A failed read shows no step rather than an old one.
  const [token, setToken] = useState<string | null>(null)
  const today = useIsraelToday()
  const settled = row !== null && loaded !== null && !saving.pending
  const contract = loaded?.contract
  const canRemind = canManage && loaded?.sharingOn === true

  // The board's mark moved: the customer, another screen or this one changed something. The rest is
  // read again and shown, unless something typed here is not stored yet: then the mark stays unread,
  // and the next ask tries again. What did not change keeps its object, so nothing runs again for it.
  const shown = useRef<string | null>(null)
  const kept = saving.saveError?.kept === true
  const ask = useCallback(async () => {
    // before the first read: a change made while any of them is on its way is newer than all of them
    const at = edits.current
    const now = (await getBoard(id))[id] ?? null
    setNext(now)
    setAsked(true)
    if (!now || kept || shown.current === now.rev) return
    const [quote, contract, talk] = await Promise.all([getQuote(id), getContractByQuote(id), getTalk(id)])
    if (edits.current !== at) return
    setRow((was) => same(was, quote))
    setLoaded((l) => l && (same(l.contract, contract) === l.contract ? l : { ...l, contract }))
    setTalk((was) => same(was, talk))
    shown.current = now.rev
  }, [id, kept])
  // every few seconds, and at once when the network or the tab comes back
  usePoll(settled, STAFF_ASK_MS, ask)
  useEffect(() => {
    if (!settled) return
    // one action often answers in several parts (the quote, then its contract): one read for them all
    const wait = setTimeout(() => void ask().catch(() => {
      setNext(null)
      setAsked(true)
    }), 60)
    return () => clearTimeout(wait)
  }, [settled, row, contract, talk, books.money, today, ask])

  // the updates asked for and approved, read again whenever the board's mark moves
  const [amend, setAmend] = useState<Amendments | null>(null)
  const [amending, setAmending] = useState<AmendKind | null>(null)
  const rev = next?.rev
  useEffect(() => {
    if (!asked) return
    let alive = true
    getAmendments(id).then(
      (a) => alive && setAmend((was) => (was ? same(was, a) : a)),
      () => alive && setAmend(null),
    )
    return () => {
      alive = false
    }
  }, [id, asked, rev])

  // the open link, to remind the customer with while the step is theirs
  const wantsToken = canRemind && next?.who === 'customer' && next.version !== null
  useEffect(() => {
    if (!wantsToken) return
    let alive = true
    getOpenToken(id).then(
      (t) => alive && setToken(t),
      () => alive && setToken(null),
    )
    return () => {
      alive = false
    }
  }, [id, wantsToken, rev])
  const tabsRef = useRef<HTMLDivElement>(null)

  const stored = row?.content
  const status = row?.status
  const defaults = loaded?.defaults
  // for a conversation about one of the contract's clauses
  const clauses = useMemo(() => (contract ? (readContract(contract.content)?.clauses ?? []) : []), [contract])
  const body = useMemo(() => (defaults ? openBody(stored, defaults, status) : null), [stored, defaults, status])
  const totals = useMemo(() => (body?.kind === 'vertical' ? totalsOf(body.content) : null), [body])

  if (loadError) return <div className="qe muted">{qt.docNotFound}</div>
  if (!row || !loaded || !body) return <div className="qe muted">{qt.loading}</div>

  // why nothing can be changed, if so — the database refuses it too (73_quotes_lockdown.sql)
  // a closed quote's money stands still until it is opened again
  const canWriteMoney = mayWriteMoney && !row.closed_at
  const lockNote =
    loaded.contract?.status === 'signed' ? qt.edLockedSigned : row.status === 'paid' ? qt.edLockedPaid : !canManage ? qt.edLockedPerm : ''
  const notes = (
    <section className="qe-card qe-stack">
      <div className="qe-h-row">
        <h2 className="qe-h">{qt.notesTitle}</h2>
        <span className="qe-hint">{qt.notesHint}</span>
      </div>
      <TextBlock label={qt.notesTitle} text={row.notes} empty={qt.notesEmpty} max={NOTES_MAX} canEdit={canManage} onSave={(notes) => save({ notes })} />
    </section>
  )
  const statuses = statusesFor(row, { signed: loaded.contract?.status === 'signed', published: next !== null && next.version !== null, agreed: next?.agreed ?? false })
  const stage = next?.stage ?? stageOfStatus(row.status)
  const tabs: Tab[] = ['edit', ...(canManage ? (['share'] as const) : []), 'doc', 'talk', ...(canSeeMoney ? (['money'] as const) : [])]
  const vertical = body.kind === 'vertical'
  // what is on the screen is what the database holds
  const inStore = !saving.pending && !kept
  const may = { manage: canManage, contracts: canContracts, money: canSeeMoney }
  const can = (place: Place) =>
    canGo(place, may) && (place === 'contract' || place === 'change' || vertical || (place === 'pay' && oldMoney))
  const doors = next ? doorsOf(next, vertical, may) : []
  const gap = vertical ? (next?.gap ?? null) : null
  // the alert says it, with the same button: the step's card would only repeat it
  const said = next !== null && ((gap === 'changed' && next.step === 'publish_update') || (gap === 'unseen' && next.step === 'send'))
  const jump = (to: Tab, at: Focus | null) => {
    setTab(to)
    setFocus(at)
  }
  const go = (place: Exclude<Place, 'contract'>) => {
    if (place === 'change') return reveal('qe-amend')
    if (!vertical) return reveal('qe-pay')
    // to the conversation: the message that waits, not the top of the tab
    jump(tabOf(place), place === 'talk' ? { to: null } : null)
    if (place !== 'talk') tabsRef.current?.scrollIntoView({ block: 'start', behavior: 'smooth' })
  }
  const close = (closed: boolean) => {
    if (closed && !confirm(next?.step === 'expenses' ? qt.closeNoExpenses : qt.closeConfirm)) return
    setClosed(id, closed).then(
      (q) => {
        edits.current++
        setRow(q)
      },
      (e: Error) => alert(whyIn(lang, e.message)),
    )
  }
  const paper = (sheet: ReactNode) => (
    <>
      <div className="qe-row">
        <button type="button" className="btn-ghost qe-sm" onClick={() => window.print()}>
          {qt.docPrint}
        </button>
      </div>
      <div className="qe-paper">{sheet}</div>
    </>
  )

  return (
    <div className="qe">
      <SaveLine to={`/quotes${homePlace.search}`} back={qt.listsBack} state={saving} notSaved={qt.edNotSaved} saveFailed={qt.edSaveFailed} />
      <div className="qe-head">
        <h1>{row.customer_name}</h1>
        {canManage ? (
          <label className="qe-status">
            <span className="q-pill" data-s={stage}>
              {qt.stage[stage]}
              {statuses.length + doors.length > 1 && <ChevIcon />}
            </span>
            <select
              value={row.status}
              disabled={statuses.length + doors.length === 1}
              aria-label={qt.docStatus}
              onChange={(e) => {
                const door = doors.find((d) => `to:${d.stage}` === e.target.value)
                if (!door) save({ status: e.target.value as QuoteStatus })
                else if (door.place === 'contract') navigate(`/quotes/${id}/contract`)
                else go(door.place)
              }}
            >
              <optgroup label={qt.statusByHand}>
                {statuses.map((s) => (
                  <option key={s} value={s}>
                    {s === row.status ? qt.stage[stage] : qt.stage[stageOfStatus(s)]}
                  </option>
                ))}
              </optgroup>
              {doors.length > 0 && (
                <optgroup label={qt.statusByRecord}>
                  {doors.map((d) => (
                    <option key={d.stage} value={`to:${d.stage}`}>
                      {qt.door[d.stage]}
                    </option>
                  ))}
                </optgroup>
              )}
            </select>
          </label>
        ) : (
          <StagePill stage={stage} />
        )}
        {next && <TurnPill next={next} />}
      </div>
      <div className="qe-meta">
        <Num>{row.quote_number}</Num>
        {row.event_type && <> · {row.event_type}</>}
        {row.event_date && (
          <>
            {' · '}
            <Num>{formatDate(row.event_date)}</Num>
          </>
        )}
      </div>

      {next && gap && <GapAlert gap={gap} next={next} onGo={can('share') ? () => go('share') : undefined} />}
      {next && !said && <NextCard row={row} next={next} can={can} onGo={go} token={wantsToken ? token : null} onClose={canManage && inStore ? close : undefined} />}
      {amend && (
        <AmendCard
          row={row}
          amend={amend}
          asking={amending}
          onAsk={setAmending}
          old={body.kind === 'flat'}
          signed={loaded.contract?.status === 'signed'}
          canManage={canManage}
          canApprove={canApprove}
          ready={inStore}
          onChanged={(now) => {
            edits.current++
            setAmend(now)
            void ask().catch(() => undefined)
          }}
        />
      )}
      {next && totals && <Track next={next} hasDeposit={totals.deposit > 0} />}

      {body.kind === 'vertical' && totals ? (
        <>
          <div className="qe-tabs" role="tablist" ref={tabsRef}>
            {tabs.map((k) => (
              <button
                key={k}
                type="button"
                role="tab"
                aria-selected={tab === k}
                onClick={() => {
                  setFocus(null)
                  setTab(k)
                }}
              >
                {{ edit: qt.edit, talk: qt.tabTalk, doc: qt.tabDoc, share: qt.tabShare, money: qt.tabMoney }[k]}
                {k === 'talk' && waiting > 0 && (
                  <span className="badge qe-badge-new" aria-label={qt.tkWaiting(waiting)}>
                    {waiting}
                  </span>
                )}
              </button>
            ))}
          </div>
          {tab === 'edit' ? (
            <>
              {lockNote && <div className="qe-note ok">{lockNote}</div>}
              <EditTab
                row={row}
                content={body.content}
                totals={totals}
                locked={lockNote !== ''}
                leads={loaded.leads}
                catalog={loaded.catalog}
                onRow={save}
                onContent={(content) => save({ content })}
                asks={
                  talk
                    ? {
                        requests: talk.requests,
                        threads,
                        canManage,
                        talking,
                        ready: inStore,
                        onRequests: () => {
                          jump('talk', { to: REQUESTS })
                        },
                      }
                    : undefined
                }
                focus={focus}
                onWaive={
                  lockNote === '' && inStore && amend?.waive === null && !amend.list.some((a) => a.state === 'pending')
                    ? () => {
                        setAmending('waive_deposit')
                        // the form opens above, in the card of updates
                        requestAnimationFrame(() => reveal('qe-amend'))
                      }
                    : undefined
                }
              />
              {notes}
            </>
          ) : tab === 'talk' ? (
            talk ? (
              <TalkTab
                row={row}
                content={body.content}
                talk={talk}
                threads={threads}
                canManage={canManage}
                ready={inStore}
                clauses={clauses}
                talking={talking}
                // the first answer brings the cards above the tabs: scrolled before it, the message would move away
                focus={asked ? focus : null}
                onLine={(line) => {
                  jump('edit', { to: line })
                }}
                // only the detail that was accepted, and only if it was not edited on this screen
                // meanwhile: a change of it or of another one still on its way stays
                onAccepted={(q, field, before) =>
                  setRow((r) => (r && r[FACT_COL[field]] === before ? { ...r, [FACT_COL[field]]: q[FACT_COL[field]] } : r))
                }
              />
            ) : talkFailed ? (
              <div className="qe-card qe-stack">
                <p className="qe-hint">{qt.tkLoadFailed}</p>
                <div className="qe-row">
                  <button type="button" className="btn-ghost qe-sm" onClick={() => setTalkAsk((n) => n + 1)}>
                    {qt.edRetry}
                  </button>
                </div>
              </div>
            ) : (
              <div className="qe-card muted">{qt.loading}</div>
            )
          ) : tab === 'share' && canManage ? (
            <ShareTab
              row={row}
              rev={next?.rev ?? ''}
              hasLines={body.content.items.length > 0}
              hasCancellation={body.content.cancellation.trim() !== ''}
              ready={inStore}
              locked={lockNote !== '' || row.archived || row.status === 'declined'}
              sharingOn={loaded.sharingOn}
              validityDays={loaded.validityDays}
              onRow={setRow}
              contract={loaded.contract}
              onContract={(contract) => setLoaded((l) => l && { ...l, contract })}
              onPublished={() => setTalkAsk((n) => n + 1)}
              books={books}
              canContracts={canContracts}
              canSeeMoney={canSeeMoney}
              canWriteMoney={canWriteMoney}
            />
          ) : tab === 'money' && canSeeMoney ? (
            <MoneyTab quoteId={row.id} books={books} canWrite={canWriteMoney} />
          ) : (
            paper(<QuoteSheet row={row} content={body.content} totals={totals} />)
          )}
        </>
      ) : (
        <>
          <div className="qe-note">
            {body.kind === 'unreadable' ? qt.edUnreadable : hasLines(row.content) ? qt.edOldQuote : qt.edOldTotals(ILS(row.final_price ?? 0))}
          </div>
          {oldMoney && canSeeMoney && (
            <div id="qe-pay">
              <PaymentsCard row={row} books={books} canWrite={canWriteMoney} ready={inStore} onChanged={() => ask().catch(() => undefined)} />
            </div>
          )}
          {body.kind === 'flat' && hasLines(row.content) && paper(<FlatSheet row={row} />)}
          {notes}
        </>
      )}
    </div>
  )
}
