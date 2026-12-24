// A screen that prints a document: the print rules that drop the platform's chrome hang on a
// body class (quote-doc.css), and the PDF a browser saves is named by the page's title.
import { useEffect } from 'react'

export function usePaperPage(title: string | undefined) {
  useEffect(() => {
    document.body.classList.add('lq-doc-open')
    return () => document.body.classList.remove('lq-doc-open')
  }, [])

  useEffect(() => {
    if (!title) return
    const before = document.title
    document.title = title
    return () => {
      document.title = before
    }
  }, [title])
}
