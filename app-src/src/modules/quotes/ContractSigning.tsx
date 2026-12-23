// The contract's signing on the contract screen. Once signed: who signed, how, when, and — for a
// signing on the link — the ID or company number, the address, the device and the signature as
// drawn; for one on paper, the signed file, opened through a short-lived address (never shown in
// an <img>). Before: Lev Yam's fallback, a paper signature recorded with the signed file
// (68_quotes_signing.sql, quotes.mark_signed_paper), or a contract the customer will not sign closed
// with Lev Yam's own signature (quotes.sign_without_customer, the owner role's alone). The record is read with quotes.contracts and
// quotes.view; without them the card says only what the contract row says.
import { useState, type FormEvent, type ReactNode } from 'react'
import { markSignedPaper, SIGNED_FILE_TYPES, signedFileOk, signedFileUrl, signWithoutCustomer, uploadSignedFile } from './api'
import { formatDate } from './format'
import { useQT } from './i18n'
import { Drawn } from './link/ContractDoc'
import { Num } from './link/format'
import { isSignaturePng } from './link/read'
import { IMG } from './link/icons'
import type { ContractRow, SignatureRow } from './types'

/** a moment as the owner reads it: the day as formatDate writes it, and the time, in Israel */
const when = (iso: string): string =>
  new Date(iso).toLocaleString('en-GB', { timeZone: 'Asia/Jerusalem', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' }).replace(',', '')

function Cell({ label, children, wide = false }: { label: string; children: ReactNode; wide?: boolean }) {
  return (
    <div className={wide ? 'qe-fact wide' : 'qe-fact'}>
      <span className="qe-fact-l">{label}</span>
      <span className="qe-fact-v">{children}</span>
    </div>
  )
}

/** Opens the signed file in a new tab, by an address that lasts a minute. */
function FileButton({ path }: { path: string }) {
  const qt = useQT()
  const open = async () => {
    // opened before the address is asked for, so the browser does not take it for a pop-up; cut off
    // from this page at once (the file is shown by the browser, never by the app)
    const tab = window.open('', '_blank')
    if (!tab) return alert(qt.sgPopup)
    tab.opener = null
    try {
      tab.location.href = await signedFileUrl(path)
    } catch (e) {
      tab.close()
      alert((e as Error).message)
    }
  }
  return (
    <button type="button" className="btn-ghost qe-sm" onClick={() => void open()}>
      {qt.sgFile}
    </button>
  )
}

function Record({ row, sig }: { row: ContractRow; sig: SignatureRow | null | undefined }) {
  const qt = useQT()
  const path = row.document_path
  return (
    <section className="qe-card qe-stack">
      <h2 className="qe-h">
        <img src={IMG.signedTitle} alt="" />
        {sig ? ({ link: qt.sgOnLink, paper: qt.sgOnPaper, owner: qt.sgByUs }[sig.method]) : qt.sgTitle}
      </h2>
      {sig === null && <p className="qe-hint">{qt.sgNoRecord}</p>}
      <div className="qe-facts">
        <Cell label={qt.sgName}>{sig?.signer_name ?? row.signed_name ?? '—'}</Cell>
        <Cell label={qt.sgAt}>
          <Num>{sig ? when(sig.signed_at) : row.signed_date ? formatDate(row.signed_date) : '—'}</Num>
        </Cell>
        {sig?.method === 'link' && (
          <>
            <Cell label={qt.sgId}>
              <Num>{sig.id_number ?? '—'}</Num>
            </Cell>
            <Cell label={qt.sgVersion}>
              <Num>{sig.version ?? '—'}</Num>
            </Cell>
            <Cell label={qt.sgIp}>
              <span dir="ltr">{sig.ip ?? '—'}</span>
            </Cell>
            <Cell label={qt.sgDevice} wide>
              <span dir="ltr" className="qe-hint">{sig.user_agent ?? '—'}</span>
            </Cell>
          </>
        )}
      </div>
      {sig?.strokes && sig.strokes.length > 0 && (
        <div className="cs-ink">
          <Drawn strokes={sig.strokes} />
        </div>
      )}
      {sig?.method === 'owner' && isSignaturePng(sig.owner_signature) && <img className="sg-us" src={sig.owner_signature} alt="" />}
      {path && (
        <div className="qe-row">
          <FileButton path={path} />
        </div>
      )}
    </section>
  )
}

/** Lev Yam records a paper signature: the signed file, then who signed it. */
function PaperForm({ row, customer, disabled, onSigned }: { row: ContractRow; customer: string; disabled: boolean; onSigned: (row: ContractRow) => void }) {
  const qt = useQT()
  const [file, setFile] = useState<File | null>(null)
  const [name, setName] = useState(customer)
  const [busy, setBusy] = useState(false)
  const fileOk = signedFileOk(file)

  const submit = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    if (!signedFileOk(file) || !name.trim() || !confirm(qt.sgPaperConfirm)) return
    setBusy(true)
    try {
      const path = await uploadSignedFile(row.quote_id, file)
      onSigned(await markSignedPaper(row, path, name.trim()))
    } catch (err) {
      alert((err as Error).message)
    } finally {
      setBusy(false)
    }
  }

  return (
    <section className="qe-card">
      <form className="qe-stack" onSubmit={(e) => void submit(e)}>
        <h2 className="qe-h">
          <img src={IMG.sign} alt="" />
          {qt.sgPaperTitle}
        </h2>
        <p className="qe-hint">{qt.sgPaperHint}</p>
        <div className="qe-fields">
          <label className="qe-field">
            {qt.sgPaperFile}
            <input
              type="file"
              accept={Object.keys(SIGNED_FILE_TYPES).join(',')}
              aria-invalid={!!file && !fileOk}
              onChange={(e) => setFile(e.target.files?.[0] ?? null)}
            />
          </label>
          <label className="qe-field">
            {qt.sgName}
            <input required maxLength={80} value={name} onChange={(e) => setName(e.target.value)} />
          </label>
        </div>
        {file && !fileOk && <p className="qe-hint">{qt.sgBadFile}</p>}
        <div className="qe-row">
          <button type="submit" className="btn-primary qe-sm" disabled={disabled || busy || !fileOk || !name.trim()}>
            {qt.sgPaperGo}
          </button>
        </div>
      </form>
    </section>
  )
}

/** Lev Yam closes the contract with its own signature: the customer approved the quote and will not sign. */
function AloneForm({ row, disabled, onSigned }: { row: ContractRow; disabled: boolean; onSigned: (row: ContractRow) => void }) {
  const qt = useQT()
  const [busy, setBusy] = useState(false)
  const close = async () => {
    if (!confirm(qt.sgAloneConfirm)) return
    setBusy(true)
    try {
      onSigned(await signWithoutCustomer(row))
    } catch (err) {
      alert((err as Error).message)
    } finally {
      setBusy(false)
    }
  }
  return (
    <section className="qe-card qe-stack">
      <h2 className="qe-h">
        <img src={IMG.sign} alt="" />
        {qt.sgAloneTitle}
      </h2>
      <p className="qe-hint">{qt.sgAloneHint}</p>
      <div className="qe-row">
        <button type="button" className="btn-ghost qe-sm" disabled={disabled || busy} onClick={() => void close()}>
          {qt.sgAloneGo}
        </button>
      </div>
    </section>
  )
}

export default function ContractSigning({
  row,
  sig,
  customer,
  canContracts,
  canAlone,
  disabled,
  onSigned,
}: {
  row: ContractRow
  /** the signing record: null when there is none (or it is not readable without quotes.contracts), undefined until read */
  sig: SignatureRow | null | undefined
  /** the name the paper form starts with */
  customer: string
  canContracts: boolean
  /** may close it with Lev Yam's signature alone */
  canAlone: boolean
  /** something else is on its way: nothing is recorded meanwhile */
  disabled: boolean
  onSigned: (row: ContractRow) => void
}) {
  if (row.status === 'signed') return <Record row={row} sig={sig} />
  if (!canContracts) return null
  return (
    <>
      <PaperForm row={row} customer={customer} disabled={disabled} onSigned={onSigned} />
      {canAlone && <AloneForm row={row} disabled={disabled} onSigned={onSigned} />}
    </>
  )
}
