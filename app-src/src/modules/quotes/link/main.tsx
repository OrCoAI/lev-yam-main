// Entry of the customer's page of a shared quote, served at levyam.com/quote/ (ADR 0083).
// Its own bundle: nothing from the staff app, no analytics, no network call.
// GitHub Pages sends no headers, so nothing stops another site from putting this page in a frame
// and laying its own buttons over an approve or a sign. Inside a frame the page opens no quote.
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { QuoteLinkApp } from './QuoteLinkApp'
import './link.css'

/** True inside any frame. A browser that will not say (the comparison throws) is treated as framed. */
function framed(): boolean {
  try {
    return window.top !== window.self
  } catch {
    return true
  }
}

const root = document.getElementById('root')
if (root) {
  createRoot(root).render(
    <StrictMode>
      <QuoteLinkApp sealed={framed()} />
    </StrictMode>,
  )
}
