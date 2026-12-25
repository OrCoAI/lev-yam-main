// The contract screen (/quotes/:id/contract, one contract per quote): one working column,
// phone-first, like the quote screen. Two tabs: עריכה — "עיקרי ההסכם" and the clauses of this one
// contract — and מסמך — the contract as a document with its appendix, the quote as it stood,
// printed to a PDF. The database builds the contract and stores every change
// (64_quotes_contract_template.sql): what comes from the quote is changed on the quote, then
// refreshed here. A contract is signed by the customer on the link, or recorded by Lev Yam as
// signed on paper with the signed file (ContractSigning); a signed contract is closed. A contract
// the old page wrote is shown as written, and can only be built again from the template.
import { useEffect, useMemo, useRef, useState } from 'react'
import type { FormEvent } from 'react'
import { Link, useLocation, useParams } from 'react-router-dom'
import { useI18n } from '../../lib/i18n'
import { PERM, useCan } from '../../lib/permissions'
import AddendumSheet, { addenda } from './AddendumSheet'
import { generateContract, getAmendments, getBoard, getContractByQuote, getContractStale, getOwnerSignature, getSignature, getSignBlocker, saveContractText, setContractStatus } from './api'
import type { BuildMode } from './api'
import { STAFF_ASK_MS } from './board'
import ClauseList, { clauseId } from './ClauseList'
import { openBody, readDefaults, totalsOf } from './content'
import { factOk, readContract, setFactValue, templateFactsOf } from './contract'
import type { Appendix, Clause, ContractDoc, Fact } from './contract'
import ContractSheet from './ContractSheet'
import ContractSigning from './ContractSigning'
import { FormButtons, liveOpen } from './EditList'
import { FactFields, factKey } from './FactList'
import FlatSheet from './FlatSheet'
import { formatDate } from './format'
import { useQT } from './i18n'
import { Num } from './link/format'
import { isSignaturePng, PNG_DATA_URL } from './link/read'
import { usePoll } from './link/usePoll'
import { whyIn } from './link/store'
import { ChevIcon, IMG, PenIcon } from './link/icons'
import QuoteSheet from './QuoteSheet'
import { reveal } from './reveal'
import SaveLine from './SaveLine'
import type { Amendment, ContractRow, ContractStatus, SettableStatus, Stage, SignatureRow } from './types'
import { usePaperPage } from './usePaperPage'
import { useSaveQueue } from './useSaveQueue'
import './quotes.css'
import './quote-doc.css'
import './quote-editor.css'
import './contract-doc.css'

// what the select sets: signing is the customer's, or Lev Yam's record of a paper one (ContractSigning)
const STATUSES: readonly SettableStatus[] = ['draft', 'sent']
/** the status pill's colour, in the quotes' palette (quotes.css) */
const PILL: Record<ContractStatus, Stage> = { draft: 'draft', sent: 'sent', signed: 'signed' }

/** One screen per contract: a jump to another quote's contract starts afresh (QuoteEditor's rule). */
export default function ContractPage() {
  const { id = '' } = useParams()
  return <Contract key={id} quoteId={id} />
}

/** The quote the contract was built from, on the sheet its layout is drawn on; null when nothing was kept. */
function AppendixSheet({ appendix }: { appendix: Appendix }) {
  const body = useMemo(() => openBody(appendix.content, readDefaults({})), [appendix.content])
  const totals = useMemo(() => (body.kind === 'vertical' ? totalsOf(body.content) : null), [body])
  if (body.kind === 'flat') return <FlatSheet row={appendix} />
  if (body.kind !== 'vertical' || !totals || body.content.items.length === 0) return null
  return <QuoteSheet row={appendix} content={body.content} totals={totals} />
}

/** A line the template set, open for this contract's value and note. */
function FactForm({ fact, onSave, onCancel }: { fact: Fact; onSave: (value: string, note: string) => void; onCancel: () => void }) {
  const qt = useQT()
  const [value, setValue] = useState(fact.value)
  const [note, setNote] = useState(fact.note)
  const ok = factOk({ label: fact.label, value, note })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    if (ok) onSave(value, note)
  }
  return (
    <form className="qe-fact editing" onSubmit={submit}>
      <span className="qe-fact-l">{fact.label}</span>
      <FactFields value={value} note={note} onValue={setValue} onNote={setNote} autoFocus />
      {!ok && <p className="qe-error">{qt.ctBadFact}</p>}
      <FormButtons ok={ok} onCancel={onCancel} />
    </form>
  )
}

function Facts({
  facts,
  open: asked,
  onOpen: setOpen,
  canEdit,
  onChange,
}: {
  facts: Fact[]
  open: string | null
  onOpen: (key: string | null) => void
  canEdit: boolean
  onChange: (next: Fact[]) => void
}) {
  const qt = useQT()
  const open = liveOpen(asked, facts, factKey)
  return (
    <div className="qe-facts ce-facts">
      {facts.map((f) =>
        canEdit && open === f.key ? (
          <FactForm
            key={f.key}
            fact={f}
            onCancel={() => setOpen(null)}
            onSave={(value, note) => {
              onChange(setFactValue(facts, f.key, value, note))
              setOpen(null)
            }}
          />
        ) : (
          <div key={f.key} className="qe-fact">
            <span className="qe-fact-l">{f.label}</span>
            <span className="qe-fact-v">
              {f.value ? <bdi>{f.value}</bdi> : <span className="ce-blank">{qt.ctNoValue}</span>}
            </span>
            {f.note && <span className="qe-hint">{f.note}</span>}
            {f.src === 'quote' ? (
              <span className="ce-tag">{qt.ctFromQuote}</span>
            ) : (
              // one line open at a time: another pen would drop what was typed
              canEdit && open === null && (
                <button type="button" className="qe-pen" aria-label={qt.factEdit(f.label)} onClick={() => setOpen(f.key)}>
                  <PenIcon />
                </button>
              )
            )}
          </div>
        ),
      )}
    </div>
  )
}

function Contract({ quoteId }: { quoteId: string }) {
  const qt = useQT()
  const { lang } = useI18n()
  const canContracts = useCan(PERM.quotesContracts)
  const canSettings = useCan(PERM.quotesSettings)
  const canAlone = useCan(PERM.quotesSignAlone)
  // null once loaded: the quote has no contract
  const [row, setRow] = useState<ContractRow | null>(null)
  const [loaded, setLoaded] = useState(false)
  const [loadError, setLoadError] = useState(false)
  const [tab, setTab] = useState<'edit' | 'doc'>('edit')
  // a build, a refresh or a status change is on its way
  const [busy, setBusy] = useState(false)
  const [ownerSig, setOwnerSig] = useState('')
  // the signing record read for a signed contract, by its id (null: none, or not readable without quotes.contracts)
  const [read, setRead] = useState<{ id: string; record: SignatureRow | null } | null>(null)
  // the line and the clause open in a form: nothing replaces the contract meanwhile, or what is typed there would be lost
  const [openFact, setOpenFact] = useState<string | null>(null)
  const [openClause, setOpenClause] = useState<string | null>(null)

  useEffect(() => {
    let alive = true
    getContractByQuote(quoteId)
      .then((c) => {
        if (!alive) return
        setRow(c)
        setLoaded(true)
      })
      .catch(() => alive && setLoadError(true))
    return () => {
      alive = false
    }
  }, [quoteId])

  // read when the contract is signed — on opening, or once it was signed here
  const signedId = row?.status === 'signed' ? row.id : null
  useEffect(() => {
    if (!signedId || !canContracts) return
    let alive = true
    let again: ReturnType<typeof setTimeout> | undefined
    const ask = () =>
      getSignature(signedId).then(
        (s) => alive && setRead({ id: signedId, record: s }),
        () => {
          if (alive) again = setTimeout(() => void ask(), STAFF_ASK_MS)
        },
      )
    void ask()
    return () => {
      alive = false
      clearTimeout(again)
    }
  }, [signedId, canContracts])

  // what was agreed after the signing, printed after the contract
  const [updates, setUpdates] = useState<Amendment[]>([])
  useEffect(() => {
    if (!signedId) return
    let alive = true
    getAmendments(quoteId).then((a) => alive && setUpdates(addenda(a.list)), (e: Error) => alive && alert(e.message))
    return () => {
      alive = false
    }
  }, [quoteId, signedId])

  // undefined until it is read (a failed read is tried again): the card and the print wait rather than say there is none
  const record = !signedId ? null : !canContracts ? null : read?.id === signedId ? read.record : undefined

  // why the customer cannot sign now, and whether the quote has anything newer for it (null: not read);
  // read again whenever the contract changes; by the contract and its moment
  const [blocked, setBlocked] = useState<{ id: string; at: string; why: string | null; stale: boolean } | null>(null)
  const unsignedId = row && row.status !== 'signed' ? row.id : null
  const seenAt = row?.updated_at ?? ''
  // the board's mark, as last read: it moves when the customer signs, and with the quote behind the contract
  const [rev, setRev] = useState('')
  useEffect(() => {
    if (!unsignedId) return
    let alive = true
    Promise.all([getSignBlocker(unsignedId), getContractStale(unsignedId).catch(() => true)]).then(
      ([why, stale]) => alive && setBlocked({ id: unsignedId, at: seenAt, why, stale }),
      () => undefined,
    )
    return () => {
      alive = false
    }
  }, [unsignedId, seenAt, rev])
  const known = blocked && blocked.id === unsignedId && blocked.at === seenAt ? blocked : null
  const signBlocker = known?.why ?? null

  usePaperPage(row?.contract_number)

  // the text of this contract: every change sends the whole of it, and the database returns the
  // contract as it now stands (a sent one is a draft again). The contract is the one on the screen.
  const saving = useSaveQueue<ContractRow>(
    async (patch) => {
      const d = readContract(patch.content)
      if (!row || !d || d.legacy) throw new Error(qt.ctUnreadable)
      return saveContractText(row.id, d.clauses, templateFactsOf(d.facts))
    },
    async () => {
      const c = await getContractByQuote(quoteId)
      if (!c) throw new Error(qt.docNotFound)
      return c
    },
    setRow,
  )

  const doc = useMemo(() => (row ? readContract(row.content) : null), [row])
  // a jump from a conversation: to the clause it is about
  const clause = (useLocation().state as { clause?: string } | null)?.clause
  const shown = doc !== null
  useEffect(() => {
    if (shown && clause) reveal(`ce-${clause}`)
  }, [shown, clause])
  const { save, pending } = saving
  const formOpen =
    tab === 'edit' && !!doc && (liveOpen(openFact, doc.facts, factKey) !== null || liveOpen(openClause, doc.clauses, clauseId) !== null)
  // nothing replaces the contract while a change is on its way, kept on the screen unsaved, or being
  // typed in a form: the buttons wait, and so does what the next ask would bring
  const idle = !busy && !pending && !saving.saveError?.kept && !formOpen
  // counts the times it stopped being idle: a contract read before one is never put over what came of it
  const stirs = useRef(0)
  useEffect(() => {
    if (!idle) stirs.current++
  }, [idle])
  usePoll(loaded && idle, STAFF_ASK_MS, async () => {
    const at = stirs.current
    const now = (await getBoard(quoteId))[quoteId]?.rev
    if (!now || now === rev) return
    const fresh = await getContractByQuote(quoteId)
    if (stirs.current !== at) return
    setRow((was) => (was?.updated_at === fresh?.updated_at && was?.id === fresh?.id ? was : fresh))
    setRev(now)
  })

  if (loadError) return <div className="qe muted">{qt.docNotFound}</div>
  if (!loaded) return <div className="qe muted">{qt.loading}</div>

  /** a build, a refresh or a status change: one at a time, and never while the text is being written */
  const act = async (run: () => Promise<ContractRow | null>) => {
    setBusy(true)
    try {
      setRow(await run())
    } catch (e) {
      alert((e as Error).message)
      // the refusal may say the contract changed elsewhere (made in another tab): show it as it stands
      await getContractByQuote(quoteId).then(setRow, () => undefined)
    } finally {
      setBusy(false)
    }
  }
  const build = (mode: BuildMode) => act(() => generateContract(quoteId, mode))

  if (row === null)
    return (
      <div className="qe">
        <div className="qe-top">
          <Link to={`/quotes/${quoteId}`} className="ql-back">
            → {qt.ctBack}
          </Link>
        </div>
        <div className="qe-note">{qt.ctNone}</div>
        {canContracts && (
          <div className="qe-row">
            <button type="button" className="btn-primary qe-sm" disabled={!idle} onClick={() => build('create')}>
              {qt.createContract}
            </button>
          </div>
        )}
      </div>
    )

  const signed = row.status === 'signed'
  // a build or a status change replaces what is on the screen: nothing is changed meanwhile
  const canEdit = canContracts && !signed && !busy
  const edit = (next: { clauses?: Clause[]; facts?: Fact[] }) => save({ content: { ...row.content, ...next } })
  const changeStatus = (s: SettableStatus) => void act(() => setContractStatus(row.id, s))
  const withSig = async (on: boolean) => {
    if (!on) return setOwnerSig('')
    try {
      const sig = await getOwnerSignature()
      if (PNG_DATA_URL.test(sig)) setOwnerSig(sig)
      else alert(qt.ctSigMissing)
    } catch (e) {
      alert((e as Error).message)
    }
  }
  const rebuild = () => {
    if (confirm(qt.ctRebuildConfirm)) void build('rebuild')
  }
  // signed on the link, or by Lev Yam alone: it prints the signature Lev Yam had at that moment, never today's
  const kept = record && record.method !== 'paper' ? record : null
  // Lev Yam's signature is chosen for the print only once it is known whether the customer signed on
  // the link — never for a signed contract whose record this user cannot read
  const sigKnown = !signed || (canContracts && record !== undefined)
  const usSig = (d: ContractDoc) =>
    kept ? (isSignaturePng(kept.owner_signature) ? kept.owner_signature : '') : d.legacy ? d.ownerSignature : ownerSig
  const lockNote = signed ? qt.ctLockedSigned : !canContracts ? qt.ctLockedPerm : row.status === 'sent' ? qt.ctSentNote : ''

  const paper = (d: ContractDoc) => (
    <>
      <div className="qe-row">
        <button type="button" className="btn-ghost qe-sm" disabled={record === undefined} onClick={() => window.print()}>
          {qt.docPrint}
        </button>
        {canSettings && !d.legacy && sigKnown && !kept && (
          <label className="qe-check">
            <input type="checkbox" checked={ownerSig !== ''} onChange={(e) => void withSig(e.target.checked)} />
            {qt.ctWithSig}
          </label>
        )}
      </div>
      {!d.appendix && !d.legacy && <div className="qe-note">{qt.ctNoAppendix}</div>}
      <div className="qe-paper">
        <ContractSheet doc={d} row={row} strokes={record?.strokes ?? null} method={row.signed_method ?? record?.method ?? null} ownerSignature={usSig(d)} />
        {d.appendix && (
          <section className="cs-appx">
            <h2 className="qe-h cs-appx-h">{qt.ctAppendix}</h2>
            <AppendixSheet appendix={d.appendix} />
          </section>
        )}
        {signed && updates.length > 0 && (
          <section className="cs-appx">
            <h2 className="qe-h cs-appx-h">{qt.adAppendix}</h2>
            <AddendumSheet list={updates} row={row} />
          </section>
        )}
      </div>
    </>
  )

  return (
    <div className="qe">
      <SaveLine to={`/quotes/${quoteId}`} back={qt.ctBack} state={saving} busy={busy} notSaved={qt.ctNotSaved} saveFailed={qt.ctSaveFailed} />
      <div className="qe-head">
        <h1>
          {qt.contractWord} <Num>{row.contract_number}</Num>
        </h1>
        {canContracts && !signed ? (
          <label className="qe-status">
            <span className="q-pill" data-s={PILL[row.status]}>
              {qt.contractStatus[row.status]}
              <ChevIcon />
            </span>
            <select value={row.status} aria-label={qt.docStatus} disabled={!idle} onChange={(e) => changeStatus(e.target.value as SettableStatus)}>
              {STATUSES.map((s) => (
                <option key={s} value={s}>
                  {qt.contractStatus[s]}
                </option>
              ))}
            </select>
          </label>
        ) : (
          <span className="q-pill" data-s={PILL[row.status]}>
            {qt.contractStatus[row.status]}
          </span>
        )}
      </div>
      {doc && (
        <div className="qe-meta">
          {doc.customer}
          {doc.appendix?.event_date && (
            <>
              {' · '}
              <Num>{formatDate(doc.appendix.event_date)}</Num>
            </>
          )}
        </div>
      )}

      {signBlocker && <div className="qe-note">{whyIn(lang, signBlocker)}</div>}
      <ContractSigning
        row={row}
        sig={record}
        customer={doc?.customer ?? ''}
        canContracts={canContracts}
        canAlone={canAlone && !!doc && !doc.legacy}
        disabled={!idle || !!signBlocker}
        onSigned={(next) => {
          // a contract read before the signing is not put back over it
          stirs.current++
          setRow(next)
          setTab('edit')
        }}
      />

      {!doc || doc.legacy ? (
        <>
          <div className="qe-note">{doc ? qt.ctLegacy : qt.ctUnreadable}</div>
          {canEdit && (
            <div className="qe-row">
              <button type="button" className="btn-ghost qe-sm" disabled={!idle} onClick={rebuild}>
                {qt.ctRebuild}
              </button>
            </div>
          )}
          {doc && paper(doc)}
        </>
      ) : (
        <>
          <div className="qe-tabs" role="tablist">
            {(['edit', 'doc'] as const).map((k) => (
              <button key={k} type="button" role="tab" aria-selected={tab === k} onClick={() => setTab(k)}>
                {k === 'edit' ? qt.edit : qt.tabDoc}
              </button>
            ))}
          </div>
          {tab === 'doc' ? (
            paper(doc)
          ) : (
            <>
              {lockNote && <div className={signed ? 'qe-note ok' : 'qe-note'}>{lockNote}</div>}
              <section className="qe-card qe-stack">
                <div className="qe-h-row">
                  <h2 className="qe-h">
                    <img src={IMG.keyFacts} alt="" />
                    {qt.ctFacts}
                  </h2>
                  <span className="qe-hint">{qt.ctFactsHint}</span>
                </div>
                <Facts facts={doc.facts} open={openFact} onOpen={setOpenFact} canEdit={canEdit} onChange={(facts) => edit({ facts })} />
              </section>
              <section className="qe-card qe-stack ce-card">
                <div className="qe-h-row">
                  <h2 className="qe-h">
                    <img src={IMG.clauses} alt="" />
                    {qt.ctClauses}
                  </h2>
                  <span className="qe-hint">
                    {qt.ctClausesHint} <Link to="/quotes/template">{qt.tplTitle}</Link>
                  </span>
                </div>
                <ClauseList clauses={doc.clauses} open={openClause} onOpen={setOpenClause} canEdit={canEdit} onChange={(clauses) => edit({ clauses })} />
              </section>
              {canEdit && (
                <section className="qe-card qe-stack">
                  <div className="ce-act">
                    <button type="button" className="btn-ghost qe-sm" disabled={!idle || known?.stale === false} onClick={() => void build('refresh')}>
                      {qt.ctRefresh}
                    </button>
                    <span className="qe-hint">{known && !known.stale ? qt.ctRefreshNone : qt.ctRefreshHint}</span>
                  </div>
                  <div className="ce-act">
                    <button type="button" className="btn-ghost qe-sm" disabled={!idle} onClick={rebuild}>
                      {qt.ctRebuild}
                    </button>
                    <span className="qe-hint">{qt.ctRebuildHint}</span>
                  </div>
                </section>
              )}
            </>
          )}
        </>
      )}
    </div>
  )
}
