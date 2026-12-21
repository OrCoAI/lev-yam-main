// The quote screen (/quotes/:id): one working column, phone-first — who the quote is for and
// where it stands, then two tabs: עריכה (EditTab) and מסמך (the A4 sheet, printed to a PDF).
// Every change is saved at once; changes made while a write is on its way go out together in
// the next one. A quote built before the vertical
// editor (a flat body) opens read-only on the sheet it was designed on: view, print, status and
// notes; a change to its lines or prices is a new quote (ADR 0095).
import { useCallback, useEffect, useMemo, useState } from 'react'
import type { ReactNode } from 'react'
import { Link, useParams } from 'react-router-dom'
import { PERM, useCan } from '../../lib/permissions'
import { getContractByQuote, getQuote, getSettings, listAllLeadSources, listCatalog, updateQuote } from './api'
import { openBody, readDefaults, totalsOf } from './content'
import type { QuoteDefaults } from './content'
import EditTab, { TextBlock } from './EditTab'
import FlatSheet from './FlatSheet'
import { formatDate } from './format'
import { useQT } from './i18n'
import { Num } from './link/format'
import { ChevIcon } from './link/icons'
import QuoteSheet from './QuoteSheet'
import { saveQueue } from './save-queue'
import { STATUSES } from './types'
import type { CatalogItem, ContractRow, LeadSource, QuoteRow, QuoteStatus } from './types'
import './quotes.css'
import './quote-doc.css' // the page rules of a printed document, the old sheet's and the new one's
import './quote-editor.css'

interface Loaded {
  contract: ContractRow | null
  defaults: QuoteDefaults
  leads: LeadSource[]
  catalog: CatalogItem[]
}

const NOTES_MAX = 2000

/** One screen per quote: a jump from one quote straight to another starts afresh, so nothing
 *  typed on the first (a change still waiting to be saved) can be written to the second. */
export default function QuoteEditor() {
  const { id = '' } = useParams()
  return <Editor key={id} id={id} />
}

function Editor({ id }: { id: string }) {
  const qt = useQT()
  const canManage = useCan(PERM.quotesManage)
  const [row, setRow] = useState<QuoteRow | null>(null)
  const [loaded, setLoaded] = useState<Loaded | null>(null)
  const [loadError, setLoadError] = useState(false)
  const [tab, setTab] = useState<'edit' | 'doc'>('edit')
  // a write is on its way; the last run of writes all landed
  const [pending, setPending] = useState(false)
  const [saved, setSaved] = useState(false)
  // what a failed write said, and whether its changes are still on the screen, unsaved
  const [saveError, setSaveError] = useState<{ why: string; kept: boolean } | null>(null)

  useEffect(() => {
    let alive = true
    Promise.all([getQuote(id), getContractByQuote(id), getSettings(), listAllLeadSources(), listCatalog()])
      .then(([quote, contract, settings, leads, catalog]) => {
        if (!alive) return
        setRow(quote)
        setLoaded({ contract, defaults: readDefaults(settings.quote_defaults), leads, catalog })
      })
      .catch(() => alive && setLoadError(true))
    return () => {
      alive = false
    }
  }, [id])

  // the print rules that drop the platform's chrome hang on this class (quote-doc.css)
  useEffect(() => {
    document.body.classList.add('lq-doc-open')
    return () => document.body.classList.remove('lq-doc-open')
  }, [])

  // the PDF a browser saves is named by the page's title
  const quoteNumber = row?.quote_number
  useEffect(() => {
    if (!quoteNumber) return
    const title = document.title
    document.title = quoteNumber
    return () => {
      document.title = title
    }
  }, [quoteNumber])

  // leaving while a write is on its way, or with changes that were not saved, would lose them
  const atRisk = pending || saveError?.kept === true
  useEffect(() => {
    if (!atRisk) return
    const warn = (e: BeforeUnloadEvent) => e.preventDefault()
    window.addEventListener('beforeunload', warn)
    return () => window.removeEventListener('beforeunload', warn)
  }, [atRisk])

  // show the change now and write it; the queue's rules are in save-queue.ts. It holds what
  // waits to be sent, so it is state, made once (the screen is built per quote): a memo may be dropped
  const [queue] = useState(() =>
    saveQueue<QuoteRow>({
      write: (patch) => updateQuote(id, patch),
      read: () => getQuote(id),
      show: (fresh, typed) => setRow({ ...fresh, ...typed }),
      start: () => {
        setPending(true)
        setSaveError(null)
      },
      end: (failure) => {
        setSaveError(failure)
        setSaved(!failure)
        setPending(false)
      },
    }),
  )
  const save = useCallback(
    (patch: Partial<QuoteRow>) => {
      setRow((r) => r && { ...r, ...patch })
      queue(patch)
    },
    [queue],
  )

  const stored = row?.content
  const defaults = loaded?.defaults
  const body = useMemo(() => (defaults ? openBody(stored, defaults) : null), [stored, defaults])
  const totals = useMemo(() => (body?.kind === 'vertical' ? totalsOf(body.content) : null), [body])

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
      <div className="qe-top">
        <Link
          to="/quotes"
          className="ql-back"
          onClick={(e) => {
            // the list is another screen: what is kept here, unsaved, would be dropped
            if (saveError?.kept && !window.confirm(qt.edLeaveUnsaved)) e.preventDefault()
          }}
        >
          → {qt.listsBack}
        </Link>
        <span className={saveError ? 'qe-save error' : 'qe-save'} role="status">
          {saveError ? (saveError.kept ? qt.edNotSaved : qt.edSaveFailed)(saveError.why) : pending ? qt.saving : saved ? qt.edSaved : ''}
        </span>
        {saveError?.kept && !pending && (
          <button type="button" className="btn-ghost qe-sm" onClick={() => save({})}>
            {qt.edRetry}
          </button>
        )}
      </div>
      <div className="qe-head">
        <h1>{row.customer_name}</h1>
        {canManage ? (
          <label className="qe-status">
            <span className="q-pill" data-s={row.status}>
              {qt.status[row.status]}
              <ChevIcon />
            </span>
            <select value={row.status} aria-label={qt.docStatus} onChange={(e) => save({ status: e.target.value as QuoteStatus })}>
              {STATUSES.map((s) => (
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
            {(['edit', 'doc'] as const).map((k) => (
              <button key={k} type="button" role="tab" aria-selected={tab === k} onClick={() => setTab(k)}>
                {k === 'edit' ? qt.edit : qt.tabDoc}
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
              />
              {notes}
            </>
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
