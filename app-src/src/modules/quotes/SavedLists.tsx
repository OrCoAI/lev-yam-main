// "רשימות שמורות" — what Lev Yam offers in each vertical, and where customers come from
// (62_quotes_catalog.sql). Anyone with quotes.view reads it; changing it needs quotes.settings,
// which the database enforces. Removing an entry archives it: quotes that name it keep it.
// Layout from the owner's approved mock (2026-12-17): a card per vertical, then the lead sources.
import { useEffect, useState } from 'react'
import type { FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { PERM, useCan } from '../../lib/permissions'
import {
  addCatalogItem,
  addLeadSource,
  archiveCatalogItem,
  archiveLeadSource,
  listCatalog,
  listLeadSources,
} from './api'
import { parseAmount } from './content'
import { ILS } from './format'
import { homePlace } from './home-place'
import { useQT } from './i18n'
import { IMG } from './link/icons'
import { VERTICALS } from './types'
import type { CatalogItem, LeadSource, Vertical } from './types'

const nextSort = (rows: { sort: number }[]) => rows.reduce((m, r) => Math.max(m, r.sort), 0) + 10

/** '' → no usual price; otherwise an amount as the quote screen reads one, or undefined when unreadable */
function parsePrice(text: string): number | null | undefined {
  return text.replace(/[\s₪]/g, '') === '' ? null : (parseAmount(text, 2) ?? undefined)
}

function VerticalCard({
  vertical,
  items,
  canEdit,
  onAdd,
  onRemove,
}: {
  vertical: Vertical
  items: CatalogItem[]
  canEdit: boolean
  /** resolves false when the item was not saved (the error was shown) */
  onAdd: (vertical: Vertical, name: string, description: string, price: number | null) => Promise<boolean>
  onRemove: (item: CatalogItem) => void
}) {
  const qt = useQT()
  const [name, setName] = useState('')
  const [desc, setDesc] = useState('')
  const [price, setPrice] = useState('')
  const [saving, setSaving] = useState(false)
  const parsed = parsePrice(price)
  const ready = name.trim() !== '' && parsed !== undefined && !saving

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    if (!ready) return
    setSaving(true)
    if (await onAdd(vertical, name.trim(), desc.trim(), parsed ?? null)) {
      setName('')
      setDesc('')
      setPrice('')
    }
    setSaving(false)
  }

  return (
    <section className="ql-card" data-v={vertical}>
      <div className="ql-vh">
        <img src={IMG[vertical]} alt="" />
        <h2>{qt.vertical[vertical]}</h2>
        <span className="ql-count">{items.length}</span>
      </div>
      {items.length === 0 ? (
        <p className="ql-empty">{qt.verticalEmpty}</p>
      ) : (
        items.map((it) => (
          <div key={it.id} className="ql-row">
            <div className="ql-row-main">
              <b>{it.name}</b>
              {it.description && <div className="ql-row-desc">{it.description}</div>}
            </div>
            <span className={'ql-price' + (it.price == null ? ' none' : '')}>
              {it.price == null ? qt.itemNoPrice : ILS(it.price)}
            </span>
            {canEdit && (
              <button type="button" className="ql-remove" onClick={() => onRemove(it)}>
                {qt.itemRemove}
              </button>
            )}
          </div>
        ))
      )}
      {canEdit && (
        <form className="ql-add" onSubmit={submit}>
          <label className="ql-field ql-grow">
            {qt.itemName}
            <input value={name} maxLength={120} required onChange={(e) => setName(e.target.value)} />
          </label>
          <label className="ql-field ql-grow">
            {qt.itemDesc}
            <input value={desc} maxLength={500} onChange={(e) => setDesc(e.target.value)} />
          </label>
          <label className="ql-field ql-price-field">
            {qt.itemPrice}
            <input
              value={price}
              inputMode="decimal"
              dir="ltr"
              aria-invalid={parsed === undefined}
              onChange={(e) => setPrice(e.target.value)}
            />
          </label>
          <button type="submit" className="btn-primary ql-add-btn" disabled={!ready}>
            {qt.itemAdd}
          </button>
        </form>
      )}
    </section>
  )
}

function LeadSources({ canEdit }: { canEdit: boolean }) {
  const qt = useQT()
  const [leads, setLeads] = useState<LeadSource[] | null>(null)
  const [label, setLabel] = useState('')
  const [saving, setSaving] = useState(false)

  useEffect(() => {
    listLeadSources()
      .then(setLeads)
      .catch((e: Error) => {
        setLeads([])
        alert(e.message)
      })
  }, [])

  if (leads === null) return <div className="muted">{qt.loading}</div>

  const add = async (e: FormEvent) => {
    e.preventDefault()
    const t = label.trim()
    if (!t || saving) return
    if (leads.some((l) => l.label.trim().toLowerCase() === t.toLowerCase())) {
      alert(qt.leadExists)
      return
    }
    setSaving(true)
    try {
      const row = await addLeadSource(t, nextSort(leads))
      setLeads([...leads, row])
      setLabel('')
    } catch (err) {
      alert((err as Error).message)
    } finally {
      setSaving(false)
    }
  }

  const remove = (l: LeadSource) => {
    if (!confirm(qt.leadRemoveConfirm(l.label))) return
    archiveLeadSource(l.id)
      .then(() => setLeads((cur) => (cur ?? []).filter((x) => x.id !== l.id)))
      .catch((err: Error) => alert(err.message))
  }

  return (
    <section className="ql-card ql-leads">
      <h2>{qt.leadsTitle}</h2>
      <p className="ql-help">{qt.leadsHelp}</p>
      <div className="ql-chips">
        {leads.map((l) => (
          <span key={l.id} className="ql-chip">
            {l.label}
            {canEdit && (
              <button type="button" aria-label={`${qt.itemRemove}: ${l.label}`} onClick={() => remove(l)}>
                ×
              </button>
            )}
          </span>
        ))}
      </div>
      {canEdit && (
        <form className="ql-add" onSubmit={add}>
          <input
            className="ql-lead-input"
            value={label}
            maxLength={60}
            placeholder={qt.leadAddPlaceholder}
            aria-label={qt.leadAddPlaceholder}
            onChange={(e) => setLabel(e.target.value)}
          />
          <button type="submit" className="btn-primary ql-add-btn" disabled={!label.trim() || saving}>
            {qt.itemAdd}
          </button>
        </form>
      )}
    </section>
  )
}

export default function SavedLists() {
  const qt = useQT()
  const canEdit = useCan(PERM.quotesSettings)
  const [items, setItems] = useState<CatalogItem[] | null>(null)
  const [error, setError] = useState('')

  useEffect(() => {
    listCatalog()
      .then(setItems)
      .catch((e: Error) => setError(e.message))
  }, [])

  const add = async (vertical: Vertical, name: string, description: string, price: number | null): Promise<boolean> => {
    const cur = items ?? []
    try {
      const row = await addCatalogItem({
        vertical,
        name,
        description,
        price,
        sort: nextSort(cur.filter((i) => i.vertical === vertical)),
      })
      setItems((now) => [...(now ?? []), row])
      return true
    } catch (e) {
      alert((e as Error).message)
      return false
    }
  }

  const remove = (item: CatalogItem) => {
    if (!confirm(qt.itemRemoveConfirm(item.name))) return
    archiveCatalogItem(item.id)
      .then(() => setItems((cur) => (cur ?? []).filter((i) => i.id !== item.id)))
      .catch((e: Error) => alert(e.message))
  }

  return (
    <div className="qdash ql">
      <Link to={`/quotes${homePlace.search}`} className="ql-back">
        → {qt.listsBack}
      </Link>
      <div>
        <h1 className="q-title">{qt.listsBtn}</h1>
        <p className="ql-help">{qt.listsHelp}</p>
        {!canEdit && <p className="ql-help ql-ro">{qt.listsReadOnly}</p>}
      </div>
      {error ? (
        <div className="card notice">
          {qt.errorLoad} {error}
        </div>
      ) : items === null ? (
        <div className="muted">{qt.loading}</div>
      ) : (
        VERTICALS.map((v) => (
          <VerticalCard
            key={v}
            vertical={v}
            items={items.filter((i) => i.vertical === v)}
            canEdit={canEdit}
            onAdd={add}
            onRemove={remove}
          />
        ))
      )}
      <LeadSources canEdit={canEdit} />
    </div>
  )
}
