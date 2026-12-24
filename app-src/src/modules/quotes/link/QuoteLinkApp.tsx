// The customer's page of a shared quote. The URL fragment says which quote to open (load.ts):
// a real link's token is sent to the quote-link function (net.ts) and the published version it
// answers is shown, with the conversation and the agreement; once both sides approved, the
// contract. Every write — a message, a change request, the approval — goes to the function, and
// the page shows what it answers, never what it sent. A fragment that opens nothing shows the
// closed card, with no data on the page. In the dev server `#demo*` opens the made-up quote,
// whose actions change the in-memory state below and nothing else.
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { ActionCard } from './ActionCard'
import { ApproveModal } from './ApproveModal'
import { ClosedCard, type CardKind } from './ClosedCard'
import { ContractDoc } from './ContractDoc'
import { acceptRequests } from './demo'
import { DemoStrip } from './DemoStrip'
import { Dock } from './Dock'
import { Hero } from './Hero'
import { PrintDoc } from './PrintDoc'
import { QuoteDoc } from './QuoteDoc'
import { Steps } from './Steps'
import { Num, WA_DISPLAY } from './format'
import { LangContext, translate } from './i18n'
import { LOGO } from './icons'
import { DEMO, loadDemo, tokenOf, type Loaded } from './load'
import { fetchLink, reportSeen, sendWrite, writeMark, type LinkWrite } from './net'
import { guardPrints } from './print'
import { withContract, type More } from './read'
import { LinkContext, clauseAnchor, clauseOf, enter, lineAnchor, factRaw, hoursInOrder, packStrokes, type DemoActions, type LinkActions, type LinkContextValue, type WriteResult } from './store'
import { carry, inTheMiddle, keepNew, sameDoc } from './refresh'
import { computeTotals } from './totals'
import type { FoldKey, Lang, LinkState, View } from './types'
import { UpdateBar, type Update } from './UpdateBar'
import { useDemoHash } from './useDemoHash'
import { usePoll } from './usePoll'
import { hasContract, isSignedView, signedView } from './view'

/**
 * `ids`: the first of these elements that is on the page. `within`: a part of it to bring into
 * view instead when the element is taller than the free part of the screen.
 */
type Scroll = 'top' | { ids: string[]; block: ScrollLogicalPosition; within?: string }

/** how often an open page asks for its quote again: well under what a link may ask in a minute (link_open) */
const ASK_MS = 20_000

/** px of air kept under the sticky block */
const TOP_AIR = 9

const nextSeq = (threads: LinkState['threads']): number => Math.max(0, ...Object.values(threads).flatMap((list) => list.map((m) => m.seq))) + 1

const clearNew = (s: LinkState, id: string): LinkState['threads'] =>
  s.threads[id] ? { ...s.threads, [id]: s.threads[id].map((m) => ({ ...m, isNew: false })) } : s.threads

/** A write's answer on the page: the conversation, and — when it sends them — the agreement and the
 *  contract, which also decide the view (the contract opens once both sides agreed, the signed view
 *  once it is signed). */
function applyMore(p: LinkState, more: More): LinkState {
  const next: LinkState = { ...p, ...more.talk, threads: keepNew(p.threads, more.talk.threads), agreement: more.agreement ?? p.agreement }
  if (!more.deal) return next
  const { contract: c, payment } = more.deal
  const shown = { ...withContract(next, c), payment }
  // signed, the payment decides; an unsigned contract opens the contract; its absence leaves it
  const view = payment ? signedView(payment)
    : c ? 'contract' : next.view === 'contract' ? 'quote' : next.view
  return view === next.view ? shown : enter(shown, view)
}

/** `sealed`: the page may not open any quote (it sits inside someone else's frame) and shows the
 *  closed card — and never asks for one: the fetch below does not run. */
export function QuoteLinkApp({ sealed = false }: { sealed?: boolean }) {
  const [lang, setLang] = useState<Lang>('he')
  // the real link's token, read once; a framed page has none
  const [token] = useState(() => (sealed ? null : tokenOf(window.location.hash)))
  // null = the link opens nothing (yet): a card, and no quote data on the page
  const [loaded, setLoaded] = useState<Loaded | null>(() => (sealed || token ? null : loadDemo(window.location.hash)))
  const [card, setCard] = useState<CardKind>(token ? 'loading' : 'closed')
  const [attempt, setAttempt] = useState(0)
  // an approval or a signature met a newer quote: said on the card once the page has loaded it
  const [updated, setUpdated] = useState<null | 'due' | 'shown'>(null)
  // a newer version came onto the page by itself, or waits because the customer is in the middle of something
  const [news, setNews] = useState<Update | null>(null)
  const s = loaded?.state ?? null
  const isDemo = loaded?.isDemo ?? false
  const hasQuote = s !== null
  // the demo follows the fragment; a real link's page never does
  const showDemo = useDemoHash(loaded, setLoaded, DEMO && !sealed && !token)

  // what is on the page, for an answer that arrives later, and the answer it came from
  const onPage = useRef(s)
  useEffect(() => {
    onPage.current = s
  }, [s])
  // ...with the writes made by then: after one the page shows more, so the same answer is news again
  const last = useRef({ raw: '', at: 0 })

  /** An answer goes on the page; Lev Yam is told when it brought something to see: a version, a message. */
  const show = useCallback(
    (answer: { loaded: Loaded; raw: string }) => {
      const was = onPage.current
      const v = answer.loaded.state.quote.version
      last.current = { raw: answer.raw, at: writeMark() }
      setLoaded((prev) => (prev ? { ...answer.loaded, state: carry(prev.state, answer.loaded.state) } : answer.loaded))
      setNews((n) => (was && was.quote.version !== v ? { kind: 'shown', version: v } : n?.kind === 'waits' ? null : n))
      const fresh = Object.values(answer.loaded.state.threads).some((list) => list.some((m) => m.isNew))
      if (token && (!was || was.quote.version !== v || fresh)) reportSeen(token, v)
    },
    [token],
  )

  // A real link: one ask per attempt; the answer is shown as it came, or the matching card.
  useEffect(() => {
    if (!token) return
    const stop = new AbortController()
    void fetchLink(token, stop.signal).then((answer) => {
      if (stop.signal.aborted) return
      if (answer.kind === 'open') {
        show(answer)
        setUpdated((u) => u && 'shown')
      } else {
        // a link that closed while its page was open takes the quote off the screen; a failed
        // ask again keeps what is already shown
        if (answer.kind === 'closed') setLoaded(null)
        setCard(answer.kind)
      }
    })
    return () => stop.abort()
  }, [token, attempt, show])

  // Lev Yam's side shows by itself: a new version, a reply, their approval, a payment. An answer that
  // would take away what the customer is in the middle of waits, and the page says so.
  usePoll(token !== null && hasQuote, ASK_MS, async () => {
    // an answer asked for before a write began or ended is older than the page
    const at = writeMark()
    const answer = await fetchLink(token ?? '')
    const now = onPage.current
    if (writeMark() !== at || !now || answer.kind === 'failed') return
    if (answer.kind === 'closed') {
      setLoaded(null)
      setCard('closed')
    } else if (answer.raw !== last.current.raw || last.current.at !== at) {
      const typed = [...document.querySelectorAll('textarea')].some((el) => el.value.trim())
      if (!sameDoc(now, answer.loaded.state) && inTheMiddle(now, typed)) setNews({ kind: 'waits' })
      else show(answer)
    }
  })

  // Another fragment on a real link's page — typed, or followed from another link — is a new
  // page: it reloads from scratch, so nothing of this quote stays on screen with another address.
  useEffect(() => {
    if (!token) return
    const onHash = () => window.location.reload()
    window.addEventListener('hashchange', onHash)
    return () => window.removeEventListener('hashchange', onHash)
  }, [token])
  // the scroll the last action asked for; a new object each time, so the effect below runs once per ask
  const [scrollAsk, setScrollAsk] = useState<{ want: Scroll } | null>(null)

  /** Change the open quote's state; a closed page has none. */
  const update = useCallback((fn: (prev: LinkState) => LinkState) => setLoaded((prev) => (prev ? { ...prev, state: fn(prev.state) } : prev)), [])

  /** A real link's write: the page takes what the answer carries, and nothing it sent; a newer
   *  version or a closed quote loads the page afresh. */
  const write = useCallback(
    async (body: LinkWrite, after: (p: LinkState) => Partial<LinkState>): Promise<WriteResult> => {
      if (!token) return 'sendFailed'
      const answer = await sendWrite(token, body)
      if (answer.kind === 'ok') {
        setUpdated(null)
        update((p) => {
          const next = applyMore(p, answer.more)
          return { ...next, ...after(next) }
        })
        return null
      }
      if (answer.kind === 'busy') return 'sendBusy'
      if (answer.kind === 'stale' || answer.kind === 'closed') {
        if (body.action === 'approve' || body.action === 'sign') setUpdated('due')
        setAttempt((n) => n + 1)
        return answer.kind === 'stale' ? 'sendStale' : 'sendClosed'
      }
      return answer.kind === 'invalid' ? { why: answer.why } : 'sendFailed'
    },
    [token, update],
  )

  useEffect(guardPrints, [])

  useEffect(() => {
    document.documentElement.lang = lang
    document.documentElement.dir = 'rtl'
    // generic on purpose: a tab title is shown in history and shared screens, so never the quote or the customer
    document.title = translate(lang, 'docTitle')
  }, [lang])

  // The real height of the sticky block at the top (it grows with the demo strip), given to the
  // stylesheet: the desktop side column starts under it, and a scrolled-to target stops below it.
  const stick = useRef<HTMLDivElement>(null)
  const foot = useRef<HTMLElement>(null)
  const aside = useRef<HTMLElement>(null)
  const body = useRef<HTMLElement>(null)
  useEffect(() => {
    const top = stick.current
    const end = foot.current
    if (!top || !end || typeof ResizeObserver === 'undefined') return
    // How far the page's end (its bottom padding and the footer) has come up into the window: the
    // desktop side column reaches the window's bottom edge and gives up exactly that much at the end.
    let frame = 0
    const onScroll = () => {
      cancelAnimationFrame(frame)
      frame = requestAnimationFrame(() => {
        const css = document.documentElement.style
        const pageEnd = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--page-end')) || 0
        const inView = window.innerHeight - (end.getBoundingClientRect().top - pageEnd)
        // Before the column sticks (the page's top, the step bar still above it) it sits lower than
        // where it will stick: it gives up that much too, so its bottom still meets the window's.
        const side = aside.current
        const sticks = side ? getComputedStyle(side) : null
        const down = side && sticks?.position === 'sticky' ? side.getBoundingClientRect().top - parseFloat(sticks.top) : 0
        // never taller than the document beside it, or on a short page it alone would push the footer down
        const mainH = body.current?.getBoundingClientRect().height ?? 0
        // every read above, every write below (a write between reads forces a second layout), and
        // only a value that changed, so a scroll in the page's middle restyles nothing
        const put = (name: string, px: number) => {
          const v = `${Math.max(0, Math.round(px))}px`
          if (css.getPropertyValue(name) !== v) css.setProperty(name, v)
        }
        put('--end-in', inView)
        put('--side-down', down)
        put('--main-h', mainH + 8)
      })
    }
    const watch = new ResizeObserver(() => {
      document.documentElement.style.setProperty('--top-h', `${Math.round(top.getBoundingClientRect().height) + TOP_AIR}px`)
      onScroll()
    })
    watch.observe(top)
    watch.observe(end)
    // a fold opening or closing moves the footer without a scroll: measure again
    if (body.current) watch.observe(body.current)
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    window.addEventListener('resize', onScroll)
    return () => {
      watch.disconnect()
      cancelAnimationFrame(frame)
      window.removeEventListener('scroll', onScroll)
      window.removeEventListener('resize', onScroll)
    }
    // again once a real link's quote arrives: the main column and the side one exist only then
  }, [hasQuote])

  // runs after the render that the same action caused, so the target is already on the page
  useEffect(() => {
    if (!scrollAsk) return
    const { want } = scrollAsk
    if (want === 'top') {
      window.scrollTo(0, 0)
      return
    }
    const el = want.ids.map((id) => document.getElementById(id)).find(Boolean)
    const part = want.within ? document.getElementById(want.within) : null
    // what the sticky block at the top and the phone dock leave free (the stylesheet's scroll padding)
    const pad = getComputedStyle(document.documentElement)
    const free = window.innerHeight - (parseFloat(pad.scrollPaddingTop) || 0) - (parseFloat(pad.scrollPaddingBottom) || 0)
    if (el && part && part !== el && el.getBoundingClientRect().height > free) part.scrollIntoView({ block: 'nearest', behavior: 'smooth' })
    else el?.scrollIntoView({ block: want.block, behavior: 'smooth' })
  }, [scrollAsk])

  const act = useMemo<LinkActions>(() => {
    const go = (view: View) => {
      setScrollAsk({ want: 'top' })
      update((p) => enter(p, view))
    }
    return {
      toggleFact: (k) => update((p) => ({ ...p, editing: p.editing === k ? null : k })),
      cancelFact: () => update((p) => ({ ...p, editing: null })),
      withdrawFact: async (k) => {
        if (token && s) return write({ action: 'request', version: s.quote.version, field: k, a: null, b: '' }, () => ({ editing: null }))
        update((p) => {
          const requests = { ...p.requests }
          delete requests[k]
          return { ...p, requests, editing: null }
        })
        return null
      },
      submitFact: async (k, rawA, b) => {
        if (!s) return null
        const q = s.quote
        let a = rawA.trim()
        if (!a || (k === 'hours' && !hoursInOrder(a, b))) return null
        // the database decides on a real link, on what was typed (the same value takes the request back
        // there too); hours the version shows, in whatever form they were written, take it back here
        if (token) {
          const back = k === 'hours' && a === q.hoursFrom && b === q.hoursTo
          return write({ action: 'request', version: q.version, field: k, a: back ? null : a, b: k === 'hours' && !back ? b : '' }, () => ({ editing: null }))
        }
        if (k === 'guests') a = String(Math.max(1, Math.min(999, parseInt(a, 10) || parseInt(q.guests, 10) || 1)))
        const same = k === 'hours' ? a === q.hoursFrom && b === q.hoursTo : a === factRaw(q, k)
        update((p) => {
          const requests = { ...p.requests }
          if (same) delete requests[k]
          else requests[k] = { a, b }
          return { ...p, requests, editing: null }
        })
        return null
      },
      toggleThread: (id) => {
        setScrollAsk({ want: { ids: [`th-${id}`], block: 'nearest' } })
        update((p) => ({ ...p, open: p.open === id ? null : id, threads: clearNew(p, id) }))
      },
      gotoThread: (id) => {
        setScrollAsk({ want: { ids: [`ln-${id}`, `th-${id}`], block: 'center', within: `th-${id}` } })
        update((p) => {
          const clause = clauseOf(id)
          const sub = id !== 'general' && hasContract(p.view) ? (clause ? 'contract' : 'quote') : p.sub
          // a clause reached by a jump is unfolded like one the reader opened, so it stays open when its thread closes
          const shown = clause && !p.shown.includes(clause) ? [...p.shown, clause] : p.shown
          // a folded section holding the thread unfolds too, or the jump would land on a heading
          const sec: FoldKey | null = clause ? 'clauses' : id === 'general' ? 'talk' : null
          const unfolded = sec && !p.unfolded.includes(sec) ? [...p.unfolded, sec] : p.unfolded
          return { ...p, open: id, sub, shown, unfolded, threads: clearNew(p, id) }
        })
      },
      sendMessage: async (id, text, name) => {
        if (token && s) {
          // a reply that was new stays marked as read once the customer has written in its thread
          return write({ action: 'comment', version: s.quote.version, anchor: id, text, name }, (now) => ({
            custName: name,
            open: id,
            threads: clearNew(now, id),
          }))
        }
        update((p) => ({
          ...p,
          custName: name,
          open: id,
          threads: { ...p.threads, [id]: [...(p.threads[id] ?? []), { seq: nextSeq(p.threads), who: 'you', name, text }] },
        }))
        return null
      },
      openApprove: () => update((p) => ({ ...p, approving: true })),
      closeApprove: () => update((p) => ({ ...p, approving: false })),
      approve: async (name) => {
        if (token && s) {
          // the view follows the answer: the contract opens only once the function says both agreed
          const r = await write({ action: 'approve', version: s.quote.version, name }, (now) => ({
            custName: name,
            approving: false,
            sg: now.sg.name ? now.sg : { ...now.sg, name },
          }))
          if (r === null) setScrollAsk({ want: 'top' })
          return r
        }
        update((p) => ({ ...p, custName: name, sg: { ...p.sg, name }, agreement: { ...p.agreement, you: true, canApprove: false } }))
        go('contract')
        return null
      },
      toSign: () => {
        setScrollAsk({ want: { ids: ['signCard'], block: 'start' } })
        update((p) => ({ ...p, sub: 'contract' }))
      },
      // a clause with an open thread is showing too, so folding it also closes its thread
      toggleClause: (id) =>
        update((p) => {
          const a = clauseAnchor(id)
          return p.shown.includes(id) || p.open === a
            ? { ...p, shown: p.shown.filter((x) => x !== id), open: p.open === a ? null : p.open }
            : { ...p, shown: [...p.shown, id] }
        }),
      toggleSection: (k) =>
        update((p) => (p.unfolded.includes(k) ? { ...p, unfolded: p.unfolded.filter((x) => x !== k) } : { ...p, unfolded: [...p.unfolded, k] })),
      showClauses: (all) =>
        update((p) =>
          all
            ? { ...p, shown: p.quote.clauses.map((c) => c.id) }
            : { ...p, shown: [], open: p.open && clauseOf(p.open) ? null : p.open },
        ),
      setSub: (sub) => {
        setScrollAsk({ want: 'top' })
        update((p) => ({ ...p, sub, open: null }))
      },
      setSignDraft: (patch) => update((p) => ({ ...p, sg: { ...p.sg, ...patch } })),
      setSignature: (sigStrokes) => update((p) => ({ ...p, sigStrokes })),
      sign: async () => {
        if (!s) return null
        const name = s.sg.name.trim()
        // the ID number and the drawn signature are dropped the moment the function took them: the
        // signed view draws the signature the answer carries
        const done = { sg: { name: '', id: '', read: false }, sigStrokes: [] }
        if (token) {
          const r = await write(
            { action: 'sign', version: s.quote.version, hash: s.quote.contractHash, name, id: s.sg.id, strokes: packStrokes(s.sigStrokes) },
            () => done,
          )
          if (r === null) setScrollAsk({ want: 'top' })
          return r
        }
        const now = new Date()
        update((p) => ({
          ...p,
          signed: { name, d: now.toLocaleDateString('en-GB').replace(/\//g, '.'), t: now.toTimeString().slice(0, 5), method: 'link', strokes: p.sigStrokes, us: null },
          ...done,
        }))
        go('signed')
        return null
      },
    }
    // a write reads the state on screen when it starts (the version, its lines and clauses)
  }, [update, write, token, s])

  const demoAct = useMemo<DemoActions | null>(() => (DEMO && isDemo ? { acceptRequests: () => update(acceptRequests) } : null), [isDemo, update])
  const totals = loaded?.totals ?? null

  const ctx = useMemo<LinkContextValue | null>(() => {
    if (!s) return null
    const q = s.quote
    return {
      s,
      q,
      // a real link shows the totals the database computed for the version; only the demo computes its own
      tot: totals ?? computeTotals({ verticals: q.verticals, discountPct: q.discountPct, vatRate: q.vat, depositPct: q.depositPct }),
      isDemo,
      demoAct,
      // the customer writes on the open quote and on the contract waiting for a signature
      canWrite: s.view === 'quote' || s.view === 'contract',
      canEdit: s.view === 'quote' && (isDemo || s.canRequest),
      canApprove: s.view === 'quote' && s.agreement.canApprove,
      isSigned: isSignedView(s.view),
      updated: updated === 'shown',
      isContractDoc: hasContract(s.view) && s.sub === 'contract',
      label: (anchor) => {
        const clause = clauseOf(anchor)
        if (clause) return q.clauses.find((c) => c.id === clause)?.t ?? translate(lang, 'general')
        for (const v of q.verticals) for (const l of v.lines) if (lineAnchor(l.id) === anchor) return l.name
        return translate(lang, 'general')
      },
      act,
    }
  }, [s, isDemo, demoAct, act, lang, totals, updated])

  const t = (key: Parameters<typeof translate>[1]) => translate(lang, key)

  return (
    <LangContext.Provider value={lang}>
      <LinkContext.Provider value={ctx}>
        {/* the PDF's own layout: hidden on screen, and in print the only thing shown. First on purpose: link.css hides whatever follows it */}
        {ctx && <PrintDoc />}
        {/* one sticky block: on a demo page the strip stays in view with the header, so a screenshot of it is marked as a demo */}
        <div className="top-stick" ref={stick}>
          {DEMO && ctx?.isDemo && (
            <DemoStrip
              view={ctx.s.view}
              onGo={(view) => {
                setScrollAsk({ want: 'top' })
                showDemo(view)
              }}
            />
          )}

          <header className="top gutter">
            <div className="wrap">
              <img src={LOGO} alt="" />
              <div className="brand">
                <div className="brand-name">לב ים</div>
                {ctx && (
                  <div className="brand-doc">
                    {ctx.isContractDoc ? t('contract') : t('quote')} <Num>{(ctx.isContractDoc ? 'C-' : '') + ctx.q.number}</Num> · {ctx.q.customer}
                  </div>
                )}
              </div>
              <button className="lang" type="button" onClick={() => setLang(lang === 'he' ? 'ar' : 'he')}>
                {t('lang')}
              </button>
            </div>
          </header>
          {ctx && news && <UpdateBar news={news} onLoad={() => setAttempt((n) => n + 1)} onClose={() => setNews(null)} />}
        </div>

        {ctx ? (
          <>
            <nav className="progress gutter">
              <div className="wrap">
                <Steps />
              </div>
            </nav>
            <div className="gutter">
              <div className="wrap page">
                <main className="main" ref={body}>
                  <div id="hero">
                    <Hero />
                  </div>
                  <div id="doc">{ctx.isContractDoc ? <ContractDoc /> : <QuoteDoc />}</div>
                </main>
                <aside className="side" ref={aside}>
                  <div id="action">
                    <ActionCard />
                  </div>
                </aside>
              </div>
            </div>
          </>
        ) : (
          <main className="gutter">
            <div className="wrap">
              <ClosedCard
                kind={card}
                onRetry={() => {
                  setCard('loading')
                  setAttempt((n) => n + 1)
                }}
              />
            </div>
          </main>
        )}

        <footer className="foot gutter" ref={foot}>
          <div className="wrap">
            <span>
              <b>לב ים</b> · {t('tag')}
            </span>
            <span>
              WhatsApp <Num>{WA_DISPLAY}</Num> · info@levyam.com
            </span>
          </div>
        </footer>

        {/* last in the page on purpose: the phone dock sticks to the bottom edge and comes to rest under the footer */}
        {ctx && (
          <div className="dock gutter">
            <Dock />
          </div>
        )}
        {ctx?.s.approving && <ApproveModal />}
      </LinkContext.Provider>
    </LangContext.Provider>
  )
}
