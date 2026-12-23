// "תבנית ההסכם" (/quotes/template) — what every new contract is built from: the company, who signs
// for Lev Yam, the customer's declaration, the lines of "עיקרי ההסכם" the template sets, and the
// clauses (quotes.settings.contract_template, 64_quotes_contract_template.sql). Anyone with
// quotes.view reads it; changing it needs quotes.settings, and the database refuses a template that
// is not its shape. The page is a draft until "שמירה": the template is checked as a whole, as the
// database checks it, so it is written as a whole. A contract already built keeps its own text.
import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { PERM, useCan } from '../../lib/permissions'
import { getSettings, saveContractTemplate } from './api'
import ClauseList, { clauseId } from './ClauseList'
import { LIMITS, blankTemplate, readTemplate, templateProblem } from './contract'
import type { Template } from './contract'
import { liveOpen } from './EditList'
import FactList, { factKey } from './FactList'
import { homePlace } from './home-place'
import { useQT } from './i18n'
import { IMG } from './link/icons'
import { useLeaveGuard } from './useSaveQueue'
import './quotes.css'
import './quote-editor.css'
import './contract-doc.css'

export default function ContractTemplate() {
  const qt = useQT()
  const canSettings = useCan(PERM.quotesSettings)
  // what the database holds (a blank template while nothing readable is stored), and the page's draft of it
  const [stored, setStored] = useState<Template | null>(null)
  const [draft, setDraft] = useState<Template | null>(null)
  const [state, setState] = useState<'loading' | 'empty' | 'ok' | 'unreadable' | 'error'>('loading')
  const [saving, setSaving] = useState(false)
  // the draft was written by this page and nothing changed since
  const [justSaved, setJustSaved] = useState(false)
  // the line and the clause open in a form: saving waits for them, or what is typed there would be lost
  const [openFact, setOpenFact] = useState<string | null>(null)
  const [openClause, setOpenClause] = useState<string | null>(null)

  useEffect(() => {
    let alive = true
    getSettings()
      .then((s) => {
        if (!alive) return
        const read = readTemplate(s.contract_template)
        const t = read.kind === 'ok' ? read.template : blankTemplate()
        setStored(t)
        setDraft(t)
        setState(read.kind)
      })
      .catch(() => alive && setState('error'))
    return () => {
      alive = false
    }
  }, [])

  // after a save the two are one object; otherwise they are compared by what they hold
  const dirty = useMemo(() => draft !== stored && JSON.stringify(draft) !== JSON.stringify(stored), [draft, stored])
  const problem = useMemo(() => (draft ? templateProblem(draft) : null), [draft])
  useLeaveGuard(dirty)

  if (!draft) return <div className="qe muted">{state === 'error' ? qt.errorLoad : qt.loading}</div>

  const canEdit = canSettings && state !== 'unreadable' && !saving
  const formOpen = liveOpen(openFact, draft.facts, factKey) !== null || liveOpen(openClause, draft.clauses, clauseId) !== null
  const set = (patch: Partial<Template>) => {
    setDraft({ ...draft, ...patch })
    setJustSaved(false)
  }
  const save = async () => {
    if (problem) return
    setSaving(true)
    try {
      await saveContractTemplate(draft)
      setStored(draft)
      setState('ok')
      setJustSaved(true)
    } catch (e) {
      alert((e as Error).message)
    } finally {
      setSaving(false)
    }
  }
  const text = (key: 'company' | 'signer', label: string, max: number) => (
    <label className="qe-field">
      {label}
      <input value={draft[key]} maxLength={max} disabled={!canEdit} onChange={(e) => set({ [key]: e.target.value })} />
    </label>
  )

  return (
    <div className="qe">
      <div className="qe-top">
        <Link
          to={`/quotes${homePlace.search}`}
          className="ql-back"
          onClick={(e) => {
            if (dirty && !window.confirm(qt.edLeaveUnsaved)) e.preventDefault()
          }}
        >
          → {qt.listsBack}
        </Link>
      </div>
      <div className="qe-head">
        <h1>{qt.tplTitle}</h1>
      </div>
      <p className="qe-hint">{qt.tplHelp}</p>
      {state === 'unreadable' && <div className="qe-note">{qt.tplUnreadable}</div>}
      {state === 'empty' && <div className="qe-note">{qt.tplEmpty}</div>}
      {!canSettings && <div className="qe-note ok">{qt.tplReadOnly}</div>}

      <section className="qe-card qe-stack">
        <h2 className="qe-h">
          <img src={IMG.details} alt="" />
          {qt.tplParties}
        </h2>
        <div className="qe-fields">
          {text('company', qt.tplCompany, LIMITS.company)}
          {text('signer', qt.tplSigner, LIMITS.signer)}
        </div>
        <label className="qe-field">
          {qt.tplDeclaration}
          <textarea value={draft.declaration} maxLength={LIMITS.declaration} rows={4} disabled={!canEdit} onChange={(e) => set({ declaration: e.target.value })} />
        </label>
      </section>

      <section className="qe-card qe-stack ce-card">
        <div className="qe-h-row">
          <h2 className="qe-h">
            <img src={IMG.keyFacts} alt="" />
            {qt.tplFacts}
          </h2>
          <span className="qe-hint">{qt.tplFactsHint}</span>
        </div>
        <FactList facts={draft.facts} open={openFact} onOpen={setOpenFact} canEdit={canEdit} onChange={(facts) => set({ facts })} />
      </section>

      <section className="qe-card qe-stack ce-card">
        <h2 className="qe-h">
          <img src={IMG.clauses} alt="" />
          {qt.ctClauses}
        </h2>
        <ClauseList clauses={draft.clauses} open={openClause} onOpen={setOpenClause} canEdit={canEdit} onChange={(clauses) => set({ clauses })} />
      </section>

      {canSettings && state !== 'unreadable' && (
        <div className="ce-savebar">
          <span className={problem ? 'qe-error' : 'qe-hint'} role="status">
            {problem ? qt.tplProblem[problem] : dirty ? qt.tplDirty : justSaved ? qt.edSaved : ''}
          </span>
          <button type="button" className="btn-primary qe-sm" disabled={!dirty || problem !== null || saving || formOpen} onClick={() => void save()}>
            {saving ? qt.saving : qt.tplSave}
          </button>
        </div>
      )}
    </div>
  )
}
