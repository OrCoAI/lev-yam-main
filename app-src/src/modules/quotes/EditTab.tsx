// The edit tab of the quote screen: the event details, a card per vertical with its lines, and
// the price summary. Every change is handed up at once (QuoteEditor saves it); nothing here
// keeps a copy of the quote. One form is open at a time. Layout from the owner's approved mock.
import { useEffect, useState } from 'react'
import type { FormEvent, InputHTMLAttributes, ReactNode } from 'react'
import {
  DEPOSIT_MIN,
  DESC_MAX,
  FACT_KEYS,
  MAX_LINES,
  NAME_MAX,
  TEXT_MAX,
  addLine,
  draftFromCatalog,
  factDraft,
  factPatch,
  lineDraft,
  linesOf,
  newLineId,
  parsePct,
  removeLine,
  setDeposit,
  setDiscount,
  setVat,
  updateLine,
  vatPercent,
} from './content'
import type { BadNumbers, FactKey, LineDraft, VLine, VerticalContent } from './content'
import { InlineThread, type Talking } from './Conversation'
import { useQT } from './i18n'
import { Each, LineSum, Minus, Nis, Off } from './link/format'
import { IMG, PenIcon, Wave } from './link/icons'
import type { LineDisc, Totals } from './link/totals'
import { VERTICALS } from './types'
import { reveal, type Focus } from './reveal'
import type { TalkThread } from './talk'
import { factValue, requestValue } from './factview'
import type { CatalogItem, ChangeRequestRow, LeadSource, QuoteRow, RequestField, Vertical } from './types'

/** the one thing open for editing: an event detail (its key), a line (its id), or a vertical's
 *  new free line or saved list (the vertical) */
type Open = { kind: 'fact' | 'line' | 'add' | 'pick'; of: string } | null

/** what the plain text field of a detail differs in; the rest is a text of up to 80 characters */
const FACT_INPUT: Partial<Record<FactKey, InputHTMLAttributes<HTMLInputElement>>> = {
  customer: { required: true },
  phone: { type: 'tel', dir: 'ltr' },
  email: { type: 'email', dir: 'ltr', maxLength: 120 },
  date: { type: 'date' },
  guests: { inputMode: 'numeric', dir: 'ltr', maxLength: 4 },
}

function FactForm({
  k,
  row,
  leads,
  onSave,
  onCancel,
}: {
  k: FactKey
  row: QuoteRow
  /** the sources that can be picked: the live ones, and the one this quote already names */
  leads: LeadSource[]
  onSave: (patch: Partial<QuoteRow>) => void
  onCancel: () => void
}) {
  const qt = useQT()
  const [initial] = useState(() => factDraft(k, row))
  const [draft, setDraft] = useState(initial)
  const [error, setError] = useState('')
  const id = `qe-fact-${k}`

  const submit = (e: FormEvent) => {
    e.preventDefault()
    // nothing changed, nothing written: hours kept as free text ("אחר הצהריים") open as two empty
    // fields, and saving those as they are must not erase the text
    if (draft.a === initial.a && draft.b === initial.b) return onCancel()
    const patch = factPatch(k, draft.a, draft.b)
    if (typeof patch === 'string') setError(qt[patch])
    else onSave(patch)
  }
  const a = (value: string) => setDraft((d) => ({ ...d, a: value }))

  return (
    <form className="qe-fact editing" onSubmit={submit}>
      <label htmlFor={id}>{qt.fact[k]}</label>
      {k === 'hours' ? (
        <span className="qe-two">
          <input id={id} type="time" value={draft.a} aria-label={qt.hoursFrom} onChange={(e) => a(e.target.value)} autoFocus />
          <input type="time" value={draft.b} aria-label={qt.hoursTo} onChange={(e) => setDraft((d) => ({ ...d, b: e.target.value }))} />
        </span>
      ) : k === 'lead' ? (
        <select id={id} value={draft.a} required onChange={(e) => a(e.target.value)} autoFocus>
          <option value="" disabled>
            {qt.leadPick}
          </option>
          {leads.map((l) => (
            <option key={l.id} value={l.id}>
              {l.label}
            </option>
          ))}
        </select>
      ) : (
        <input id={id} maxLength={80} {...FACT_INPUT[k]} value={draft.a} onChange={(e) => a(e.target.value)} autoFocus />
      )}
      {error && (
        <p className="qe-error" role="alert">
          {error}
        </p>
      )}
      <span className="qe-row">
        <button type="submit" className="btn-primary qe-sm">
          {qt.save}
        </button>
        <button type="button" className="btn-ghost qe-sm" onClick={onCancel}>
          {qt.cancel}
        </button>
      </span>
    </form>
  )
}

/** A line's own discount: how much, and whether that is a percent or shekels. */
export function DiscInput({ value, kind, bad, onChange }: { value: string; kind: LineDisc['kind']; bad: boolean; onChange: (value: string, kind: LineDisc['kind']) => void }) {
  const qt = useQT()
  return (
    <div className="qe-field" role="group" aria-label={qt.lineDisc}>
      {qt.lineDiscOpt}
      <span className="qe-disc">
        <input value={value} inputMode="decimal" dir="ltr" placeholder="0" aria-label={qt.lineDisc} aria-invalid={bad} onChange={(e) => onChange(e.target.value, kind)} />
        <select value={kind} aria-label={qt.lineDiscKind} onChange={(e) => onChange(value, e.target.value as LineDisc['kind'])}>
          <option value="pct">%</option>
          <option value="amount">₪</option>
        </select>
      </span>
    </div>
  )
}

function LineForm({
  line,
  onSave,
  onCancel,
  onDelete,
}: {
  /** the line being changed; none for a new free line */
  line?: VLine
  onSave: (draft: LineDraft) => void
  onCancel: () => void
  onDelete?: () => void
}) {
  const qt = useQT()
  const [name, setName] = useState(line?.name ?? '')
  const [desc, setDesc] = useState(line?.desc ?? '')
  const [qty, setQty] = useState(String(line?.qty ?? 1))
  const [price, setPrice] = useState(line ? String(line.price) : '')
  const [disc, setDisc] = useState(line?.disc ? String(line.disc.value) : '')
  const [discKind, setDiscKind] = useState<LineDisc['kind']>(line?.disc?.kind ?? 'pct')
  // which of the numbers the last save could not read
  const [bad, setBad] = useState<BadNumbers>({ qty: false, price: false, disc: false })

  const submit = (e: FormEvent) => {
    e.preventDefault()
    const draft = lineDraft({ name, desc, qty, price, disc, discKind })
    if ('bad' in draft) setBad(draft.bad)
    else onSave(draft)
  }

  return (
    <form className="qe-line editing" onSubmit={submit}>
      <div className="qe-fields">
        <label className="qe-field">
          {qt.lineName}
          <input value={name} required maxLength={NAME_MAX} onChange={(e) => setName(e.target.value)} autoFocus />
        </label>
        <label className="qe-field">
          {qt.itemDesc}
          <input value={desc} maxLength={DESC_MAX} onChange={(e) => setDesc(e.target.value)} />
        </label>
      </div>
      <div className="qe-two">
        <label className="qe-field">
          {qt.lineQty}
          <input value={qty} required inputMode="decimal" dir="ltr" aria-invalid={bad.qty} onChange={(e) => setQty(e.target.value)} />
        </label>
        <label className="qe-field">
          {qt.linePrice}
          <input value={price} required inputMode="decimal" dir="ltr" aria-invalid={bad.price} onChange={(e) => setPrice(e.target.value)} />
        </label>
      </div>
      <DiscInput
        value={disc}
        kind={discKind}
        bad={bad.disc}
        onChange={(value, kind) => {
          setDisc(value)
          setDiscKind(kind)
        }}
      />
      {(bad.qty || bad.price) && (
        <p className="qe-error" role="alert">
          {qt.lineBadNumber}
        </p>
      )}
      {bad.disc && (
        <p className="qe-error" role="alert">
          {qt.lineBadDisc}
        </p>
      )}
      <div className="qe-row">
        <button type="submit" className="btn-primary qe-sm" disabled={!name.trim()}>
          {qt.save}
        </button>
        <button type="button" className="btn-ghost qe-sm" onClick={onCancel}>
          {qt.cancel}
        </button>
        {onDelete && (
          <button type="button" className="btn-ghost qe-sm qe-danger" onClick={onDelete}>
            {qt.lineDelete}
          </button>
        )}
      </div>
    </form>
  )
}

/** What the customer asked and wrote, where it is about: a request beside its detail (decided in the
 *  שיחה tab), a conversation under its line, read and answered here. */
export interface EditAsks {
  requests: ChangeRequestRow[]
  threads: TalkThread[]
  canManage: boolean
  talking: Talking
  /** none of the screen's own writes is on its way */
  ready: boolean
  onRequests: () => void
}

/** A detail the customer asked to change: the value asked for; a tap opens the requests. */
function Asked({ r, onOpen }: { r: ChangeRequestRow | undefined; onOpen: () => void }) {
  const qt = useQT()
  if (!r) return null
  return (
    <button type="button" className="qe-fact-req" onClick={onOpen}>
      <span className="badge qe-badge-new">{qt.tkAsked}</span> {requestValue(r.field as RequestField, r.value_a, r.value_b)}
    </button>
  )
}

function Line({ line, onEdit, talk }: { line: VLine; onEdit?: () => void; talk?: ReactNode }) {
  const qt = useQT()
  return (
    <div className="qe-line" id={`ed-${line.id}`}>
      <div className="qe-line-top">
        <div>
          <div className="qe-line-name">{line.name}</div>
          {line.desc && <div className="qe-line-meta">{line.desc}</div>}
        </div>
        <div className="qe-line-total">
          <LineSum line={line} />
        </div>
      </div>
      <div className="qe-line-foot">
        <span className="qe-line-meta">
          <Each qty={line.qty} price={line.price} />
          {line.disc && (
            <>
              {' · '}
              <span className="line-off">
                {qt.lineDisc} <Off d={line.disc} />
              </span>
            </>
          )}
        </span>
        {onEdit && (
          <button type="button" className="qe-cbtn" onClick={onEdit}>
            <PenIcon />
            <span>{qt.edit}</span>
          </button>
        )}
      </div>
      {talk}
    </div>
  )
}

/** A text of the quote, shown — and, where it may be changed, edited in place. */
export function TextBlock({
  label,
  text,
  empty,
  max,
  rows = 3,
  canEdit,
  onSave,
}: {
  label: string
  text: string
  /** what stands in for a text that is empty */
  empty: string
  max: number
  rows?: number
  canEdit: boolean
  onSave: (text: string) => void
}) {
  const qt = useQT()
  // null: not being edited
  const [draft, setDraft] = useState<string | null>(null)
  if (draft === null || !canEdit)
    return (
      <div className="qe-text-v">
        <p>{text || empty}</p>
        {canEdit && (
          <button type="button" className="qe-cbtn" aria-label={qt.factEdit(label)} onClick={() => setDraft(text)}>
            <PenIcon />
            <span>{qt.edit}</span>
          </button>
        )}
      </div>
    )
  return (
    <form
      className="qe-stack"
      onSubmit={(e) => {
        e.preventDefault()
        if (draft.trim() !== text) onSave(draft.trim())
        setDraft(null)
      }}
    >
      <textarea value={draft} maxLength={max} rows={rows} aria-label={label} onChange={(e) => setDraft(e.target.value)} autoFocus />
      <span className="qe-row">
        <button type="submit" className="btn-primary qe-sm">
          {qt.save}
        </button>
        <button type="button" className="btn-ghost qe-sm" onClick={() => setDraft(null)}>
          {qt.cancel}
        </button>
      </span>
    </form>
  )
}

function PctInput({
  id,
  value,
  min = 0,
  disabled,
  onCommit,
}: {
  id: string
  value: number
  /** the least that can be typed */
  min?: number
  disabled: boolean
  onCommit: (n: number) => void
}) {
  // null: nothing typed, the stored value shows
  const [text, setText] = useState<string | null>(null)
  const read = text === null ? value : text.trim() === '' ? 0 : parsePct(text)
  const typed = read !== null && read !== value && read < min ? null : read
  const commit = () => {
    setText(null)
    if (typed !== null && typed !== value) onCommit(typed)
  }
  return (
    <input
      className="qe-mini"
      id={id}
      inputMode="decimal"
      dir="ltr"
      value={text ?? String(value)}
      disabled={disabled}
      aria-invalid={typed === null}
      onChange={(e) => setText(e.target.value)}
      onBlur={commit}
      onKeyDown={(e) => {
        if (e.key === 'Enter') e.currentTarget.blur()
      }}
    />
  )
}

export default function EditTab({
  row,
  content,
  totals,
  locked,
  leads,
  catalog,
  onRow,
  onContent,
  asks,
  focus,
  onWaive,
}: {
  row: QuoteRow
  content: VerticalContent
  totals: Totals
  /** nothing can be changed: no edit permission, a signed contract, or paid in full */
  locked: boolean
  /** every lead source, the archived ones too */
  leads: LeadSource[]
  catalog: CatalogItem[]
  onRow: (patch: Partial<QuoteRow>) => void
  onContent: (next: VerticalContent) => void
  asks?: EditAsks
  /** the line to bring into view when the tab opens (a jump from its conversation) */
  focus: Focus | null
  /** ask that no deposit be collected; none where that is not possible */
  onWaive?: () => void
}) {
  const qt = useQT()
  useEffect(() => {
    if (focus?.to) reveal(`ed-${focus.to}`)
  }, [focus])
  const [open, setOpen] = useState<Open>(null)
  const close = () => setOpen(null)
  // a quote that locks while a form is open (its status set to paid, say) closes the form with it
  const isOpen = (kind: NonNullable<Open>['kind'], of: string) => !locked && open?.kind === kind && open.of === of
  const pickable = leads.filter((l) => l.active || l.id === row.lead_source_id)
  const full = content.items.length >= MAX_LINES
  const talkOf = (t: TalkThread | undefined) =>
    asks && t && <InlineThread key={t.anchor} t={t} quoteId={row.id} canManage={asks.canManage} ready={asks.ready} talking={asks.talking} />
  const general = talkOf(asks?.threads.find((t) => t.anchor === 'general'))

  const pick = (vertical: Vertical, item: CatalogItem) => {
    const id = newLineId()
    onContent(addLine(content, vertical, draftFromCatalog(item, row.guests), item.id, id))
    // an item saved without a usual price needs one now
    if (item.price == null) setOpen({ kind: 'line', of: id })
  }

  return (
    <>
      <section className="qe-card qe-stack">
        <h2 className="qe-h">
          <img src={IMG.details} alt="" />
          {qt.edDetails}
        </h2>
        <div className="qe-facts">
          {FACT_KEYS.map((k) =>
            isOpen('fact', k) ? (
              <FactForm
                key={k}
                k={k}
                row={row}
                leads={pickable}
                onCancel={close}
                onSave={(patch) => {
                  onRow(patch)
                  close()
                }}
              />
            ) : (
              <div key={k} className="qe-fact">
                <span className="qe-fact-l">{qt.fact[k]}</span>
                <span className="qe-fact-v">{factValue(k, row, leads)}</span>
                {asks && <Asked r={asks.requests.find((x) => x.field === (k as string))} onOpen={asks.onRequests} />}
                {!locked && (k !== 'lead' || pickable.length > 0) && (
                  <button type="button" className="qe-pen" aria-label={qt.factEdit(qt.fact[k])} onClick={() => setOpen({ kind: 'fact', of: k })}>
                    <PenIcon />
                  </button>
                )}
              </div>
            ),
          )}
        </div>
      </section>

      {general && (
        <section className="qe-card">
          <h2 className="qe-h">{qt.tkGeneral}</h2>
          {general}
        </section>
      )}

      <h2 className="qe-h qe-grp">{qt.edBreakdown}</h2>
      {VERTICALS.map((v) => {
        const saved = catalog.filter((c) => c.vertical === v)
        const lines = linesOf(content, v)
        const picking = isOpen('pick', v)
        return (
          <section key={v} className="qe-card qe-vert" data-v={v}>
            <div className="qe-vert-head">
              <img src={IMG[v]} alt="" />
              <h3>{qt.vertical[v]}</h3>
              <Nis n={totals.byVertical[v]} />
            </div>
            {lines.map((l) =>
              isOpen('line', l.id) ? (
                <LineForm
                  key={l.id}
                  line={l}
                  onCancel={close}
                  onSave={(draft) => {
                    onContent(updateLine(content, l.id, draft))
                    close()
                  }}
                  onDelete={() => {
                    if (!confirm(qt.lineDeleteConfirm(l.name))) return
                    onContent(removeLine(content, l.id))
                    close()
                  }}
                />
              ) : (
                <Line
                  key={l.id}
                  line={l}
                  onEdit={locked ? undefined : () => setOpen({ kind: 'line', of: l.id })}
                  talk={talkOf(asks?.threads.find((t) => t.lineId === l.id))}
                />
              ),
            )}
            {lines.length === 0 && <p className="qe-empty">{qt.linesEmpty(qt.vertical[v])}</p>}
            {isOpen('add', v) && (
              <LineForm
                onCancel={close}
                onSave={(draft) => {
                  onContent(addLine(content, v, draft))
                  close()
                }}
              />
            )}
            {!locked &&
              (full ? (
                <p className="qe-empty">{qt.linesFull(MAX_LINES)}</p>
              ) : (
                <div className="qe-vert-foot">
                  <button type="button" className="btn-ghost qe-sm" aria-expanded={picking} onClick={() => setOpen(picking ? null : { kind: 'pick', of: v })}>
                    {qt.lineFromList}
                  </button>
                  <button type="button" className="btn-ghost qe-sm" onClick={() => setOpen({ kind: 'add', of: v })}>
                    {qt.lineFree}
                  </button>
                </div>
              ))}
            {picking && !full && (
              <div className="qe-picker">
                {saved.length === 0 && <p className="qe-empty">{qt.pickerEmpty}</p>}
                {saved.map((c) => (
                  <button key={c.id} type="button" onClick={() => pick(v, c)}>
                    <b>{c.name}</b>
                    {c.price == null ? <span className="qe-line-meta">{qt.itemNoPrice}</span> : <Nis n={c.price} />}
                    {c.description && <small>{c.description}</small>}
                  </button>
                ))}
              </div>
            )}
          </section>
        )
      })}

      <section className="qe-card qe-sum">
        <div className="qe-sum-head">
          <h2>{qt.sumTitle}</h2>
          <Wave />
        </div>
        <div className="qe-sum-rows">
          {VERTICALS.map((v) => (
            <div key={v} className="qe-sum-row">
              <span className="lab">{qt.vertical[v]}</span>
              <span className="val">
                <Nis n={totals.byVertical[v]} />
              </span>
            </div>
          ))}
          <div className="qe-sum-row rule">
            <span className="lab">{qt.sumBeforeDiscount}</span>
            <span className="val">
              <Nis n={totals.subtotal} />
            </span>
          </div>
          <div className="qe-sum-row">
            <label className="lab" htmlFor="qe-discount">
              {qt.sumDiscount}
            </label>
            <span className="qe-row">
              <PctInput id="qe-discount" value={content.discountPct} disabled={locked} onCommit={(n) => onContent(setDiscount(content, n))} />
              <span className="val">
                <Minus n={totals.discount} />
              </span>
            </span>
          </div>
          <p className="qe-sum-hint">{totals.discount ? qt.sumDiscountShown : qt.sumDiscountHidden}</p>
          <div className="qe-sum-row">
            <span className="lab">{qt.sumBeforeVat}</span>
            <span className="val">
              <Nis n={totals.net} />
            </span>
          </div>
          <div className="qe-sum-row">
            <label className="lab qe-check">
              <input type="checkbox" checked={content.tweaks.showVat} disabled={locked} onChange={(e) => onContent(setVat(content, e.target.checked))} />
              {qt.sumVat(vatPercent(content.vatRate))}
            </label>
            <span className="val">
              <Nis n={totals.vat} />
            </span>
          </div>
        </div>
        <div className="qe-sum-total">
          <span className="lab">
            {qt.sumTotal}
            <small>{content.tweaks.showVat ? qt.vatIncluded : qt.sumNoVat}</small>
          </span>
          <span className="val">
            <Nis n={totals.total} />
          </span>
        </div>
        <div className="qe-sum-pay">
          <div className="qe-sum-row">
            <span className="qe-row">
              <label className="lab" htmlFor="qe-deposit">
                {qt.sumDeposit}
              </label>
              <PctInput id="qe-deposit" value={content.depositPct} min={DEPOSIT_MIN} disabled={locked} onCommit={(n) => onContent(setDeposit(content, n))} />
            </span>
            <span className="val">
              <Nis n={totals.deposit} />
            </span>
          </div>
          {onWaive && (
            <button type="button" className="btn-ghost qe-sm qe-waive" onClick={onWaive}>
              {qt.amWaive}
            </button>
          )}
          <div className="qe-sum-row">
            <span className="lab">{qt.sumBalance}</span>
            <span className="val">
              <Nis n={totals.balance} />
            </span>
          </div>
        </div>
      </section>

      <section className="qe-card qe-stack">
        <div className="qe-h-row">
          <h2 className="qe-h">{qt.textsTitle}</h2>
          <span className="qe-hint">{qt.textsHint}</span>
        </div>
        {(['terms', 'cancellation'] as const).map((key) => {
          const label = key === 'terms' ? qt.defTerms : qt.defCancel
          return (
            <div key={key} className="qe-stack">
              <h3 className="qe-sub">{label}</h3>
              <TextBlock
                label={label}
                text={content[key]}
                empty={qt.textEmpty}
                max={TEXT_MAX}
                rows={5}
                canEdit={!locked}
                onSave={(text) => onContent({ ...content, [key]: text })}
              />
            </div>
          )
        })}
      </section>
    </>
  )
}
