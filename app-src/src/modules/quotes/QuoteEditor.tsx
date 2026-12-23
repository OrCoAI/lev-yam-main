// The quote screen (/quotes/:id): one working column, phone-first — who the quote is for and
// where it stands, then the tabs: עריכה (EditTab), שיחה (TalkTab: what the customer wrote and asked
// to change on the link), for a holder of quotes.manage שיתוף (ShareTab: publishing, the customer's
// link, validity, and the payments once signed), מסמך (the A4 sheet, printed to a PDF), and for a
// holder of finance.view רווח (MoneyTab: expenses and profit).
// Every change is saved at once; changes made while a write is on its way go out together in
// the next one. A quote built before the vertical
// editor (a flat body) opens read-only on the sheet it was designed on: view, print, status and
// notes; a change to its lines or prices is a new quote (ADR 0095).
import { useEffect, useMemo, useState } from 'react'
import type { ReactNode } from 'react'
import { useParams } from 'react-router-dom'
import { PERM, useCan } from '../../lib/permissions'
import { getContractByQuote, getQuote, getSettings, getTalk, listAllLeadSources, listCatalog, updateQuote, type OwnerTalk } from './api'
import { FACT_COL, openBody, readDefaults, statusesFor, totalsOf } from './content'
import type { QuoteDefaults } from './content'
import EditTab, { TextBlock } from './EditTab'
import FlatSheet from './FlatSheet'
import { formatDate } from './format'
import { useQT } from './i18n'
import MoneyTab from './MoneyTab'
import { Num } from './link/format'
import { ChevIcon } from './link/icons'
import QuoteSheet from './QuoteSheet'
import ShareTab from './ShareTab'
import { useMoney } from './useMoney'
import { threadsOf, waitingCount } from './talk'
import TalkTab from './TalkTab'
import SaveLine from './SaveLine'
import type { CatalogItem, ContractRow, LeadSource, QuoteRow, QuoteStatus } from './types'
import './quotes.css'
import './quote-doc.css' // the page rules of a printed document, the old sheet's and the new one's
import './quote-editor.css'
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

type Tab = 'edit' | 'talk' | 'share' | 'doc' | 'money'

/** One screen per quote: a jump from one quote straight to another starts afresh, so nothing
 *  typed on the first (a change still waiting to be saved) can be written to the second. */
export default function QuoteEditor() {
  const { id = '' } = useParams()
  return <Editor key={id} id={id} />
}

function Editor({ id }: { id: string }) {
  const qt = useQT()
  const canManage = useCan(PERM.quotesManage)
  const canSeeMoney = useCan(PERM.financeView)
  const canWriteMoney = useCan(PERM.financeManage) && canManage && canSeeMoney
  const [row, setRow] = useState<QuoteRow | null>(null)
  const [loaded, setLoaded] = useState<Loaded | null>(null)
  const [loadError, setLoadError] = useState(false)
  const [tab, setTab] = useState<Tab>('edit')
  const [talk, setTalk] = useState<OwnerTalk | null>(null)
  // the conversation could not be read: the tab says so and offers to try again
  const [talkFailed, setTalkFailed] = useState(false)
  const [talkAsk, setTalkAsk] = useState(0)
  // the thread a line's chat button asked for, brought into view when the tab opens
  const [focus, setFocus] = useState<string | null>(null)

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

  const books = useMoney(id, canSeeMoney && (tab === 'money' || (tab === 'share' && loaded?.contract?.status === 'signed')) ? tab : null)

  usePaperPage(row?.quote_number)

  // show the change now and write it (useSaveQueue.ts, save-queue.ts)
  const saving = useSaveQueue<QuoteRow>(
    (patch) => updateQuote(id, patch),
    () => getQuote(id),
    setRow,
  )

  const stored = row?.content
  const defaults = loaded?.defaults
  const body = useMemo(() => (defaults ? openBody(stored, defaults) : null), [stored, defaults])
  const totals = useMemo(() => (body?.kind === 'vertical' ? totalsOf(body.content) : null), [body])

  const { save } = saving
  if (loadError) return <div className="qe muted">{qt.docNotFound}</div>
  if (!row || !loaded || !body) return <div className="qe muted">{qt.loading}</div>

  // why nothing can be changed, if so: a UI rule until the database holds it (the plan's last stage)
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
  const statuses = statusesFor(row)
  const tabs: Tab[] = ['edit', 'talk', ...(canManage ? (['share'] as const) : []), 'doc', ...(canSeeMoney ? (['money'] as const) : [])]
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
      <SaveLine to="/quotes" back={qt.listsBack} state={saving} notSaved={qt.edNotSaved} saveFailed={qt.edSaveFailed} />
      <div className="qe-head">
        <h1>{row.customer_name}</h1>
        {canManage ? (
          <label className="qe-status">
            <span className="q-pill" data-s={row.status}>
              {qt.status[row.status]}
              {statuses.length > 1 && <ChevIcon />}
            </span>
            <select value={row.status} disabled={statuses.length === 1} aria-label={qt.docStatus} onChange={(e) => save({ status: e.target.value as QuoteStatus })}>
              {statuses.map((s) => (
                <option key={s} value={s}>
                  {qt.status[s]}
                </option>
              ))}
            </select>
          </label>
        ) : (
          <span className="q-pill" data-s={row.status}>
            {qt.status[row.status]}
          </span>
        )}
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

      {body.kind === 'vertical' && totals ? (
        <>
          <div className="qe-tabs" role="tablist">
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
                        onThread: (anchor) => {
                          setFocus(anchor)
                          setTab('talk')
                        },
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
                ready={!saving.pending && !saving.saveError?.kept}
                focus={focus}
                onTalk={setTalk}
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
              hasLines={body.content.items.length > 0}
              ready={!saving.pending && !saving.saveError?.kept}
              locked={lockNote !== '' || row.archived || row.status === 'declined'}
              sharingOn={loaded.sharingOn}
              validityDays={loaded.validityDays}
              onRow={setRow}
              contract={loaded.contract}
              onContract={(contract) => setLoaded((l) => l && { ...l, contract })}
              books={books}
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
          <div className="qe-note">{body.kind === 'flat' ? qt.edOldQuote : qt.edUnreadable}</div>
          {body.kind === 'flat' && paper(<FlatSheet row={row} />)}
          {notes}
        </>
      )}
    </div>
  )
}
