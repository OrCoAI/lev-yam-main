// The made-up quote behind `/quote/#demo*`. NOTHING here is a real customer or price:
// the names are invented, the money is plainly made up (unit prices 1000 / 10 / 40, a subtotal
// of exactly 5000 — this repo is public and carries no real price), the clauses and key facts are a copy of
// what the database writes into a contract from its template (64_quotes_contract_template.sql),
// and there is no ID number and no signature image. The page saves and sends nothing.
// Production builds leave this file out (DEMO in load.ts); scripts/check-quote-build.mjs proves it
// by refusing three of its strings — 'LY-DEMO', 'demo-contract', 'חברת הדגמה' — so keep them here.
import { blankState, enter } from './store'
import { computeTotals, VAT_RATE } from './totals'
import { VERTICAL_NAMES, type ChangeRequest, type FactKey, type LinkState, type Payment, type Quote, type SignedInfo, type View } from './types'
import { isSignedView } from './view'

export const DEMO_QUOTE: Quote = {
  number: 'LY-DEMO-001',
  version: 3,
  issued: '01.02.2027',
  updated: '08.02.2027',
  validUntil: '26.02.2027',
  customer: 'חברת הדגמה בע״מ',
  contact: 'דנה',
  type: 'יום צוות',
  date: '2027-03-12',
  hoursFrom: '09:00',
  hoursTo: '16:00',
  guests: '40',
  changeNote: 'מספר המשתתפים עלה ל־40 והתווספה מנה צמחונית.',
  vat: VAT_RATE,
  discountPct: 10,
  depositPct: 30,
  verticals: [
    {
      key: 'venue', ...VERTICAL_NAMES.venue, lines: [
        { id: 'v1', name: 'המתחם ליום מלא', desc: 'שימוש במתחם כולו, כולל פינות הישיבה והגישה לחוף', qty: 1, price: 1000 },
        { id: 'v2', name: 'ציוד הגברה, מקרן ומסך', desc: '', qty: 1, price: 1000 },
      ],
    },
    {
      key: 'food', ...VERTICAL_NAMES.food, lines: [
        { id: 'f1', name: 'קפה ומאפה של בוקר', desc: 'מחיר לאדם', qty: 40, price: 10 },
        { id: 'f2', name: 'ארוחת צהריים', desc: 'מחיר לאדם, כולל מנה צמחונית למי שיבקש', qty: 40, price: 40 },
      ],
    },
    {
      key: 'content', ...VERTICAL_NAMES.content, lines: [
        { id: 'c1', name: 'הנחיית יום גיבוש ופעילות', desc: 'שעתיים וחצי, בשתי קבוצות', qty: 1, price: 1000 },
      ],
    },
  ],
  terms: 'המחירים בשקלים. ההצעה בתוקף עד {validUntil}.',
  cancel: 'טקסט לדוגמה בלבד: תנאי הביטול האמיתיים יופיעו כאן כפי שנכתבו בהצעה.',
  // the demo company is not a real one; Lev Yam's own name is the template's (64)
  parties: { company: 'לב ים', customer: 'חברת הדגמה בע״מ', signer: '' },
  clauses: [
    { id: 'k1', t: "מטרת ההסכם והגדרות", p: "הסכם זה מסדיר את תנאי שכירות המתחם ושימוש בו לצורך אירוע חד-פעמי של הלקוח, כמפורט בעיקרי ההסכם. הלקוח מתחייב להשתמש במתחם באופן סביר, אחראי, ובכפוף להוראות הסכם זה והדין, ולוודא התנהלות מכבדת, שקטה ובטוחה של האירוע לכל אורכו." },
    { id: 'k2', t: "תקופת השכירות ומהות השימוש", p: "השכרת המתחם הינה לתקופה המפורטת בעיקרי ההסכם, ולמטרת האירוע כפי שמופיעה בעיקרי ההסכם. הלקוח מתחייב להימנע מכל שימוש החורג ממטרת האירוע או שאינו תואם את אופיו של המתחם." },
    { id: 'k3', t: "תמורה, תשלום ואיחור בפינוי", p: "תמורת השכירות עבור האירוע ותנאי התשלום מפורטים בעיקרי ההסכם. לא ייחשב המתחם כמוזמן/מאושר סופית אלא לאחר קבלת אישור מלב ים על ביצוע התשלום. איחור בפינוי המתחם מעבר לזמן החסד הקבוע בעיקרי ההסכם יחייב את הלקוח בתוספת תשלום בהתאם לעיקרי ההסכם, וזאת בנוסף לכל סעד אחר העומד ללב ים." },
    { id: 'k4', t: "מספר משתתפים", p: "השכירות הינה עבור מספר המשתתפים כפי שמופיע בעיקרי ההסכם, ועד לתקרה הקבועה בהסכם זה. הלקוח מתחייב שלא לחרוג ממספר המשתתפים המאושר. כל חריגה ממספר המשתתפים המאושר מחייבת אישור מראש ובכתב של לב ים, ולב ים רשאית להתנות זאת בתשלום נוסף ו/או בהוספת אבטחה/פיקוח/סידורי תפעול." },
    { id: 'k5', t: "כיבוד קהילת הדייגים והסביבה", p: "הלקוח מצהיר כי ידוע לו שהמתחם ממוקם בסמוך ובתוך מרחב של קהילת דייגים פעילה, לרבות ציוד עבודה, סירות, רשתות ומרחבי פעילות. הלקוח מתחייב לנהוג בכבוד ובאחריות כלפי הדייגים, סביבתם ורכושם, ולהבטיח שהתנהגות אורחיו תהיה מכבדת ושקטה ככל הנדרש. אין לגעת, להזיז, לעשות שימוש, או להיכנס לשטחי עבודה/אחסון של דייגים או כל גורם מקומי, אלא אם ניתנה לכך הסכמה מפורשת מלב ים. הלקוח מתחייב כי השימוש יתבצע אך ורק בגבולות המתחם, ולא תתבצע כניסה/עלייה על סירות, רשתות, מזחים ו/או אזורי עבודה וציוד, אלא באישור מפורש מראש ובכתב של לב ים. כל התנהגות פוגענית, אלימה, מסכנת, או מפריעה באופן חריג – תיחשב הפרה יסודית, ותאפשר ללב ים להפסיק את האירוע באופן מיידי, ללא החזר כספי." },
    { id: 'k6', t: "חניה וגישה למתחם", p: "החניה תתבצע אך ורק בחניון הציבורי הגדול בכניסה לכפר הדייגים. חל איסור על חניה בשטחי עבודה של דייגים, חסימת צירים, חסימת דרך מעבר, או הפרעה לתנועה המקומית. הלקוח יישא באחריות לכל קנס, גרירה, נזק או מחלוקת שתיגרם עקב חניה אסורה של מוזמניו. הלקוח מתחייב לוודא שמוזמניו שומרים על נתיבי מעבר פנויים, אינם מתקרבים לאזורי עבודה, ואינם מסכנים את פעילות הדייגים והקהילה." },
    { id: 'k7', t: "בטיחות, רחצה בים ואחריות", p: "הלקוח מאשר כי ידוע לו שאין במתחם ו/או בסביבתו שירותי הצלה, וכי מדובר באזור טבעי העלול להיות מסוכן. הלקוח מתחייב כי במהלך האירוע לא תתאפשר רחצה בים, כניסה למים, או פעילות ימית מכל סוג על ידי מוזמניו. מבלי לגרוע מן האמור, הלקוח נושא באחריות מלאה ובלעדית לשלום אורחיו, לרבות קטינים, וידאג להשגחה מותאמת בהתאם לאופי האירוע והרכב המשתתפים. הלקוח פוטר את לב ים מכל אחריות לכל נזק גוף ו/או רכוש, לרבות פציעה, החלקה, טביעה, חתכים, כוויות, וכל אירוע בטיחותי, ככל שאינו נובע מרשלנות חמורה או מעשה מכוון של לב ים." },
    { id: 'k8', t: "איסור אלכוהול", p: "חל איסור מוחלט על הכנסת אלכוהול למתחם, הגשת אלכוהול, או צריכת אלכוהול במתחם ו/או בסביבתו הקרובה במהלך האירוע. הלקוח מתחייב להבהיר תנאי זה למוזמנים מראש ולפקח על יישומו בפועל. הפרת סעיף זה תיחשב הפרה יסודית המזכה את לב ים בהפסקת האירוע באופן מיידי, ללא החזר כספי." },
    { id: 'k9', t: "איסור הכנסת ציוד מסוכן", p: "חל איסור מוחלט על הכנסת והפעלת ציוד ו/או חומרים מסוכנים במתחם ו/או בסביבתו, לרבות (אך לא רק): נרגילות, זיקוקים, נפצים, גזיות, מנגלים, גרילים, מדורות, בלוני גז, אש פתוחה, חומרים דליקים וכל ציוד העלול לסכן אדם או רכוש. חל איסור להביא למתחם בעלי חיים ו/או להפעיל רחפנים, אלא אם ניתן לכך אישור מראש ובכתב של לב ים. הפרת סעיף זה תיחשב הפרה יסודית ותאפשר ללב ים להפסיק את האירוע באופן מיידי וללא החזר כספי." },
    { id: 'k10', t: "רעש, מוזיקה והתנהלות באירוע", p: "השימוש במוזיקה ו/או ציוד הגברה יתבצע בעוצמה סבירה ובהתאם לחוק, לרבות חוקי עזר עירוניים והנחיות לב ים. הלקוח מתחייב שלא להביא ו/או להפעיל במתחם, ללא אישור מראש ובכתב של לב ים, ציוד הגברה בעוצמה חריגה, רמקולים מקצועיים ו/או שירותי DJ/הפקה מקצועיים. מבלי לגרוע מהוראות הסכם זה, לב ים רשאית בכל עת, לפי שיקול דעתה ובמידת הצורך, להורות על הפסקת מוזיקה/הנמכת עוצמה/ניתוק ציוד ו/או כל פעולה סבירה אחרת לצורך שמירה על הסדר והבטיחות, והדבר לא ייחשב כהפרת התחייבויותיה. אי-ציות לדרישת לב ים בעניין רעש ייחשב הפרה יסודית." },
    { id: 'k11', t: "ניקיון, סדר ופינוי פסולת", p: "הלקוח מתחייב להשיב את המתחם בסיום האירוע כשהוא נקי, מסודר וללא פסולת, לרבות שיירי אוכל, בקבוקים, כלים, בדלי סיגריות וכיוצ״ב. במקרה של אי-פינוי פסולת או השארת לכלוך חריג – יחויב הלקוח בדמי ניקיון חריג בסכום הקבוע בעיקרי ההסכם, וזאת בנוסף לכל חיוב בגין נזק אם נגרם. לב ים רשאית לקזז חיובים אלה מהפיקדון (ככל שנגבה) ו/או לחייב את אמצעי התשלום של הלקוח בהתאם להסכמה שניתנה בעת ההזמנה." },
    { id: 'k12', t: "פיקדון ונזקים", p: "הלקוח אחראי לכל נזק שייגרם במהלך האירוע, לרבות לציוד, לתשתיות, לריהוט, לצמחייה ולכל רכוש המצוי במתחם או בסביבתו הקרובה. פיקדון (ככל שנגבה) ותנאי החזרתו מפורטים בעיקרי ההסכם. ככל שיתגלו נזקים, לב ים תהיה רשאית לקזז את עלות התיקון מהפיקדון, ואם עלות התיקון גבוהה מסכום הפיקדון – הלקוח ישלים את ההפרש בתוך 7 ימים ממסירת דרישה." },
    { id: 'k13', t: "ספקים חיצוניים", p: "ככל שהלקוח מבקש להכניס למתחם ספקים חיצוניים (לרבות קייטרינג, צילום, מפעילים, שירותי הגברה/תאורה וכיו״ב) – הדבר יתאפשר רק בתיאום מראש ובכתב עם לב ים. הלקוח יישא באחריות מלאה להתנהלותם של הספקים ולכל נזק שייגרם על ידם." },
    { id: 'k14', t: "שיפוי בגין נזק לצדדים שלישיים", p: "הלקוח מתחייב לשפות ולפצות את לב ים, מיד עם דרישתה הראשונה, בגין כל נזק, הפסד, הוצאה, דרישה או תביעה של צד שלישי (לרבות אורחים, ספקים, דייגים או כל גורם אחר), אשר נובעים ממעשה או מחדל של הלקוח ו/או מי מאורחיו ו/או מי מטעמו במהלך האירוע. הלקוח מצהיר ומתחייב כי הוא אחראי באופן מלא לכל פעולה ו/או מחדל של אורחיו ו/או ספקיו ו/או מי מטעמו, והם ייחשבו לעניין הסכם זה כאילו נעשו על ידו. אין באמור כדי לגרוע מכל זכות אחרת העומדת ללב ים לפי הסכם זה ו/או לפי דין." },
    { id: 'k15', t: "צילום ותיעוד האירוע", p: "הלקוח מאשר כי לב ים ו/או מי מטעמה רשאית לצלם ולתעד במהלך האירוע (צילום סטילס ו/או וידאו), לרבות את המתחם, האווירה, והמשתתפים, והכול בהתאם לדין. הלקוח נותן ללב ים אישור בלתי חוזר לעשות שימוש בצילומים לצרכי פרסום, שיווק וקידום עסקי של לב ים, לרבות באתר אינטרנט, רשתות חברתיות, חומרי פרסום והצגת תיק עבודות, ללא תמורה ללקוח. ככל שהלקוח מבקש שלא ייעשה שימוש בצילומים הכוללים צילום תקריב של אורחים מזוהים, עליו להודיע ללב ים בכתב מראש, ולב ים תפעל במידת האפשר לכבד בקשה זו." },
    { id: 'k16', t: "ביטול ודחייה", p: "ביטול עסקה יתבצע בהתאם לדין ובכפוף להוראות תקנות הגנת הצרכן, ככל שהן חלות על ההתקשרות. דמי הביטול והתנאים לשינוי המועד הם לפי מדיניות הביטול שבהצעה המצורפת להסכם זה (נספח א׳). במקרה של תנאי מזג אוויר קיצוניים ו/או הנחיות ביטחוניות ו/או נסיבות שאינן בשליטת לב ים, רשאית לב ים לדחות את האירוע, ובמידת האפשר יתואם מועד חלופי – ללא התחייבות מצד לב ים לזמינות." },
    { id: 'k17', t: "הפסקת האירוע", p: "לב ים רשאית להפסיק את האירוע באופן מיידי במקרה של הפרה יסודית, לרבות (אך לא רק): אלכוהול, אלימות/ריב, פגיעה בדייגים/ברכוש, חריגה משמעותית ממספר המשתתפים, רעש חריג, אי-ציות להנחיות בטיחות. לב ים רשאית להתנות את המשך קיום האירוע בכך שהאירוע מתנהל באופן סביר, שקט ובטוח, ובהתאם להנחיותיה בזמן אמת. במקרה של הפסקת האירוע, הלקוח לא יהיה זכאי להחזר כספי, ולב ים תהיה רשאית לדרוש פינוי מיידי של המתחם." },
    { id: 'k18', t: "שונות", p: "הסכם זה מהווה את מלוא ההסכמות בין הצדדים, וכל שינוי בו ייעשה בכתב בלבד. אי-אכיפת זכות כלשהי לא תיחשב כוויתור עליה. לב ים אינה אחראית לאובדן, גניבה או נזק לרכוש אישי של הלקוח ו/או אורחיו ו/או ספקיו במהלך האירוע ובסביבת המתחם. סמכות השיפוט הבלעדית לכל מחלוקת תהא לבית המשפט המוסמך במחוז חיפה." },
  ],
  // "עיקרי ההסכם" as the database writes them for the link: the quote's lines, then the template's,
  // without the customer's phone and email and without a line left empty
  keyFacts: [
    { label: 'שם הלקוח', value: 'חברת הדגמה בע״מ', note: '' },
    { label: 'תאריך האירוע', value: '12/03/2027', note: '' },
    { label: 'שעות האירוע', value: '09:00–16:00', note: '' },
    { label: 'סוג האירוע', value: 'יום צוות', note: '' },
    { label: 'מספר משתתפים', value: '40', note: '' },
    { label: 'התמורה', value: '5,310 ₪ (כולל מע״מ)', note: '' },
    { label: 'תנאי תשלום', value: 'מקדמה 30% בהזמנה, היתרה ביום האירוע', note: '' },
    { label: 'תקרת משתתפים', value: '40', note: 'אלא אם אושר אחרת מראש ובכתב' },
    { label: 'מועד החזר פיקדון', value: '7 ימים', note: 'בכפוף לבדיקה שאין נזק' },
    { label: 'זמן חסד לפינוי', value: '30 דקות', note: '' },
  ],
  declaration:
    'אני מאשר/ת כי קראתי את ההסכם, הבנתי את תנאיו, אני מסכים/ה להם ומתחייב/ת לפעול לפיהם. ידוע לי כי הפרה של תנאי מהותי עשויה להביא להפסקת האירוע לאלתר וללא החזר כספי.',
  contractHash: '',
}

/** Shown in the signed states when nobody signed in this session. */
const DEMO_SIGNED: SignedInfo = { name: 'דנה לדוגמה', d: '10.02.2027', t: '14:32', method: 'link', strokes: null, us: null }

export const DEMO_VIEWS: View[] = ['quote', 'contract', 'signed', 'deposit', 'paid', 'expired']

/** `#demo` → quote, `#demo-contract` → contract, …; anything else is not a demo link. */
export function viewFromHash(hash: string): View | null {
  const h = hash.replace(/^#/, '')
  if (h === 'demo') return 'quote'
  const m = /^demo-([a-z]+)$/.exec(h)
  const v = m ? (m[1] as View) : null
  return v && v !== 'quote' && DEMO_VIEWS.includes(v) ? v : null
}

export const hashForView = (view: View): string => (view === 'quote' ? '#demo' : `#demo-${view}`)

/** The demo as it opens, before any view is entered: an open quote with two threads on it. A
 *  function, not a constant: a call at module level is one the bundler cannot drop, and this file
 *  must leave a production build whole. */
const base = (): LinkState => ({
  ...blankState(DEMO_QUOTE, 'quote'),
  custName: 'דנה',
  threads: {
    'line:v1': [
      { seq: 1, who: 'you', name: 'דנה', text: 'אפשר להיכנס כבר ב-08:30 כדי להתארגן?' },
      { seq: 2, who: 'us', text: 'כן, המתחם פתוח לכם מ-08:30.' },
    ],
    'line:f2': [
      { seq: 3, who: 'you', name: 'דנה', text: 'אנחנו 40 ולא 35. ויש מנה צמחונית?' },
      { seq: 4, who: 'us', text: 'עדכנו ל-40. יש מנה צמחונית לכל מי שיבקש, רק תגידו לנו כמה.', isNew: true },
    ],
  },
})

/** Entering a view of the demo. Its switcher can land on a signed state nobody signed, which then shows a made-up signer. */
export function enterDemo(s: LinkState, view: View): LinkState {
  const next = { ...enter(s, view), agreement: agreementIn(view), payment: paymentIn(view, s.quote) }
  return isSignedView(view) && !next.signed ? { ...next, signed: DEMO_SIGNED } : next
}

/** What the demo's customer has paid in each view: nothing, the deposit, all of it. */
function paymentIn(view: View, q: Quote): Payment | null {
  if (!isSignedView(view)) return null
  const { total, deposit } = computeTotals({ verticals: q.verticals, discountPct: q.discountPct, vatRate: q.vat, depositPct: q.depositPct })
  const got = view === 'paid' ? total : view === 'deposit' ? deposit : 0
  return { deposit, depositDue: '17.02.2027', got, left: total - got, total, update: null, extra: false }
}

/** Where the demo's agreement stands in each view: Lev Yam approved first; from the contract on, both have. */
function agreementIn(view: View): LinkState['agreement'] {
  if (view === 'quote') return { us: true, you: false, canApprove: true }
  if (view === 'expired') return { us: false, you: false, canApprove: false }
  return { us: true, you: true, canApprove: false }
}

export const demoState = (view: View): LinkState => enterDemo(base(), view)

/** The demo has no Lev Yam on the other side, so it plays their part: every pending change request is accepted. */
export function acceptRequests(s: LinkState): LinkState {
  let quote = s.quote
  for (const [k, r] of Object.entries(s.requests) as [FactKey, ChangeRequest][]) {
    if (k === 'hours') quote = { ...quote, hoursFrom: r.a, hoursTo: r.b }
    else quote = { ...quote, [k]: r.a }
  }
  return { ...s, quote, requests: {}, changed: true }
}
