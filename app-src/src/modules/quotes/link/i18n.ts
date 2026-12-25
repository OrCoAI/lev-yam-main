// The customer page's own dictionary: Hebrew + Levantine Arabic (both RTL — only `lang`
// changes). Self-contained on purpose: the link code imports nothing from the staff client
// (ADR 0083), so it carries a tiny hook of its own. The language lives in memory only.
import { createContext, createElement, Fragment, useContext, useMemo, type ReactNode } from 'react'
import type { Lang } from './types'

const he = {
  docTitle: 'לב ים · הצעת מחיר', demoMark: 'דוגמה', needName: 'נא לכתוב שם מלא.', needValue: 'נא למלא ערך.', demo: 'דוגמה · כל הנתונים בדויים', sQuote: 'הצעה פתוחה', sContract: 'הסכם לחתימה', sSigned: 'נחתם', sDeposit: 'התקבלה מקדמה', sPaid: 'שולם במלואו', sExpired: 'פג תוקף',
  lang: 'العربية', quote: 'הצעת מחיר', contract: 'הסכם', version: 'גרסה', updatedOn: 'עודכנה', tag: 'המקום שבו הלב פוגש את הים',
  customer: 'לקוח', contact: 'איש קשר', type: 'סוג האירוע', date: 'תאריך', hours: 'שעות', guests: 'משתתפים',
  step1: 'אישור ההצעה', step2: 'חתימה על ההסכם', step3: 'מקדמה', step4: 'תשלום מלא', stepsAria: 'שלבי התהליך', stepOf: 'שלב {n} מתוך {m}', stepsDone: 'כל השלבים הושלמו',
  nowQuoteT: 'עברו על ההצעה ואשרו אותה',
  nowContractT: 'ההצעה אושרה. עכשיו חותמים על ההסכם',
  nowContractB: 'ההסכם נוצר מההצעה שאישרתם. קראו אותו, ואם יש שאלה על סעיף כתבו לנו מתחתיו. החתימה בסוף העמוד.',
  nowSignedT: 'ההסכם נחתם. נשאר להעביר מקדמה',
  nowSignedB: 'נתאם אתכם את התשלום בוואטסאפ.',
  nowDepositT: 'המקדמה התקבלה. נשארה היתרה',
  nowDepositB: 'היתרה משולמת עד יום האירוע. נתאם אתכם את התשלום בוואטסאפ.',
  nowFullT: 'ההסכם נחתם. נשאר להעביר את התשלום',
  nowFullB: 'התשלום הוא עד יום האירוע. נתאם אתכם בוואטסאפ.',
  nowMoreT: 'ההצעה עודכנה. נשארה יתרה לתשלום', updatedTotal: 'סה״כ מעודכן', gotSoFar: 'התקבל עד כה',
  updateLine: 'עודכן ב־{d}, בהסכמתכם: {g} משתתפים, סה״כ {a}. ההסכם שלמטה הוא כפי שנחתם.', updateLineBare: 'עודכן ב־{d}, בהסכמתכם: סה״כ {a}. ההסכם שלמטה הוא כפי שנחתם.',
  nowPaidT: 'כל התשלום התקבל. תודה!',
  nowPaidB: 'לא נשאר מה לשלם.',
  nowExpiredT: 'תוקף ההצעה הסתיים ב־{d}',
  nowExpiredB: 'אפשר עדיין לקרוא אותה. כדי לאשר, בקשו מלב ים להאריך את התוקף.',
  nowExpiredYouB: 'האישור שלכם רשום אצלנו. כדי להמשיך, לב ים צריכים להאריך את התוקף: בקשו מהם בוואטסאפ.',
  newsShown: 'ההצעה עודכנה. לפניכם גרסה {v}, הגרסה העדכנית.', newsOk: 'הבנתי',
  newsWaits: 'לב ים עדכנו את ההצעה. מה שמוצג כאן כבר אינו הנוסח האחרון.', newsLoad: 'להצגת הנוסח העדכני',
  updatedNote: 'משהו התעדכן בינתיים, ולכן הפעולה שלכם לא נשלחה. זה הנוסח העדכני: עברו עליו ונסו שוב.',
  total: 'סה״כ לתשלום', inclVat: 'כולל מע״מ', exVat: '{a} לפני מע״מ', depositLab: 'מקדמה {p}%', until: 'עד {d}', balanceLab: 'יתרה', onDay: 'ביום האירוע', depositNow: 'מקדמה לתשלום', contractTotal: 'סה״כ ההסכם',
  balanceNow: 'יתרה לתשלום', untilEvent: 'עד יום האירוע, {d}', depositGot: 'מקדמה שהתקבלה', paidOk: 'כל התשלום התקבל',
  usOk: 'לב ים אישרו', yourOk: 'ממתין לאישור שלכם', bothOk: 'שני הצדדים אישרו את ההצעה', bothSigned: 'שני הצדדים חתמו', youSigned: 'חתמתם על ההסכם', depositOk: 'המקדמה התקבלה', validLine: 'ההצעה בתוקף עד {d}',
  newReply: 'תשובה חדשה מלב ים: {l}', pendingReq: 'בקשת השינוי שלכם ממתינה לאישור לב ים: {l}',
  details: 'פרטי האירוע', tapEdit: 'משהו לא מדויק? לחצו ועדכנו כדי לבקש שינוי', reqTitle: 'בקשת שינוי', reqNow: 'כרגע:', reqSend: 'שליחת הבקשה', cancelBtn: 'ביטול', reqTag: 'ביקשתם', reqWait: 'ממתין לאישור', reqWithdraw: 'ביטול הבקשה',
  reqNote: 'הבקשה נשלחה ללב ים. הפרט יתעדכן כאן אחרי שיאשרו.', reqDemo: 'הדגמה: לב ים מאשרים', reqDone: 'לב ים אישרו את השינוי.', reqAccepted: 'לב ים אישרו את השינוי. הוא יופיע כאן בגרסה הבאה של ההצעה.',
  sending: 'שולחים…', sendFailed: 'לא נשלח. בדקו את החיבור ונסו שוב.', sendBusy: 'נשלחו הרבה הודעות בדקה האחרונה. נסו שוב בעוד דקה.', sendStale: 'ההצעה עודכנה בינתיים והיא נטענת מחדש. שלחו שוב אחרי שתופיע.', sendClosed: 'ההצעה כבר לא פתוחה לשינויים.', from: 'משעה', to: 'עד שעה', hoursOrder: 'שעת הסיום צריכה להיות אחרי שעת ההתחלה.',
  breakdown: 'פירוט ההצעה', lineHint: 'שאלה על שורה? כתבו לנו מתחתיה', ask: 'שאלה או הערה', comments: '{n} הודעות', comments1: 'הודעה אחת', isNew: 'תשובה חדשה', you: 'אתם', write: 'כתבו שאלה או בקשה לשינוי', generalWrite: 'כתבו שאלה כללית על ההצעה', name: 'השם שלך', asName: 'נשלח בשם {n}', send: 'שליחה', levyam: 'לב ים',
  summary: 'סיכום מחיר', subtotal: 'סה״כ', discount: 'הנחה {p}%', lineOff: 'הנחה {d}', before: 'סה״כ לפני מע״מ', vat: 'מע״מ {p}%', payTitle: 'מועדי תשלום', terms: 'תנאים כלליים', cancel: 'מדיניות ביטול',
  approveCta: 'אישור ההצעה', approveHelp: 'האישור הוא על גרסה {v} בדיוק כפי שהיא מופיעה כאן. אם ההצעה תתעדכן, נבקש אישור מחדש.', approveGo: 'אני מאשר/ת את ההצעה', approveBack: 'חזרה להצעה', approveNext: 'אחרי האישור ההסכם ייפתח כאן.', fullName: 'שם מלא',
  talk: 'שאלות והודעות', talkEmpty: 'עדיין אין הודעות.', general: 'שאלה כללית', wa: 'וואטסאפ ללב ים', pdfSigned: 'הורדת ההסכם החתום (PDF)', pdfHow: 'ייפתח חלון הדפסה: שמרו ממנו קובץ PDF.', pdfNoPrint: 'חלון ההדפסה לא נפתח? פתחו את הקישור בדפדפן (Safari או Chrome) ונסו שוב.', pdfFile: 'הסכם לב ים {n}', pdfQuoteShort: 'הורדה כ-PDF', pdfOffer: 'הורדת ההצעה (PDF)', pdfQuoteFile: 'הצעת מחיר לב ים {n} גרסה {v}',
  contractTitle: 'הסכם לאירוע', parties: 'בין לב ים לבין {c}', keyFacts: 'עיקרי ההסכם', clauses: 'סעיפי ההסכם', clauseHint: 'לחצו על סעיף כדי לקרוא אותו. שאלה? כתבו לנו מתחתיו', showAll: 'פתיחת כל הסעיפים', foldAll: 'סגירת כל הסעיפים',
  agreedQuote: 'ההצעה שסוכמה', appendixHint: 'ההצעה שאישרתם היא חלק מההסכם.', showQuote: 'הצגת ההצעה', backContract: 'חזרה להסכם',
  sign: 'חתימה על ההסכם', idNum: 'מספר זהות או ח.פ.', sigLab: 'חתימה', drawHere: 'חתמו כאן באצבע או בעכבר', clear: 'ניקוי', read: 'קראתי את ההסכם ואני מאשר/ת אותו.',
  privacy: 'כדי לתעד את החתימה נשמור את השם, מספר הזהות, החתימה, השעה, כתובת ה-IP וסוג המכשיר.', signGo: 'חתימה על ההסכם', signFirst: 'מעבר לחתימה', missing: 'כדי לחתום חסר:', readWord: 'סימון האישור', ready: 'הכול מוכן, אפשר לחתום.',
  signedTitle: 'ההסכם החתום', signedOn: 'נחתם ב־{d} בשעה {t}', signedOnDay: 'נחתם ב־{d}', signedKeep: 'כדאי להוריד ולשמור את ההעתק החתום: הקישור נסגר כחודש אחרי האירוע.', sigYou: 'חתימת הלקוח', sigUs: 'חתימת לב ים', demoSig: 'חתימה לדוגמה',
  payWa: 'תיאום תשלום בוואטסאפ', askExtend: 'בקשת הארכה בוואטסאפ', waAskQuote: 'שלום, יש לי שאלה על הצעת המחיר {n}', waAskContract: 'שלום, יש לי שאלה על ההסכם של הצעה {n}', waPay: 'שלום, לגבי ההסכם של הצעה {n}: אשמח לתאם את תשלום המקדמה.', waFull: 'שלום, לגבי ההסכם של הצעה {n}: אשמח לתאם את התשלום.', waBalance: 'שלום, לגבי הצעה {n}: אשמח לתאם את תשלום היתרה.', waExtend: 'שלום, התוקף של הצעה {n} עבר. אשמח להאריך אותו.', waClosed: 'שלום, פתחתי קישור להצעה מלב ים והוא כבר לא פעיל.',
  changedTag: 'חדש בגרסה {v}', dockTotal: 'סה״כ {vat}', dockDeposit: 'מקדמה עד {d}', dockBalance: 'יתרה עד {d}', dockFull: 'לתשלום עד {d}',
  closedT: 'ההצעה אינה זמינה', closedB: 'ייתכן שהקישור הוחלף או נסגר. לכל שאלה אפשר לכתוב לנו בוואטסאפ.',
  loadingQuote: 'פותחים את ההצעה…', failT: 'לא הצלחנו לפתוח את ההצעה', failB: 'ייתכן שהחיבור נקטע. נסו שוב בעוד רגע.', retry: 'לנסות שוב',
  waAskQuoteLink: 'שלום, ניסיתי לפתוח קישור להצעה מלב ים והוא לא נפתח.', noVat: 'לא כולל מע״מ',
  nowQuoteBWa: 'יש שאלה, בקשה לשינוי, או שהכול מתאים? כתבו לנו בוואטסאפ ונמשיך משם.',
  approveWa: 'אישור ההצעה בוואטסאפ', waApprove: 'שלום, קראתי את הצעת המחיר {n} (גרסה {v}) ואני מאשר/ת אותה.',
  nowWaitUsT: 'אישרתם את ההצעה', nowWaitUsB: 'תודה. ההסכם ייפתח כאן ברגע שגם לב ים יאשרו את הגרסה הזאת. יש שאלה? כתבו לנו מתחת לשורה המתאימה.',
  usWait: 'ממתין לאישור של לב ים', youOk: 'אישרתם', approveNextWait: 'אחרי האישור שלכם ושל לב ים, ההסכם ייפתח כאן.',
  signedPaper: 'נחתם על נייר', signedAlone: 'ללא חתימת הלקוח', aloneOk: 'לב ים חתמו על ההסכם, על סמך אישור ההצעה שלכם', signing: 'שולחים את החתימה…', declTitle: 'הצהרת הלקוח', partiesFull: 'בין {co} (להלן: ״לב ים״) ובין {c} (להלן: ״הלקוח״), הוסכם כדלקמן:',
  writeWa: 'כתבו לנו בוואטסאפ', waWaitUs: 'שלום, אישרתי את הצעת המחיר {n} (גרסה {v}) בקישור.',
}

export type DictKey = keyof typeof he

const ar: Record<DictKey, string> = {
  docTitle: 'ليف يام · عرض سعر', demoMark: 'مثال', needName: 'الرجاء كتابة الاسم الكامل.', needValue: 'الرجاء تعبئة قيمة.', demo: 'نموذج · كل البيانات غير حقيقية', sQuote: 'عرض مفتوح', sContract: 'اتفاقية للتوقيع', sSigned: 'تم التوقيع', sDeposit: 'تم استلام العربون', sPaid: 'مدفوع بالكامل', sExpired: 'انتهت الصلاحية',
  lang: 'עברית', quote: 'عرض سعر', contract: 'اتفاقية', version: 'نسخة', updatedOn: 'آخر تحديث', tag: 'حيث يلتقي القلب بالبحر',
  customer: 'الزبون', contact: 'جهة الاتصال', type: 'نوع المناسبة', date: 'التاريخ', hours: 'الساعات', guests: 'المشاركون',
  step1: 'الموافقة على العرض', step2: 'توقيع الاتفاقية', step3: 'العربون', step4: 'الدفع الكامل', stepsAria: 'مراحل العملية', stepOf: 'الخطوة {n} من {m}', stepsDone: 'كل الخطوات اكتملت',
  nowQuoteT: 'راجعوا العرض ووافقوا عليه',
  nowContractT: 'تمت الموافقة على العرض. هلأ بنوقّع الاتفاقية',
  nowContractB: 'الاتفاقية مبنية على العرض اللي وافقتم عليه. اقرأوها، وإذا في سؤال على بند اكتبوا لنا تحته. التوقيع بآخر الصفحة.',
  nowSignedT: 'تم توقيع الاتفاقية. بقي تحويل العربون',
  nowSignedB: 'بننسّق معكم الدفع على واتساب.',
  nowDepositT: 'استلمنا العربون. بقي الباقي',
  nowDepositB: 'الباقي بيندفع حتى يوم المناسبة. بننسّق معكم الدفع على واتساب.',
  nowFullT: 'تم توقيع الاتفاقية. بقي تحويل المبلغ',
  nowFullB: 'الدفع حتى يوم المناسبة. بننسّق معكم على واتساب.',
  nowMoreT: 'تحدّث العرض. بقي مبلغ للدفع', updatedTotal: 'المجموع المحدّث', gotSoFar: 'المستلم حتى الآن',
  updateLine: 'تحدّث في {d} بالاتفاق معكم: {g} مشاركين، المجموع {a}. الاتفاقية تحت هي مثل ما توقّعت.', updateLineBare: 'تحدّث في {d} بالاتفاق معكم: المجموع {a}. الاتفاقية تحت هي مثل ما توقّعت.',
  nowPaidT: 'استلمنا كل المبلغ. شكرًا!',
  nowPaidB: 'ما بقي شي للدفع.',
  nowExpiredT: 'انتهت صلاحية العرض في {d}',
  nowExpiredB: 'ممكن تقرأوه بعد. للموافقة، اطلبوا من ليف يام تمديد الصلاحية.',
  nowExpiredYouB: 'موافقتكم مسجّلة عنا. للمتابعة، لازم ليف يام يمدّدوا الصلاحية: اطلبوا منهم على واتساب.',
  newsShown: 'العرض تحدّث. قدّامكم النسخة {v}، وهي الأخيرة.', newsOk: 'تمام',
  newsWaits: 'ليف يام حدّثوا العرض. اللي معروض هون مش آخر نسخة.', newsLoad: 'لعرض آخر نسخة',
  updatedNote: 'في شي تحدّث بهالوقت، عشان هيك الخطوة تبعتكم ما انبعتت. هاي النسخة الحالية: راجعوها وجرّبوا كمان مرة.',
  total: 'المجموع للدفع', inclVat: 'شامل الضريبة', exVat: '{a} قبل الضريبة', depositLab: 'عربون {p}%', until: 'حتى {d}', balanceLab: 'الباقي', onDay: 'يوم المناسبة', depositNow: 'العربون للدفع', contractTotal: 'مجموع الاتفاقية',
  balanceNow: 'الباقي للدفع', untilEvent: 'حتى يوم المناسبة، {d}', depositGot: 'العربون المستلم', paidOk: 'تم استلام كل المبلغ',
  usOk: 'ليف يام وافقوا', yourOk: 'بانتظار موافقتكم', bothOk: 'الطرفان وافقا على العرض', bothSigned: 'الطرفان وقّعا', youSigned: 'وقّعتوا على الاتفاقية', depositOk: 'تم استلام العربون', validLine: 'العرض ساري حتى {d}',
  newReply: 'رد جديد من ليف يام: {l}', pendingReq: 'طلب التغيير تبعكم بانتظار موافقة ليف يام: {l}',
  details: 'تفاصيل المناسبة', tapEdit: 'في شي مش دقيق؟ اضغطوا على التفصيل لطلب تغييره', reqTitle: 'طلب تغيير', reqNow: 'حاليًا:', reqSend: 'إرسال الطلب', cancelBtn: 'إلغاء', reqTag: 'طلبتم', reqWait: 'بانتظار الموافقة', reqWithdraw: 'إلغاء الطلب',
  reqNote: 'تم إرسال الطلب إلى ليف يام. التفصيل بيتحدّث هون بعد موافقتهم.', reqDemo: 'نموذج: ليف يام يوافقون', reqDone: 'ليف يام وافقوا على التغيير.', reqAccepted: 'ليف يام وافقوا على التغيير. رح يظهر هون بالنسخة الجاية من العرض.',
  sending: 'عم نبعت…', sendFailed: 'ما انبعت. تأكدوا من الاتصال وجرّبوا كمان مرة.', sendBusy: 'انبعتت رسايل كتير بآخر دقيقة. جرّبوا كمان مرة بعد دقيقة.', sendStale: 'العرض تحدّث بهالوقت وعم ينحمّل من جديد. ابعتوا كمان مرة بعد ما يظهر.', sendClosed: 'العرض ما عاد مفتوح للتغييرات.', from: 'من الساعة', to: 'حتى الساعة', hoursOrder: 'ساعة النهاية لازم تكون بعد ساعة البداية.',
  breakdown: 'تفاصيل العرض', lineHint: 'سؤال على بند؟ اكتبوا لنا تحته', ask: 'سؤال أو ملاحظة', comments: '{n} رسائل', comments1: 'رسالة واحدة', isNew: 'رد جديد', you: 'أنتم', write: 'اكتبوا سؤال أو طلب تغيير', generalWrite: 'اكتبوا سؤال عام عن العرض', name: 'اسمك', asName: 'بيتبعت باسم {n}', send: 'إرسال', levyam: 'ليف يام',
  summary: 'ملخص السعر', subtotal: 'المجموع', discount: 'خصم {p}%', lineOff: 'خصم {d}', before: 'المجموع قبل الضريبة', vat: 'ضريبة {p}%', payTitle: 'مواعيد الدفع', terms: 'شروط عامة', cancel: 'سياسة الإلغاء',
  approveCta: 'الموافقة على العرض', approveHelp: 'الموافقة هي على النسخة {v} تمامًا مثل ما هي ظاهرة هون. إذا تغيّر العرض، بنطلب موافقة من جديد.', approveGo: 'أوافق على العرض', approveBack: 'رجوع للعرض', approveNext: 'بعد الموافقة بتنفتح الاتفاقية هون.', fullName: 'الاسم الكامل',
  talk: 'أسئلة ورسائل', talkEmpty: 'ما في رسائل بعد.', general: 'سؤال عام', wa: 'واتساب ليف يام', pdfSigned: 'تنزيل الاتفاقية الموقّعة (PDF)', pdfHow: 'رح تنفتح نافذة الطباعة: احفظوا منها ملف PDF.', pdfNoPrint: 'ما انفتحت نافذة الطباعة؟ افتحوا الرابط بالمتصفح (Safari أو Chrome) وجرّبوا كمان مرة.', pdfFile: 'اتفاقية ليف يام {n}', pdfQuoteShort: 'تنزيل PDF', pdfOffer: 'تنزيل العرض (PDF)', pdfQuoteFile: 'عرض سعر ليف يام {n} نسخة {v}',
  contractTitle: 'اتفاقية المناسبة', parties: 'بين ليف يام و{c}', keyFacts: 'أهم ما في الاتفاقية', clauses: 'بنود الاتفاقية', clauseHint: 'اضغطوا على البند لقراءته. سؤال؟ اكتبوا لنا تحته', showAll: 'فتح كل البنود', foldAll: 'إغلاق كل البنود',
  agreedQuote: 'العرض المتفق عليه', appendixHint: 'العرض اللي وافقتم عليه هو جزء من الاتفاقية.', showQuote: 'عرض السعر', backContract: 'رجوع للاتفاقية',
  sign: 'التوقيع على الاتفاقية', idNum: 'رقم الهوية أو رقم الشركة', sigLab: 'التوقيع', drawHere: 'وقّعوا هون بالإصبع أو بالفأرة', clear: 'مسح', read: 'قرأت الاتفاقية وأوافق عليها.',
  privacy: 'لتوثيق التوقيع بنحفظ الاسم، رقم الهوية، التوقيع، الوقت، عنوان الـIP ونوع الجهاز.', signGo: 'التوقيع على الاتفاقية', signFirst: 'للتوقيع', missing: 'ناقص للتوقيع:', readWord: 'تأكيد القراءة', ready: 'كل شي جاهز، ممكن توقّعوا.',
  signedTitle: 'الاتفاقية الموقّعة', signedOn: 'تم التوقيع في {d} الساعة {t}', signedOnDay: 'تم التوقيع في {d}', signedKeep: 'يُفضّل تنزّلوا النسخة الموقّعة وتحفظوها: الرابط بيتسكّر بعد حوالي شهر من المناسبة.', sigYou: 'توقيع الزبون', sigUs: 'توقيع ليف يام', demoSig: 'توقيع نموذجي',
  payWa: 'تنسيق الدفع على واتساب', askExtend: 'طلب تمديد على واتساب', waAskQuote: 'مرحبا، عندي سؤال عن عرض السعر {n}', waAskContract: 'مرحبا، عندي سؤال عن اتفاقية العرض {n}', waPay: 'مرحبا، بخصوص اتفاقية العرض {n}: بدّي أنسّق دفع العربون.', waFull: 'مرحبا، بخصوص اتفاقية العرض {n}: بدّي أنسّق الدفع.', waBalance: 'مرحبا، بخصوص العرض {n}: بدّي أنسّق دفع باقي المبلغ.', waExtend: 'مرحبا، صلاحية العرض {n} انتهت. بدّي أمدّدها.', waClosed: 'مرحبا، فتحت رابط عرض من ليف يام وهو صار مش فعّال.',
  changedTag: 'جديد في النسخة {v}', dockTotal: 'المجموع {vat}', dockDeposit: 'عربون حتى {d}', dockBalance: 'الباقي حتى {d}', dockFull: 'للدفع حتى {d}',
  closedT: 'العرض غير متوفر', closedB: 'ممكن الرابط تبدّل أو تسكّر. لأي سؤال اكتبوا لنا على واتساب.',
  loadingQuote: 'عم نفتح العرض…', failT: 'ما قدرنا نفتح العرض', failB: 'يمكن انقطع الاتصال. جرّبوا كمان مرة بعد شوي.', retry: 'جرّبوا كمان مرة',
  waAskQuoteLink: 'مرحبا، حاولت أفتح رابط عرض من ليف يام وما انفتح.', noVat: 'غير شامل الضريبة',
  nowQuoteBWa: 'عندكم سؤال، طلب تغيير، أو كل شي مناسب؟ اكتبوا لنا على واتساب ومنكمّل من هناك.',
  approveWa: 'الموافقة على العرض على واتساب', waApprove: 'مرحبا، قرأت عرض السعر {n} (نسخة {v}) وبوافق عليه.',
  nowWaitUsT: 'وافقتوا على العرض', nowWaitUsB: 'شكرًا. الاتفاقية بتنفتح هون أول ما ليف يام يوافقوا كمان على هالنسخة. عندكم سؤال؟ اكتبوا لنا تحت البند المناسب.',
  usWait: 'بانتظار موافقة ليف يام', youOk: 'وافقتوا', approveNextWait: 'بعد موافقتكم وموافقة ليف يام، بتنفتح الاتفاقية هون.',
  signedPaper: 'تم التوقيع على ورق', signedAlone: 'بدون توقيع الزبون', aloneOk: 'ليف يام وقّعوا على الاتفاقية، بناءً على موافقتكم على العرض', signing: 'عم نبعث التوقيع…', declTitle: 'تصريح الزبون', partiesFull: 'بين {co} (فيما يلي: "ليف يام") وبين {c} (فيما يلي: "الزبون")، تم الاتفاق على ما يلي:',
  writeWa: 'اكتبوا لنا على واتساب', waWaitUs: 'مرحبا، وافقت على عرض السعر {n} (نسخة {v}) بالرابط.',
}

const DICT: Record<Lang, Record<DictKey, string>> = { he, ar }

const SLOT = /\{(\w+)\}/g

/** A dictionary line with `{x}` slots filled by plain text — for attributes and links. */
export function translate(lang: Lang, key: DictKey, vars: Record<string, string | number> = {}): string {
  return DICT[lang][key].replace(SLOT, (_, x: string) => String(vars[x] ?? ''))
}

/** The same line with slots filled by elements (an LTR-isolated number, a name) — never HTML. */
function translateNodes(lang: Lang, key: DictKey, vars: Record<string, ReactNode>): ReactNode {
  const parts = DICT[lang][key].split(SLOT) // odd indexes are slot names
  return parts.map((part, i) => createElement(Fragment, { key: i }, i % 2 ? vars[part] ?? '' : part))
}

export const LangContext = createContext<Lang>('he')

interface Translator {
  lang: Lang
  t: (key: DictKey, vars?: Record<string, string | number>) => string
  tn: (key: DictKey, vars: Record<string, ReactNode>) => ReactNode
}

export function useT(): Translator {
  const lang = useContext(LangContext)
  return useMemo(
    () => ({
      lang,
      t: (key, vars) => translate(lang, key, vars),
      tn: (key, vars) => translateNodes(lang, key, vars),
    }),
    [lang],
  )
}
