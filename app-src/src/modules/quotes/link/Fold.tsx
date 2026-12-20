// A section of the page that folds once the contract is signed. Before the signing every section
// is open, as it always was; after it every section, the signatures included, folds to its heading.
// An `early` section (the conversation) folds from the contract step, before the signing. Printing
// unfolds everything (link.css), so the PDF always carries the whole contract.
import type { ReactNode } from 'react'
import { ChevIcon } from './icons'
import { useLink } from './store'
import type { FoldKey } from './types'

export function Fold({
  k,
  early = false,
  icon,
  title,
  tools,
  children,
}: {
  k: FoldKey
  /** folds from the contract step on, not only once the contract is signed */
  early?: boolean
  /** the section's brand icon, as the section titles carry it */
  icon?: string
  title: ReactNode
  /** shown beside the title while the section is open (e.g. "open all clauses") */
  tools?: ReactNode
  children: ReactNode
}) {
  const { s, isSigned, act } = useLink()
  const head = (
    <>
      {icon && <img src={icon} alt="" />}
      {title}
    </>
  )
  if (!isSigned && !early) {
    return (
      <section className="sheet" id={`sec-${k}`}>
        <div className="sheet-h">
          <h2 className="t">{head}</h2>
          {tools}
        </div>
        {children}
      </section>
    )
  }
  const open = s.unfolded.includes(k)
  return (
    <section className={open ? 'sheet fold on' : 'sheet fold'} id={`sec-${k}`}>
      <div className="fold-top">
        <h2 className="t fold-t">
          <button className="fold-h" type="button" aria-expanded={open} aria-controls={`sb-${k}`} onClick={() => act.toggleSection(k)}>
            {head}
            <ChevIcon />
          </button>
        </h2>
        {open && tools}
      </div>
      <div className="fold-b" id={`sb-${k}`} hidden={!open}>
        {children}
      </div>
    </section>
  )
}
