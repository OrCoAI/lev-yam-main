// The page's PDF buttons: the quote, open or agreed (QuoteDoc, ContractDoc), and the contract (ContractDoc).
import { useState } from 'react'
import { useT } from './i18n'
import { DownIcon } from './icons'
import { printPdf, type PrintWhat } from './print'

/**
 * A button that saves part of the page as a PDF, with the line under it that says how (or, when
 * no print window opened, what to do instead). `what` picks the print mode: the contract, or the
 * quote alone.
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
