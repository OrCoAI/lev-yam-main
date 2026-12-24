// Realistic in-memory data for the dev preview (`?preview`). Dates are
// generated relative to "today" so day-chips, the calendar and auto-expire
// visuals always look alive. Never imported by production code.
import type { AdminUser } from '../types'
import { VERTICALS } from '../modules/quotes/types'
import type { CatalogItem, ContractRow, LeadSource, QuoteRow } from '../modules/quotes/types'
import type { Template } from '../modules/quotes/contract'
import { formatDate } from '../modules/quotes/format'
import { showsVat } from '../modules/quotes/totals'

const iso = (daysFromToday: number): string => {
  const d = new Date()
  d.setDate(d.getDate() + daysFromToday)
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}
const ddmm = (daysFromToday: number): string => iso(daysFromToday).split('-').reverse().join('/')

let n = 0
const uid = () => `00000000-0000-4000-8000-${String(++n).padStart(12, '0')}`

const q = (over: Partial<QuoteRow>): QuoteRow => ({
  id: uid(),
  quote_number: 'LY-260601-001',
  customer_name: '',
  contact_person: '',
  phone: '050-1234567',
  email: '',
  event_type: '',
  event_date: null,
  guests: '',
  hours: '10:00–16:00',
  issue_date: iso(-3),
  status: 'draft',
  sent_date: null,
  paid_date: null,
  archived: false,
  event_confirmed: false,
  notes: '',
  subtotal: null,
  discount_pct: null,
  final_price: null,
  vat_rate: 0.18,
  deposit_pct: 30,
  content: {},
  prep_checklist: [],
  lead_source_id: null,
  valid_until: null,
  ...over,
})

// The lead sources 62_quotes_catalog.sql seeds, and a saved list per vertical. The saved prices
// are plainly made up — 100, 200, 300 … in list order, one left without a price — so none reads
// as a price list (this repo is public).
export const leadSourcesFixture: LeadSource[] = ['אתר', 'אינסטגרם', 'פייסבוק', 'גוגל', 'המלצה', 'לקוח חוזר', 'אחר'].map(
  (label, i) => ({ id: `00000000-0000-4000-8000-0000000a${String(i + 1).padStart(4, '0')}`, label, sort: (i + 1) * 10, active: true }),
)

const cat = (vertical: CatalogItem['vertical'], i: number, name: string, description: string, price: number | null): CatalogItem => ({
  id: `00000000-0000-4000-8000-0000000b${VERTICALS.indexOf(vertical)}${String(i).padStart(3, '0')}`,
  vertical,
  name,
  description,
  price,
  sort: i * 10,
  active: true,
})
export const catalogFixture: CatalogItem[] = [
  cat('venue', 1, 'המתחם ליום מלא', 'שימוש במתחם כולו, כולל פינות הישיבה והגישה לחוף', 100),
  cat('venue', 2, 'המתחם לחצי יום', 'עד חמש שעות', 200),
  cat('venue', 3, 'ציוד הגברה, מקרן ומסך', '', 300),
  cat('food', 1, 'קפה ומאפה של בוקר', 'לאדם', 400),
  cat('food', 2, 'ארוחת צהריים', 'לאדם, כולל מנה צמחונית למי שיבקש', 500),
  cat('content', 1, 'הנחיית יום גיבוש ופעילות', 'שעתיים וחצי, בשתי קבוצות', 600),
  cat('content', 2, 'סיור מודרך בכפר', 'כשעה', null),
]

// Quote money here is plainly made up — subtotals 1000, 2000, … 10000 in list order (drafts
// carry none), VAT on top, deposits 30% of the total, and the finance rows tied to them — so
// no quote figure mirrors a real price (this repo is public). The POS menu lines further down
// mirror the menu seed in supabase/schema/51_pos_menu.sql, which the POS needs.
export const quotesFixture: QuoteRow[] = [
  q({
    // a quote built in the vertical editor: its lines come from the saved lists above, and the
    // mock network computes its totals as the database would (mock-net.ts applyTotals)
    quote_number: 'LY-260706-019',
    customer_name: 'משפחת אבו חמיד',
    contact_person: 'מוחמד',
    event_type: 'יום הולדת',
    event_date: iso(15),
    guests: '25',
    issue_date: iso(-3),
    status: 'draft',
    lead_source_id: leadSourcesFixture[4].id,
    content: {
      layout: 'verticals',
      items: [
        { id: 'v1', vertical: 'venue', name: 'המתחם ליום מלא', desc: 'שימוש במתחם כולו, כולל פינות הישיבה והגישה לחוף', qty: 1, price: 100 },
        { id: 'v2', vertical: 'food', name: 'קפה ומאפה של בוקר', desc: 'לאדם', qty: 25, price: 4 },
        { id: 'v3', vertical: 'food', name: 'ארוחת צהריים', desc: 'לאדם, כולל מנה צמחונית למי שיבקש', qty: 25, price: 5 },
        { id: 'v4', vertical: 'content', name: 'הנחיית יום גיבוש ופעילות', desc: 'שעתיים וחצי, בשתי קבוצות', qty: 1, price: 600 },
      ],
      vatRate: 0.18,
      discountPct: 10,
      depositPct: 30,
      tweaks: { showVat: true },
      terms: 'תנאים לדוגמה: ההצעה תקפה עד תאריך התוקף שלה וכפופה לזמינות.',
      cancellation: 'מדיניות ביטול לדוגמה: עד שבועיים לפני האירוע, ללא עלות.',
    },
  }),
  q({
    quote_number: 'LY-260708-020',
    customer_name: 'אלביט מערכות',
    contact_person: 'נועה ברק',
    email: 'noa@elbit.example',
    event_type: 'גיבוש צוות',
    guests: '18',
    issue_date: iso(-1),
    status: 'draft',
    notes: 'מחכים לתאריך סופי מהם',
  }),
  q({
    // fixed id: finance fixtures point their provenance refs here (quote links)
    id: '00000000-0000-4000-8000-00000000c002',
    quote_number: 'LY-260705-018',
    customer_name: 'קרן רש"י',
    contact_person: 'יעל',
    event_type: 'סדנת דיג וקהילה',
    event_date: iso(9),
    guests: '15',
    issue_date: iso(-4),
    status: 'sent',
    sent_date: iso(-4),
    subtotal: 1000,
    final_price: 1180,
  }),
  q({
    quote_number: 'LY-260701-017',
    customer_name: 'בית ספר אורט חדרה',
    contact_person: 'רונית לוי',
    phone: '052-9876543',
    event_type: 'סיור חינוכי',
    event_date: iso(55),
    guests: '30',
    hours: '09:00–13:00',
    issue_date: iso(-8),
    status: 'sent',
    sent_date: iso(-7),
    subtotal: 2000,
    final_price: 2360,
  }),
  q({
    // fixed id: finance fixtures point their provenance refs here (quote links)
    id: '00000000-0000-4000-8000-00000000c001',
    quote_number: 'LY-260628-016',
    customer_name: 'אינטל ישראל',
    contact_person: 'דנה פרידמן',
    email: 'dana@intel.example',
    event_type: 'יום כיף צוות',
    event_date: iso(6),
    guests: '28',
    issue_date: iso(-11),
    status: 'approved',
    subtotal: 3000,
    final_price: 3540,
    notes: 'סגרו תפריט דגים — לוודא ספק',
    content: {
      items: [
        { id: 'a1', desc: 'אירוח במתחם לב ים — יום שלם', qty: '1', price: '2000' },
        { id: 'a2', desc: 'ארוחת דגים מלאה', qty: '28', price: '25' },
        { id: 'a3', desc: 'סדנת רשתות עם דייג מקומי', qty: '1', price: '300' },
      ],
    },
  }),
  q({
    quote_number: 'LY-260622-015',
    customer_name: 'משפחת כהן',
    contact_person: 'אבי כהן',
    event_type: 'בר מצווה',
    event_date: iso(2),
    guests: '30',
    hours: '16:00–22:00',
    issue_date: iso(-17),
    status: 'approved',
    event_confirmed: true,
    subtotal: 4000,
    final_price: 4720,
    prep_checklist: [
      { text: 'אישור סופי של מספר אורחים', done: true },
      { text: 'הזמנת דגים מהמזח', done: true },
      { text: 'סידור שולחנות ותאורה', done: true },
      { text: 'תיאום חניה עם הכפר', done: true },
      { text: 'הכנת פינת קפה', done: false },
      { text: 'בדיקת מערכת הגברה', done: false },
    ],
  }),
  q({
    quote_number: 'LY-260615-014',
    customer_name: 'עיריית חדרה',
    contact_person: 'משה אדרי',
    event_type: 'כנס קיץ',
    event_date: iso(20),
    guests: '60',
    issue_date: iso(-24),
    status: 'declined',
    subtotal: 5000,
    final_price: 5900,
    notes: 'גדול מדי למתחם — הפניתי לחוף הצפוני',
  }),
  q({
    quote_number: 'LY-260610-013',
    customer_name: 'גלית אזולאי',
    event_type: 'מסיבת רווקות',
    event_date: iso(-2),
    guests: '12',
    issue_date: iso(-29),
    status: 'expired',
    sent_date: iso(-29),
    subtotal: 6000,
    final_price: 7080,
  }),
  q({
    quote_number: 'LY-260601-012',
    customer_name: 'וויקס בע"מ',
    contact_person: 'תום',
    event_type: 'סדנת גיבוש',
    event_date: iso(-19),
    guests: '22',
    issue_date: iso(-38),
    status: 'paid',
    paid_date: iso(-17),
    subtotal: 7000,
    final_price: 8260,
  }),
  q({
    quote_number: 'LY-260520-011',
    customer_name: 'משפחת מרציאנו',
    contact_person: 'שירה',
    event_type: 'אירוסין',
    event_date: iso(-40),
    guests: '30',
    issue_date: iso(-50),
    status: 'paid',
    paid_date: iso(-38),
    archived: true,
    subtotal: 8000,
    final_price: 9440,
  }),
  // Confirmed + event date passed + not yet paid — exercises the
  // "waiting for payment" tint/badge/filter (2026-07-13 batch).
  q({
    quote_number: 'LY-260618-014b',
    customer_name: 'מכינת הים',
    contact_person: 'עומר',
    event_type: 'סמינר',
    event_date: iso(-6),
    guests: '20',
    issue_date: iso(-25),
    status: 'approved',
    event_confirmed: true,
    subtotal: 9000,
    final_price: 10620,
  }),
  // Confirmed + already paid — exercises the calendar "confirmed only" fix:
  // must still show up on the calendar even though it's out of the live view.
  q({
    quote_number: 'LY-260530-011b',
    customer_name: 'צוות נטפים',
    contact_person: 'רותם',
    event_type: 'יום גיבוש',
    event_date: iso(-30),
    guests: '16',
    issue_date: iso(-45),
    status: 'paid',
    event_confirmed: true,
    paid_date: iso(-28),
    subtotal: 10000,
    final_price: 11800,
  }),
]

// A made-up template for the preview: three short clauses and three lines, not the venue's terms.
const templateFixture: Template = {
  company: 'חברה לדוגמה בע״מ',
  signer: 'שם לדוגמה',
  declaration: 'קראתי את ההסכם, הבנתי אותו ואני מסכים/ה לתנאיו (נוסח לדוגמה).',
  clauses: [
    { id: 'k1', title: 'מטרת ההסכם', text: 'סעיף לדוגמה: ההסכם מסדיר את השימוש במתחם לאירוע אחד, כמפורט בעיקרי ההסכם.' },
    { id: 'k2', title: 'מספר משתתפים', text: 'סעיף לדוגמה: מספר המשתתפים לא יעלה על התקרה שבעיקרי ההסכם, אלא באישור מראש ובכתב.' },
    { id: 'k3', title: 'ניקיון ופינוי', text: 'סעיף לדוגמה: בסיום האירוע הלקוח משאיר את המתחם נקי ומסודר.' },
  ],
  facts: [
    { key: 'guestsCap', label: 'תקרת משתתפים', value: '30', note: 'אלא אם אושר אחרת' },
    { key: 'cleaningFee', label: 'דמי ניקיון חריג', value: '', note: '' },
    { key: 'gracePeriod', label: 'זמן חסד לפינוי', value: '30 דקות', note: '' },
  ],
}

/** what generate_contract writes (64_quotes_contract_template.sql), in the preview's words; the mock builds the same */
export function contractContent(quote: QuoteRow, template: Template): Record<string, unknown> {
  const amount = quote.final_price ?? quote.subtotal
  const quoteFacts: [string, string, string][] = [
    ['customer', 'שם הלקוח', quote.customer_name],
    ['phone', 'טלפון', quote.phone],
    ['email', 'דוא״ל', quote.email],
    ['eventDate', 'תאריך האירוע', quote.event_date ? formatDate(quote.event_date) : ''],
    ['hours', 'שעות האירוע', quote.hours],
    ['eventType', 'סוג האירוע', quote.event_type],
    ['guests', 'מספר משתתפים', quote.guests],
    ['price', 'התמורה', amount ? `${amount.toLocaleString('en-US')} ₪ ${showsVat(quote.content) ? '(כולל מע״מ)' : '(לא כולל מע״מ)'}` : ''],
    ['paymentTerms', 'תנאי תשלום', amount ? `מקדמה ${quote.deposit_pct ?? 30}% בהזמנה, היתרה ביום האירוע` : ''],
  ]
  return {
    v: 2,
    company: template.company,
    customer: quote.customer_name,
    signer: template.signer,
    declaration: template.declaration,
    clauses: template.clauses,
    facts: [
      ...quoteFacts.filter(([, , value]) => value).map(([key, label, value]) => ({ key, label, value, note: '', src: 'quote' })),
      ...template.facts.map((f) => ({ ...f, src: 'template' })),
    ],
    appendix: {
      quote_number: quote.quote_number, issue_date: quote.issue_date, customer_name: quote.customer_name,
      contact_person: quote.contact_person, phone: quote.phone, email: quote.email, event_type: quote.event_type,
      event_date: quote.event_date, hours: quote.hours, guests: quote.guests, content: quote.content,
      subtotal: quote.subtotal, discount_pct: quote.discount_pct, final_price: quote.final_price,
      vat_rate: quote.vat_rate, deposit_pct: quote.deposit_pct,
    },
  }
}

const contract = (quote: QuoteRow, over: Partial<ContractRow>): ContractRow => ({
  id: uid(),
  quote_id: quote.id,
  contract_number: 'C-' + quote.quote_number,
  status: 'draft',
  generated_date: quote.issue_date,
  sent_date: null,
  signed_date: null,
  signed_name: null,
  signed_method: null,
  document_path: null,
  content: contractContent(quote, templateFixture),
  updated_at: quote.issue_date + 'T09:00:00+00:00',
  ...over,
})

const intel = quotesFixture[4]
const cohen = quotesFixture[5]
const wix = quotesFixture[8]

export const contractsFixture: ContractRow[] = [
  contract(intel, {}),
  contract(cohen, { status: 'signed', signed_date: iso(-10), signed_name: 'אבי כהן' }),
  // a contract the old page wrote: its own shape and words, shown read-only
  contract(wix, {
    status: 'signed',
    signed_date: iso(-30),
    signed_name: 'תום שגב',
    content: {
      data: { signDate: ddmm(-32), customerName: wix.customer_name, guests: wix.guests, signerName: 'שם לדוגמה' },
      clauses: [
        { title: 'מטרת ההסכם', text: 'סעיף לדוגמה בנוסח הישן: השוכר משתמש במתחם לאירוע אחד.' },
        { title: 'ניקיון', text: 'סעיף לדוגמה בנוסח הישן: השוכר משאיר את המתחם נקי.' },
      ],
      fields: [
        { key: 'customerName', label: 'שם השוכר', notes: '' },
        { key: 'guests', label: 'מספר משתתפים', notes: 'עד 30' },
      ],
      ownerSignature: '',
    },
  }),
]

export const settingsFixture = {
  id: true,
  default_prep_checklist: [
    'אישור סופי של מספר אורחים',
    'הזמנת דגים מהמזח',
    'סידור שולחנות ותאורה',
    'תיאום חניה עם הכפר',
  ],
  quote_defaults: {
    depositPct: 30,
    vatRate: 0.18,
    terms: 'תנאים לדוגמה: ההצעה תקפה עד תאריך התוקף שלה וכפופה לזמינות.',
    cancellation: 'מדיניות ביטול לדוגמה: עד שבועיים לפני האירוע, ללא עלות.',
  },
  contract_template: templateFixture,
  sharing_enabled: true,
  validity_days: 14,
}

export const ownerSecretsFixture = {
  id: true,
  owner_signature: '',
}

export const permissionsFixture = [
  'quotes.view',
  'quotes.manage',
  'quotes.contracts',
  'quotes.settings',
  'quotes.sign_alone',
  'users.view',
  'users.manage',
  'users.delete',
  'finance.view',
  'finance.manage',
  // owner-only in the DB; the preview session is the owner, and without these
  // the correction (±) button and the Categories tab never render in ?preview —
  // which is exactly the surface that most needs eyes on it
  'finance.categories',
  'finance.override',
  'pos.view',
  'pos.order',
  'pos.kitchen',
  'pos.analytics',
  'pos.costs_food',
  'pos.costs_labor',
  'pos.reports',
  'pos.manage',
]

// ── POS fixtures: two open tables (kitchen states) + today's paid bills + costs ──
const nowIso = new Date().toISOString()
const hourAgo = new Date(Date.now() - 3600_000).toISOString()

export const posTablesFixture = [
  {
    id: 't-preview-1', num: 1, name: 'משפחת מרינה', guests_adults: 2, guests_children: 3,
    pricing_mode: 'open_house', opened_at: hourAgo, updated_at: nowIso,
    items: [
      { id: '0-1', name: 'לבנה', nameAr: 'لبنة', price: 20, oh: true, cat: 'פתיחים וסלטים', qty: 2, sent: 2, done: 1, served: 0, firedAt: hourAgo },
      { id: '4-0', name: 'מנת דג', nameAr: 'صحن سمك', price: 80, oh: false, cat: 'תוספות', qty: 1, sent: 1, done: 0, served: 0, firedAt: hourAgo },
    ],
  },
  {
    id: 't-preview-2', num: 2, name: '', guests_adults: 2, guests_children: 0,
    pricing_mode: 'a_la_carte', opened_at: nowIso, updated_at: nowIso,
    items: [
      { id: '2-1', name: 'קפה עם חלב', nameAr: 'قهوة بحليب', price: 8, oh: true, cat: 'שתייה חמה', qty: 2, sent: 0, done: 0, served: 0 },
    ],
  },
]

export const posBillsFixture = [
  {
    id: 'b-preview-1', table_num: 3, name: '', status: 'paid', closed_by: null,
    guests_adults: 4, guests_children: 0, pricing_mode: 'open_house',
    opened_at: hourAgo, paid_at: nowIso, items_count: 3,
    oh_charge: 300, extras_total: 80, menu_value: 140, discount: 0, tip: 20,
    grand_total: 380, cash_paid: 400, card_paid: 0, items: [], archived_at: null,
  },
  {
    id: 'b-preview-2', table_num: 4, name: 'זוג ליד הים', status: 'paid', closed_by: null,
    guests_adults: 2, guests_children: 0, pricing_mode: 'a_la_carte',
    opened_at: hourAgo, paid_at: nowIso, items_count: 2,
    oh_charge: 0, extras_total: 130, menu_value: 130, discount: 10, tip: 0,
    grand_total: 120, cash_paid: 0, card_paid: 120, items: [], archived_at: null,
  },
]

export const posExpensesFixture = [
  { id: 9001, business_date: nowIso.slice(0, 10), kind: 'food', amount: 250, note: 'דגים — שוק', created_by: 'preview@levyam.com', created_at: nowIso },
  { id: 9002, business_date: nowIso.slice(0, 10), kind: 'labor', amount: 400, note: 'משמרת בוקר', created_by: 'preview@levyam.com', created_at: nowIso },
]

// finance.entries — a manual row, a quote-posted row, and a POS reversal pair.
// Relative dates keep the report's "this month / 7 days" presets alive;
// provenance refs use the REAL schema formats ('expected:<uuid>' from
// finance.record_payment, 'pos:<date>:<leg>[:rN]' from pos.close_day) so the
// source links resolve in the preview.
// -3 days: always inside the report's default '7 days' preset (and 'this
// month' except the first days of a month) so the POS legs + reversal demo show
const posDay = iso(-3)
// Mirrors the 54_finance_categories.sql seed — the preview harness needs the
// taxonomy as data now that the entries form reads its options from the DB.
// finance.transfers (57) — money changing pocket. Kept OUT of the entries
// fixture on purpose: nothing that sums income or expense may see a transfer.
export const financeTransfersFixture = [
  {
    id: '00000000-0000-4000-8000-0000000f0001',
    amount: 2000,
    from_method: 'cash',
    to_method: 'bank',
    transfer_date: iso(-9),
    note: 'הפקדה שבועית',
    created_by: '00000000-0000-4000-8000-00000000dead',
    created_at: new Date().toISOString(),
    updated_at: new Date().toISOString(),
  },
]

export const financeCategoriesFixture = [
  ...([
    ['expense', 'equipment', 'ציוד', 'معدات', null, 10],
    ['expense', 'inventory', 'מלאי', 'مخزون', null, 20],
    ['expense', 'maintenance', 'תחזוקה', 'صيانة', null, 30],
    ['expense', 'suppliers', 'ספקים', 'موردون', null, 40],
    ['expense', 'marketing', 'שיווק', 'تسويق', null, 50],
    ['expense', 'rent', 'שכירות', 'إيجار', null, 60],
    ['expense', 'utilities', 'חשמל ומים', 'كهرباء ومياه', null, 70],
    ['expense', 'insurance', 'ביטוח', 'تأمين', null, 80],
    ['expense', 'taxes', 'מסים ומע״מ', 'ضرائب وقيمة مضافة', null, 90],
    ['expense', 'payment_fees', 'עמלות סליקה ובנק', 'عمولات الدفع والبنك', null, 100],
    ['expense', 'salaries', 'משכורות', 'رواتب', null, 110],
    ['expense', 'or_prati', 'אור פרטי', 'أور خاص', null, 120],
    ['expense', 'nimer', 'נימר', 'نمر', null, 130],
    ['expense', 'event_costs', 'עלויות אירועים', 'تكاليف المناسبات', null, 140],
    ['expense', 'pos_food', 'POS — מזון', 'POS — طعام', 'pos', 200],
    ['expense', 'pos_labor', 'POS — שכר יומי', 'POS — أجر يومي', 'pos', 210],
    ['income', 'bookings', 'הזמנות', 'حجوزات', null, 10],
    ['income', 'donations', 'תרומות ומענקים', 'تبرعات ومنح', null, 20],
    ['income', 'other', 'אחר', 'أخرى', null, 30],
    ['income', 'makrer', 'מקרר ושתייה', 'برّاد ومشروبات', null, 40],
    ['income', 'events', 'אירועים', 'مناسبات', 'quotes', 200],
    ['income', 'pos', 'POS — יום מכירות', 'POS — يوم مبيعات', 'pos', 210],
  ] as const),
].map(([kind, key, label_he, label_ar, owned_by_module, sort], i) => ({
  id: `00000000-0000-4000-8000-0000000c${String(i).padStart(4, '0')}`,
  kind, key, label_he, label_ar, owned_by_module, active: true, sort,
  updated_at: `${iso(-30)}T09:00:00Z`, updated_by: null,
}))

export const financeEntriesFixture = [
  {
    id: '00000000-0000-4000-8000-00000000f001',
    kind: 'expense', category: 'suppliers', amount: 1250, payment_method: 'bank',
    entry_date: iso(-6), note: 'דגים — שוק הדייגים', source_module: null, source_ref: null,
    event_id: null, created_by: '00000000-0000-4000-8000-00000000dead',
    created_at: `${iso(-6)}T09:00:00Z`, updated_at: `${iso(-6)}T09:00:00Z`,
  },
  {
    id: '00000000-0000-4000-8000-00000000f002',
    kind: 'income', category: 'events', amount: 1062, payment_method: 'bank',
    entry_date: iso(-7), note: 'מקדמה', source_module: 'quotes',
    source_ref: 'expected:00000000-0000-4000-8000-00000000e001', event_id: null,
    created_by: '00000000-0000-4000-8000-00000000dead',
    created_at: `${iso(-7)}T12:00:00Z`, updated_at: `${iso(-7)}T12:00:00Z`,
  },
  {
    id: '00000000-0000-4000-8000-00000000f003',
    kind: 'income', category: 'pos', amount: 3480, payment_method: 'cash',
    entry_date: posDay, note: 'סגירת יום', source_module: 'pos',
    source_ref: `pos:${posDay}:cash`, event_id: null,
    created_by: '00000000-0000-4000-8000-00000000dead',
    created_at: `${posDay}T22:00:00Z`, updated_at: `${posDay}T22:00:00Z`,
  },
  {
    id: '00000000-0000-4000-8000-00000000f004',
    kind: 'income', category: 'pos', amount: -180, payment_method: 'cash',
    entry_date: posDay, note: 'היפוך — חשבון בוטל', source_module: 'pos',
    source_ref: `pos:${posDay}:cash:r2`, event_id: null,
    created_by: '00000000-0000-4000-8000-00000000dead',
    created_at: `${posDay}T23:00:00Z`, updated_at: `${posDay}T23:00:00Z`,
  },
]

// finance.expected — open balance, overdue deposit, fulfilled deposit.
// Quote-planned rows carry '<quote_uuid>:deposit|:balance' (quotes.plan_money),
// pointing at the fixed-id quote fixtures above.
export const financeExpectedFixture = [
  {
    id: '00000000-0000-4000-8000-00000000e002',
    direction: 'in', category: 'events', amount: 2478, paid_amount: 0, due_date: iso(33),
    reason: 'balance', event_id: null, source_module: 'quotes',
    source_ref: '00000000-0000-4000-8000-00000000c001:balance',
    status: 'open', fulfilled_by: null, note: 'יתרה — אירוע', created_by: null,
    created_at: `${iso(-7)}T12:00:00Z`, updated_at: `${iso(-7)}T12:00:00Z`,
  },
  {
    id: '00000000-0000-4000-8000-00000000e003',
    direction: 'in', category: 'events', amount: 354, paid_amount: 100, due_date: iso(-10),
    reason: 'deposit', event_id: null, source_module: 'quotes',
    source_ref: '00000000-0000-4000-8000-00000000c002:deposit',
    status: 'open', fulfilled_by: null, note: '', created_by: null,
    created_at: `${iso(-17)}T10:00:00Z`, updated_at: `${iso(-17)}T10:00:00Z`,
  },
  {
    id: '00000000-0000-4000-8000-00000000e001',
    direction: 'in', category: 'events', amount: 1062, paid_amount: 1062, due_date: iso(-7),
    reason: 'deposit', event_id: null, source_module: 'quotes',
    source_ref: '00000000-0000-4000-8000-00000000c001:deposit',
    status: 'fulfilled', fulfilled_by: '00000000-0000-4000-8000-00000000f002', note: '',
    created_by: null, created_at: `${iso(-11)}T09:00:00Z`, updated_at: `${iso(-7)}T12:00:00Z`,
  },
]

// ── users module: role catalog, user↔role links, and the permission matrix ──
export const rolesFixture = [
  { id: 'role-owner', key: 'owner', label: 'בעלים', sort: 10 },
  { id: 'role-manager', key: 'manager', label: 'מנהל', sort: 20 },
  { id: 'role-staff', key: 'staff', label: 'צוות', sort: 30 },
  { id: 'role-viewer', key: 'viewer', label: 'צפייה', sort: 40 },
]

// typed: a new required AdminUser field must be filled in here too, or the build
// fails — an untyped literal silently shipped a wrong preview when
// email_confirmed_at was added (2026-07-30). `roles` is the one exception: the
// mock derives it from db.user_roles, so it's omitted per row.
export const adminUsersFixture: Omit<AdminUser, 'roles'>[] = [
  // the signed-in preview user (…dead) is listed first, exactly as the real
  // admin_list_users() includes the caller — so preview shows the "own card
  // has no delete/deactivate buttons" behavior instead of looking deletable
  { user_id: '00000000-0000-4000-8000-00000000dead', email: 'preview@levyam.com', created_at: '2026-01-01T00:00:00Z', last_sign_in_at: `${iso(0)}T09:00:00Z`, banned_until: null, email_confirmed_at: '2026-01-01T00:05:00Z' },
  // staff's null last_sign_in_at deliberately exercises the "never logged in"
  // state; viewer's banned_until exercises the "deactivated" badge; pending's
  // null email_confirmed_at exercises the "invited, never accepted" state that
  // blocks sign-in (orange marker + confirm-email action)
  { user_id: '00000000-0000-4000-8000-00000000aa01', email: 'or@levyam.com', created_at: '2026-01-01T08:00:00Z', last_sign_in_at: `${iso(0)}T07:45:00Z`, banned_until: null, email_confirmed_at: '2026-01-01T08:05:00Z' },
  { user_id: '00000000-0000-4000-8000-00000000aa02', email: 'manager@levyam.com', created_at: '2026-02-10T08:00:00Z', last_sign_in_at: `${iso(-3)}T18:20:00Z`, banned_until: null, email_confirmed_at: '2026-02-10T08:05:00Z' },
  { user_id: '00000000-0000-4000-8000-00000000aa03', email: 'staff@levyam.com', created_at: '2026-03-15T08:00:00Z', last_sign_in_at: null, banned_until: null, email_confirmed_at: '2026-03-15T08:05:00Z' },
  { user_id: '00000000-0000-4000-8000-00000000aa04', email: 'former@levyam.com', created_at: '2026-04-01T08:00:00Z', last_sign_in_at: `${iso(-30)}T12:00:00Z`, banned_until: '2126-01-01T00:00:00Z', email_confirmed_at: '2026-04-01T08:05:00Z' },
  { user_id: '00000000-0000-4000-8000-00000000aa05', email: 'pending@levyam.com', created_at: `${iso(-6)}T10:00:00Z`, last_sign_in_at: null, banned_until: null, email_confirmed_at: null },
]

// mutable copy lives in mock-net's `db` (admin-invite pushes onto it, same
// pattern as db.user_roles) — this export is only the seed shape.

export const userRolesFixture = [
  // the mock session user (…dead) needs a row too — the shell RoleBadge reads
  // own roles via the auth context's roles!inner embed
  { user_id: '00000000-0000-4000-8000-00000000dead', role_id: 'role-owner' },
  { user_id: '00000000-0000-4000-8000-00000000aa01', role_id: 'role-owner' },
  { user_id: '00000000-0000-4000-8000-00000000aa02', role_id: 'role-manager' },
  { user_id: '00000000-0000-4000-8000-00000000aa03', role_id: 'role-staff' },
  { user_id: '00000000-0000-4000-8000-00000000aa04', role_id: 'role-viewer' },
  { user_id: '00000000-0000-4000-8000-00000000aa05', role_id: 'role-staff' },
]

// A representative subset of the real catalog, in the '<module>.<action>'
// format of lib/permissions.ts (PERM itself is not imported: fixtures must stay
// free of app-runtime imports — PERM pulls in auth → supabase, which would
// evaluate before mock-net seeds the fake session).
const permRow = (key: string, label: string) => {
  const [module, action] = key.split('.')
  return { id: `perm-${key}`, key, module, action, label }
}
const grant = (role: string, permKey: string) => ({ role_id: `role-${role}`, permission_id: `perm-${permKey}` })

// ordered by module then action — the UI groups on module transitions
export const permissionRowsFixture = [
  permRow('finance.categories', 'עריכת קטגוריות'),
  permRow('finance.manage', 'ניהול כספים'),
  permRow('finance.override', 'תיקון בעלים ונעילת ימים'),
  permRow('finance.view', 'צפייה בכספים'),
  permRow('pos.order', 'הזמנות'),
  permRow('pos.view', 'צפייה בקופה'),
  permRow('quotes.manage', 'ניהול הצעות'),
  permRow('quotes.view', 'צפייה בהצעות'),
  permRow('users.manage', 'ניהול משתמשים'),
  permRow('users.view', 'צפייה במשתמשים'),
  permRow('users.delete', 'מחיקת משתמשים'),
]

export const rolePermissionsFixture = [
  ...permissionRowsFixture.map((p) => ({ role_id: 'role-owner', permission_id: p.id })),
  grant('manager', 'finance.manage'),
  grant('manager', 'finance.view'),
  grant('manager', 'pos.view'),
  grant('manager', 'quotes.manage'),
  grant('manager', 'quotes.view'),
  grant('staff', 'pos.order'),
  grant('staff', 'pos.view'),
  grant('viewer', 'finance.view'),
]
