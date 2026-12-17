// The page's PDF buttons: the open quote (QuoteDoc), the agreed quote and the signed contract (ContractDoc).
import { useState } from 'react'
import { useT } from './i18n'
import { DownIcon } from './icons'
import { printPdf, type PrintWhat } from './print'

/**
 * A button that saves part of the page as a PDF, with the line under it that says how (or, when
 * no print window opened, what to do instead). `what` picks the print mode: the whole contract,
 * only the agreed quote, or the open quote as it stands.
 */
export function PdfButton({ what, label, fileTitle }: { what: PrintWhat; label: string; fileTitle: string }) {
  const { t } = useT()
  const [noPrint, setNoPrint] = useState(false)
  return (
    <div className="pdf-signed">
      <button
        className="btn ghost sm"
        type="button"
        onClick={() => {
          setNoPrint(false)
          printPdf(what, fileTitle, setNoPrint)
        }}
      >
        <DownIcon />
        <span>{label}</span>
      </button>
      <p className="small soft" role="status">
        {t(noPrint ? 'pdfNoPrint' : 'pdfHow')}
      </p>
    </div>
  )
}
