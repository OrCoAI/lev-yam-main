-- =====================================================================
--  Lev Yam platform — QUOTES: the contract is built in the database
--  (shared-quote plan, stage 2; ADR 0084 decision 4)
--  Run AFTER 62_quotes_catalog.sql (it reads quotes.truthy). Idempotent.
--
--  Until now a contract was a row the browser inserted, from clauses
--  hard-coded in the client. From this file on:
--    * quotes.settings.contract_template holds the template the owner
--      edits in the module's settings: the company's name, the clauses,
--      the lines of "עיקרי ההסכם" the owner sets (fees, terms), who signs
--      for Lev Yam, and the customer's declaration. A write that is not
--      that shape is refused (a trigger), never stored and patched later.
--    * quotes.generate_contract(quote, mode) builds the contract from the
--      template and the quote, and keeps a copy of the quote as it stood —
--      נספח א׳, the appendix. 'create' makes it, and only if the quote has
--      none; on an unsigned contract 'rebuild' builds it again from the
--      template and 'refresh' keeps its text and refreshes only what comes
--      from the quote.
--    * quotes.save_contract_text(contract, clauses, facts) is the owner's
--      edit of one contract: its clauses, and the lines the template set.
--      What came from the quote is not editable — the quote is.
--    * The owner's signature is no longer copied into a contract when it
--      is generated (ADR 0084 decision 7): it joins at signing.
--
--  contracts.content, version 2 (a contract generated before this file has
--  no "v" and keeps the shape and the wording it was written in):
--    { "v": 2, "company", "customer", "signer", "declaration",
--      "clauses":  [{ "id", "title", "text" }],
--      "facts":    [{ "key", "label", "value", "note", "src": "quote" | "template" }],
--      "appendix": { the quote's document columns and its content } }
--
--  This file leaves direct writes to quotes.contracts open to a
--  'quotes.contracts' holder: the lockdown (73) closes them, so 73 is applied
--  again after this file.
--  No prices here: the fee lines are seeded empty and typed per tier.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) The shape of a template and of a contract's text. Each check raises;
--     none repairs. Limits are generous: the longest clause today is under
--     a thousand characters.
-- ---------------------------------------------------------------------
create or replace function quotes.is_text(v jsonb, lo integer, hi integer)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select coalesce(jsonb_typeof(v) = 'string' and char_length(btrim(v #>> '{}')) >= lo
                  and char_length(v #>> '{}') <= hi, false)
$$;

-- The keys of the lines the quote fills (contract_quote_facts, in its order):
-- a template line may not take one. The one list; the owner screens' copy
-- (contract.ts) is held to it by the template vectors in rls_matrix.sql.
create or replace function quotes.contract_quote_keys()
returns text[] language sql immutable
set search_path = pg_catalog
as $$
  select array['customer', 'phone', 'email', 'eventDate', 'hours', 'eventType', 'guests', 'price', 'paymentTerms']
$$;

-- A line's value and note, in a template and in a contract's edit alike.
create or replace function quotes.fact_text_ok(f jsonb)
returns boolean language sql immutable
set search_path = pg_catalog, quotes
as $$
  select quotes.is_text(f -> 'value', 0, 300) and quotes.is_text(f -> 'note', 0, 300)
$$;

create or replace function quotes.assert_clauses(clauses jsonb)
returns void language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  c jsonb;
begin
  if jsonb_typeof(clauses) is distinct from 'array'
     or jsonb_array_length(clauses) not between 1 and 60 then
    raise exception 'בהסכם בין סעיף אחד ל-60 סעיפים / في الاتفاقية بين بند واحد و60 بندًا';
  end if;
  for c in select e from jsonb_array_elements(clauses) e loop
    if jsonb_typeof(c) is distinct from 'object' or (c - 'id' - 'title' - 'text') <> '{}'::jsonb
       or jsonb_typeof(c -> 'id') is distinct from 'string' or (c ->> 'id') !~ '^[a-z0-9_-]{1,40}$'
       or not quotes.is_text(c -> 'title', 1, 200) or not quotes.is_text(c -> 'text', 1, 8000) then
      raise exception 'סעיף בהסכם צריך כותרת (עד 200 תווים) וטקסט (עד 8,000 תווים) / كل بند يحتاج عنوانًا (حتى 200 حرف) ونصًّا (حتى 8,000 حرف)';
    end if;
  end loop;
  if (select count(distinct e ->> 'id') from jsonb_array_elements(clauses) e) <> jsonb_array_length(clauses) then
    raise exception 'שני סעיפים בהסכם נושאים אותו מזהה / بندان في الاتفاقية يحملان المعرّف نفسه';
  end if;
end
$$;

-- The lines of "עיקרי ההסכם" a template sets. The keys the quote fills are
-- reserved: a template line may not pose as one of them.
create or replace function quotes.assert_template_facts(facts jsonb)
returns void language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  f jsonb;
begin
  if jsonb_typeof(facts) is distinct from 'array' or jsonb_array_length(facts) > 30 then
    raise exception 'בעיקרי ההסכם עד 30 שורות / في أهم بنود الاتفاقية حتى 30 سطرًا';
  end if;
  for f in select e from jsonb_array_elements(facts) e loop
    if jsonb_typeof(f) is distinct from 'object' or (f - 'key' - 'label' - 'value' - 'note') <> '{}'::jsonb
       or jsonb_typeof(f -> 'key') is distinct from 'string' or (f ->> 'key') !~ '^[A-Za-z][A-Za-z0-9_]{0,39}$'
       or (f ->> 'key') = any (quotes.contract_quote_keys())
       or not quotes.is_text(f -> 'label', 1, 120) or not quotes.fact_text_ok(f) then
      raise exception 'שורה בעיקרי ההסכם צריכה שם (עד 120 תווים), וערך והערה של עד 300 תווים / كل سطر يحتاج اسمًا (حتى 120 حرفًا) وقيمة وملاحظة حتى 300 حرف';
    end if;
  end loop;
  if (select count(distinct e ->> 'key') from jsonb_array_elements(facts) e) <> jsonb_array_length(facts) then
    raise exception 'שתי שורות בעיקרי ההסכם נושאות אותו מזהה / سطران يحملان المعرّف نفسه';
  end if;
end
$$;

-- '{}' is a template nobody filled yet: it is stored, and generating from it is refused.
create or replace function quotes.assert_contract_template(t jsonb)
returns void language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
begin
  if t = '{}'::jsonb then
    return;
  end if;
  if jsonb_typeof(t) is distinct from 'object'
     or (t - 'company' - 'clauses' - 'facts' - 'signer' - 'declaration') <> '{}'::jsonb
     or not quotes.is_text(t -> 'company', 1, 200) or not quotes.is_text(t -> 'signer', 0, 120)
     or not quotes.is_text(t -> 'declaration', 1, 2000) then
    raise exception 'תבנית ההסכם צריכה שם חברה (עד 200 תווים), שם חותם (עד 120) והצהרת לקוח (עד 2,000) / قالب الاتفاقية يحتاج اسم الشركة (حتى 200 حرف) واسم الموقّع (حتى 120) وتصريح الزبون (حتى 2,000)';
  end if;
  perform quotes.assert_clauses(t -> 'clauses');
  perform quotes.assert_template_facts(t -> 'facts');
end
$$;

-- SECURITY DEFINER for one reason: the checks above are not executable by a
-- client role, and a trigger function calls what it calls as the writer. It
-- reads NEW and raises; it writes nothing.
create or replace function quotes.check_contract_template()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if tg_op = 'INSERT' or new.contract_template is distinct from old.contract_template then
    perform quotes.assert_contract_template(new.contract_template);
  end if;
  return new;
end
$$;

drop trigger if exists quotes_settings_template_check on quotes.settings;
create trigger quotes_settings_template_check
  before insert or update on quotes.settings
  for each row execute function quotes.check_contract_template();

-- ---------------------------------------------------------------------
--  2) The template every tier starts with: the standing clauses, in the
--     customer page's words — "לב ים" and "הלקוח" (defined in the contract's
--     opening line), "עיקרי ההסכם" for what used to be the details table
--     (owner, 2026-12-17). Written only into a template nobody filled: one
--     the owner edited on a tier is kept. The fee lines are empty on purpose.
-- ---------------------------------------------------------------------
update quotes.settings
set contract_template = jsonb_build_object(
    'company', 'גיסר אל פז בע״מ',
    'signer', 'אור כהן',
    'declaration', 'אני מאשר/ת כי קראתי את ההסכם, הבנתי את תנאיו, אני מסכים/ה להם ומתחייב/ת לפעול לפיהם. ידוע לי כי הפרה של תנאי מהותי עשויה להביא להפסקת האירוע לאלתר וללא החזר כספי.',
    'clauses', jsonb_build_array(
      jsonb_build_object('id', 'k1', 'title', 'מטרת ההסכם והגדרות',
        'text', 'הסכם זה מסדיר את תנאי שכירות המתחם ושימוש בו לצורך אירוע חד-פעמי של הלקוח, כמפורט בעיקרי ההסכם. הלקוח מתחייב להשתמש במתחם באופן סביר, אחראי, ובכפוף להוראות הסכם זה והדין, ולוודא התנהלות מכבדת, שקטה ובטוחה של האירוע לכל אורכו.'),
      jsonb_build_object('id', 'k2', 'title', 'תקופת השכירות ומהות השימוש',
        'text', 'השכרת המתחם הינה לתקופה המפורטת בעיקרי ההסכם, ולמטרת האירוע כפי שמופיעה בעיקרי ההסכם. הלקוח מתחייב להימנע מכל שימוש החורג ממטרת האירוע או שאינו תואם את אופיו של המתחם.'),
      jsonb_build_object('id', 'k3', 'title', 'תמורה, תשלום ואיחור בפינוי',
        'text', 'תמורת השכירות עבור האירוע ותנאי התשלום מפורטים בעיקרי ההסכם. לא ייחשב המתחם כמוזמן/מאושר סופית אלא לאחר קבלת אישור מלב ים על ביצוע התשלום. איחור בפינוי המתחם מעבר לזמן החסד הקבוע בעיקרי ההסכם יחייב את הלקוח בתוספת תשלום בהתאם לעיקרי ההסכם, וזאת בנוסף לכל סעד אחר העומד ללב ים.'),
      jsonb_build_object('id', 'k4', 'title', 'מספר משתתפים',
        'text', 'השכירות הינה עבור מספר המשתתפים כפי שמופיע בעיקרי ההסכם, ועד לתקרה הקבועה בהסכם זה. הלקוח מתחייב שלא לחרוג ממספר המשתתפים המאושר. כל חריגה ממספר המשתתפים המאושר מחייבת אישור מראש ובכתב של לב ים, ולב ים רשאית להתנות זאת בתשלום נוסף ו/או בהוספת אבטחה/פיקוח/סידורי תפעול.'),
      jsonb_build_object('id', 'k5', 'title', 'כיבוד קהילת הדייגים והסביבה',
        'text', 'הלקוח מצהיר כי ידוע לו שהמתחם ממוקם בסמוך ובתוך מרחב של קהילת דייגים פעילה, לרבות ציוד עבודה, סירות, רשתות ומרחבי פעילות. הלקוח מתחייב לנהוג בכבוד ובאחריות כלפי הדייגים, סביבתם ורכושם, ולהבטיח שהתנהגות אורחיו תהיה מכבדת ושקטה ככל הנדרש. אין לגעת, להזיז, לעשות שימוש, או להיכנס לשטחי עבודה/אחסון של דייגים או כל גורם מקומי, אלא אם ניתנה לכך הסכמה מפורשת מלב ים. הלקוח מתחייב כי השימוש יתבצע אך ורק בגבולות המתחם, ולא תתבצע כניסה/עלייה על סירות, רשתות, מזחים ו/או אזורי עבודה וציוד, אלא באישור מפורש מראש ובכתב של לב ים. כל התנהגות פוגענית, אלימה, מסכנת, או מפריעה באופן חריג – תיחשב הפרה יסודית, ותאפשר ללב ים להפסיק את האירוע באופן מיידי, ללא החזר כספי.'),
      jsonb_build_object('id', 'k6', 'title', 'חניה וגישה למתחם',
        'text', 'החניה תתבצע אך ורק בחניון הציבורי הגדול בכניסה לכפר הדייגים. חל איסור על חניה בשטחי עבודה של דייגים, חסימת צירים, חסימת דרך מעבר, או הפרעה לתנועה המקומית. הלקוח יישא באחריות לכל קנס, גרירה, נזק או מחלוקת שתיגרם עקב חניה אסורה של מוזמניו. הלקוח מתחייב לוודא שמוזמניו שומרים על נתיבי מעבר פנויים, אינם מתקרבים לאזורי עבודה, ואינם מסכנים את פעילות הדייגים והקהילה.'),
      jsonb_build_object('id', 'k7', 'title', 'בטיחות, רחצה בים ואחריות',
        'text', 'הלקוח מאשר כי ידוע לו שאין במתחם ו/או בסביבתו שירותי הצלה, וכי מדובר באזור טבעי העלול להיות מסוכן. הלקוח מתחייב כי במהלך האירוע לא תתאפשר רחצה בים, כניסה למים, או פעילות ימית מכל סוג על ידי מוזמניו. מבלי לגרוע מן האמור, הלקוח נושא באחריות מלאה ובלעדית לשלום אורחיו, לרבות קטינים, וידאג להשגחה מותאמת בהתאם לאופי האירוע והרכב המשתתפים. הלקוח פוטר את לב ים מכל אחריות לכל נזק גוף ו/או רכוש, לרבות פציעה, החלקה, טביעה, חתכים, כוויות, וכל אירוע בטיחותי, ככל שאינו נובע מרשלנות חמורה או מעשה מכוון של לב ים.'),
      jsonb_build_object('id', 'k8', 'title', 'איסור אלכוהול',
        'text', 'חל איסור מוחלט על הכנסת אלכוהול למתחם, הגשת אלכוהול, או צריכת אלכוהול במתחם ו/או בסביבתו הקרובה במהלך האירוע. הלקוח מתחייב להבהיר תנאי זה למוזמנים מראש ולפקח על יישומו בפועל. הפרת סעיף זה תיחשב הפרה יסודית המזכה את לב ים בהפסקת האירוע באופן מיידי, ללא החזר כספי.'),
      jsonb_build_object('id', 'k9', 'title', 'איסור הכנסת ציוד מסוכן',
        'text', 'חל איסור מוחלט על הכנסת והפעלת ציוד ו/או חומרים מסוכנים במתחם ו/או בסביבתו, לרבות (אך לא רק): נרגילות, זיקוקים, נפצים, גזיות, מנגלים, גרילים, מדורות, בלוני גז, אש פתוחה, חומרים דליקים וכל ציוד העלול לסכן אדם או רכוש. חל איסור להביא למתחם בעלי חיים ו/או להפעיל רחפנים, אלא אם ניתן לכך אישור מראש ובכתב של לב ים. הפרת סעיף זה תיחשב הפרה יסודית ותאפשר ללב ים להפסיק את האירוע באופן מיידי וללא החזר כספי.'),
      jsonb_build_object('id', 'k10', 'title', 'רעש, מוזיקה והתנהלות באירוע',
        'text', 'השימוש במוזיקה ו/או ציוד הגברה יתבצע בעוצמה סבירה ובהתאם לחוק, לרבות חוקי עזר עירוניים והנחיות לב ים. הלקוח מתחייב שלא להביא ו/או להפעיל במתחם, ללא אישור מראש ובכתב של לב ים, ציוד הגברה בעוצמה חריגה, רמקולים מקצועיים ו/או שירותי DJ/הפקה מקצועיים. מבלי לגרוע מהוראות הסכם זה, לב ים רשאית בכל עת, לפי שיקול דעתה ובמידת הצורך, להורות על הפסקת מוזיקה/הנמכת עוצמה/ניתוק ציוד ו/או כל פעולה סבירה אחרת לצורך שמירה על הסדר והבטיחות, והדבר לא ייחשב כהפרת התחייבויותיה. אי-ציות לדרישת לב ים בעניין רעש ייחשב הפרה יסודית.'),
      jsonb_build_object('id', 'k11', 'title', 'ניקיון, סדר ופינוי פסולת',
        'text', 'הלקוח מתחייב להשיב את המתחם בסיום האירוע כשהוא נקי, מסודר וללא פסולת, לרבות שיירי אוכל, בקבוקים, כלים, בדלי סיגריות וכיוצ״ב. במקרה של אי-פינוי פסולת או השארת לכלוך חריג – יחויב הלקוח בדמי ניקיון חריג בסכום הקבוע בעיקרי ההסכם, וזאת בנוסף לכל חיוב בגין נזק אם נגרם. לב ים רשאית לקזז חיובים אלה מהפיקדון (ככל שנגבה) ו/או לחייב את אמצעי התשלום של הלקוח בהתאם להסכמה שניתנה בעת ההזמנה.'),
      jsonb_build_object('id', 'k12', 'title', 'פיקדון ונזקים',
        'text', 'הלקוח אחראי לכל נזק שייגרם במהלך האירוע, לרבות לציוד, לתשתיות, לריהוט, לצמחייה ולכל רכוש המצוי במתחם או בסביבתו הקרובה. פיקדון (ככל שנגבה) ותנאי החזרתו מפורטים בעיקרי ההסכם. ככל שיתגלו נזקים, לב ים תהיה רשאית לקזז את עלות התיקון מהפיקדון, ואם עלות התיקון גבוהה מסכום הפיקדון – הלקוח ישלים את ההפרש בתוך 7 ימים ממסירת דרישה.'),
      jsonb_build_object('id', 'k13', 'title', 'ספקים חיצוניים',
        'text', 'ככל שהלקוח מבקש להכניס למתחם ספקים חיצוניים (לרבות קייטרינג, צילום, מפעילים, שירותי הגברה/תאורה וכיו״ב) – הדבר יתאפשר רק בתיאום מראש ובכתב עם לב ים. הלקוח יישא באחריות מלאה להתנהלותם של הספקים ולכל נזק שייגרם על ידם.'),
      jsonb_build_object('id', 'k14', 'title', 'שיפוי בגין נזק לצדדים שלישיים',
        'text', 'הלקוח מתחייב לשפות ולפצות את לב ים, מיד עם דרישתה הראשונה, בגין כל נזק, הפסד, הוצאה, דרישה או תביעה של צד שלישי (לרבות אורחים, ספקים, דייגים או כל גורם אחר), אשר נובעים ממעשה או מחדל של הלקוח ו/או מי מאורחיו ו/או מי מטעמו במהלך האירוע. הלקוח מצהיר ומתחייב כי הוא אחראי באופן מלא לכל פעולה ו/או מחדל של אורחיו ו/או ספקיו ו/או מי מטעמו, והם ייחשבו לעניין הסכם זה כאילו נעשו על ידו. אין באמור כדי לגרוע מכל זכות אחרת העומדת ללב ים לפי הסכם זה ו/או לפי דין.'),
      jsonb_build_object('id', 'k15', 'title', 'צילום ותיעוד האירוע',
        'text', 'הלקוח מאשר כי לב ים ו/או מי מטעמה רשאית לצלם ולתעד במהלך האירוע (צילום סטילס ו/או וידאו), לרבות את המתחם, האווירה, והמשתתפים, והכול בהתאם לדין. הלקוח נותן ללב ים אישור בלתי חוזר לעשות שימוש בצילומים לצרכי פרסום, שיווק וקידום עסקי של לב ים, לרבות באתר אינטרנט, רשתות חברתיות, חומרי פרסום והצגת תיק עבודות, ללא תמורה ללקוח. ככל שהלקוח מבקש שלא ייעשה שימוש בצילומים הכוללים צילום תקריב של אורחים מזוהים, עליו להודיע ללב ים בכתב מראש, ולב ים תפעל במידת האפשר לכבד בקשה זו.'),
      jsonb_build_object('id', 'k16', 'title', 'ביטול ודחייה',
        'text', 'ביטול עסקה יתבצע בהתאם לדין ובכפוף להוראות תקנות הגנת הצרכן, ככל שהן חלות על ההתקשרות. דמי הביטול והתנאים לשינוי המועד הם לפי מדיניות הביטול שבהצעה המצורפת להסכם זה (נספח א׳). במקרה של תנאי מזג אוויר קיצוניים ו/או הנחיות ביטחוניות ו/או נסיבות שאינן בשליטת לב ים, רשאית לב ים לדחות את האירוע, ובמידת האפשר יתואם מועד חלופי – ללא התחייבות מצד לב ים לזמינות.'),
      jsonb_build_object('id', 'k17', 'title', 'הפסקת האירוע',
        'text', 'לב ים רשאית להפסיק את האירוע באופן מיידי במקרה של הפרה יסודית, לרבות (אך לא רק): אלכוהול, אלימות/ריב, פגיעה בדייגים/ברכוש, חריגה משמעותית ממספר המשתתפים, רעש חריג, אי-ציות להנחיות בטיחות. לב ים רשאית להתנות את המשך קיום האירוע בכך שהאירוע מתנהל באופן סביר, שקט ובטוח, ובהתאם להנחיותיה בזמן אמת. במקרה של הפסקת האירוע, הלקוח לא יהיה זכאי להחזר כספי, ולב ים תהיה רשאית לדרוש פינוי מיידי של המתחם.'),
      jsonb_build_object('id', 'k18', 'title', 'שונות',
        'text', 'הסכם זה מהווה את מלוא ההסכמות בין הצדדים, וכל שינוי בו ייעשה בכתב בלבד. אי-אכיפת זכות כלשהי לא תיחשב כוויתור עליה. לב ים אינה אחראית לאובדן, גניבה או נזק לרכוש אישי של הלקוח ו/או אורחיו ו/או ספקיו במהלך האירוע ובסביבת המתחם. סמכות השיפוט הבלעדית לכל מחלוקת תהא לבית המשפט המוסמך במחוז חיפה.')
    ),
    'facts', jsonb_build_array(
      jsonb_build_object('key', 'guestsCap', 'label', 'תקרת משתתפים', 'value', '30', 'note', 'אלא אם אושר אחרת מראש ובכתב'),
      jsonb_build_object('key', 'deposit', 'label', 'פיקדון (אם נגבה)', 'value', '', 'note', 'אופציונלי'),
      jsonb_build_object('key', 'depositReturn', 'label', 'מועד החזר פיקדון', 'value', '7 ימים', 'note', 'בכפוף לבדיקה שאין נזק'),
      jsonb_build_object('key', 'cleaningFee', 'label', 'דמי ניקיון חריג', 'value', '', 'note', ''),
      jsonb_build_object('key', 'gracePeriod', 'label', 'זמן חסד לפינוי', 'value', '30 דקות', 'note', ''),
      jsonb_build_object('key', 'lateFee', 'label', 'דמי איחור בפינוי', 'value', '', 'note', 'לכל חצי שעה או חלק ממנה')
    ))
where id and contract_template = '{}'::jsonb;

-- One cancellation rule, the quote's (ADR 0096): a template seeded before that decision still states
-- one of its own. Only that sentence, as it was seeded; a wording the owner changed stays.
update quotes.settings
set contract_template = replace(contract_template::text,
      'ביטול בתוך פחות מ-7 ימי עבודה ממועד האירוע יחייב את הלקוח בדמי ביטול בשיעור 50% מסכום ההזמנה.',
      'דמי הביטול והתנאים לשינוי המועד הם לפי מדיניות הביטול שבהצעה המצורפת להסכם זה (נספח א׳).')::jsonb
where id and contract_template::text like '%ביטול בתוך פחות מ-7 ימי עבודה ממועד האירוע יחייב את הלקוח בדמי ביטול בשיעור 50% מסכום ההזמנה.%';

-- ---------------------------------------------------------------------
--  3) What a contract takes from its quote
-- ---------------------------------------------------------------------
-- The lines of "עיקרי ההסכם" the quote fills, in the contract's language
-- (Hebrew). A detail the quote does not hold gets no line.
create or replace function quotes.contract_quote_facts(q quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select coalesce(jsonb_agg(jsonb_build_object('key', key, 'label', label, 'value', btrim(value), 'note', '', 'src', 'quote')
                            order by ord) filter (where coalesce(btrim(value), '') <> ''), '[]'::jsonb)
  from (select coalesce(q.final_price, q.subtotal) as amount) a,
  lateral (values
      (1, 'customer',  'שם הלקוח',       q.customer_name),
      (2, 'phone',     'טלפון',           q.phone),
      (3, 'email',     'דוא״ל',           q.email),
      (4, 'eventDate', 'תאריך האירוע',    to_char(q.event_date, 'DD/MM/YYYY')),
      (5, 'hours',     'שעות האירוע',     q.hours),
      (6, 'eventType', 'סוג האירוע',      q.event_type),
      (7, 'guests',    'מספר משתתפים',    q.guests),
      (8, 'price',     'התמורה',
          case when a.amount > 0 then
            to_char(a.amount, case when a.amount = trunc(a.amount) then 'FM999,999,999,990' else 'FM999,999,999,990.00' end)
            || ' ₪ ' || case when quotes.truthy(q.content -> 'tweaks' -> 'showVat', true)
                             then '(כולל מע״מ)' else '(לא כולל מע״מ)' end
          end),
      (9, 'paymentTerms', 'תנאי תשלום',
          case when a.amount > 0 then
            case when q.deposit_pct > 0 then 'מקדמה ' || trim_scale(q.deposit_pct)::text || '% בהזמנה, היתרה ביום האירוע'
                 when q.deposit_pct = 0 then 'התשלום המלא ביום האירוע'
                 else 'מקדמה בהזמנה, היתרה ביום האירוע' end
          end)
  ) as v(ord, key, label, value)
$$;

-- The quote as it stood: what its printed sheet is drawn from.
create or replace function quotes.contract_appendix(q quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'quote_number', q.quote_number, 'issue_date', q.issue_date,
    'customer_name', q.customer_name, 'contact_person', q.contact_person,
    'phone', q.phone, 'email', q.email,
    'event_type', q.event_type, 'event_date', q.event_date, 'hours', q.hours, 'guests', q.guests,
    'content', q.content,
    'subtotal', q.subtotal, 'discount_pct', q.discount_pct, 'final_price', q.final_price,
    'vat_rate', q.vat_rate, 'deposit_pct', q.deposit_pct)
$$;

-- The template's lines as a contract takes them, from the template or from a contract that has them
-- (there beside the quote's own, which are left out). The guest limit is never under the guests the
-- quote is for (ADR 0096): the two stand side by side in what the customer signs.
create or replace function quotes.contract_template_facts(p_facts jsonb, p_guests text)
returns jsonb language sql immutable
set search_path = pg_catalog
as $$
  select coalesce(jsonb_agg(f || '{"src": "template"}'::jsonb
           || case when f ->> 'key' = 'guestsCap'
                    and case when btrim(f ->> 'value') ~ '^[0-9]{1,6}$' and btrim(p_guests) ~ '^[0-9]{1,6}$'
                             then btrim(p_guests)::integer > btrim(f ->> 'value')::integer else false end
                   then jsonb_build_object('value', btrim(p_guests)) else '{}'::jsonb end
           order by ord), '[]'::jsonb)
  from jsonb_array_elements(p_facts) with ordinality as e(f, ord)
  where coalesce(f ->> 'src', 'template') = 'template'
$$;

-- What a contract takes from its quote: the quote as it is stored. 67 redefines
-- this — a published quote's contract takes the version both sides approved.
create or replace function quotes.contract_basis(q quotes.quotes)
returns quotes.quotes language sql stable
set search_path = pg_catalog
as $$
  select q
$$;

-- ---------------------------------------------------------------------
--  4) Generating, and the owner's edit of one contract. Both are definer
--     functions that check the caller's permission themselves and take
--     nothing on trust but the ids: the text comes from the settings row
--     and the quote row.
-- ---------------------------------------------------------------------
-- A contract as refreshing it from its quote would leave it: its clauses and the
-- lines the template set stay as they are (the owner may have edited them); what
-- the quote fills — its lines and the appendix — is taken again from the basis.
create or replace function quotes.refreshed_content(p_content jsonb, b quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select p_content || jsonb_build_object(
    'customer', b.customer_name,
    'facts', quotes.contract_quote_facts(b) || quotes.contract_template_facts(p_content -> 'facts', b.guests),
    'appendix', quotes.contract_appendix(b))
$$;

-- p_mode:
--   'create'  — a contract for a quote that has none; a quote that has one is
--               refused (a screen that had not seen it must not overwrite it).
--   'rebuild' — the template's text again, in place of this contract's.
--   'refresh' — only what the quote fills (refreshed_content).
-- A contract that was already sent returns to draft either way: what was sent
-- is no longer what it says. The building itself checks no permission: the
-- owner's door below does, and so does whatever else calls it (67: the moment
-- both sides agreed).
create or replace function quotes.build_contract(p_quote uuid, p_mode text)
returns quotes.contracts language plpgsql
set search_path = pg_catalog, quotes
as $$
declare
  q     quotes.quotes;
  b     quotes.quotes;
  c     quotes.contracts;
  t     jsonb;
  made  jsonb;
begin
  if p_mode is null or p_mode not in ('create', 'rebuild', 'refresh') then
    raise exception 'אופן בנייה לא מוכר / طريقة إنشاء غير معروفة: %', p_mode;
  end if;
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  select * into c from quotes.contracts where quote_id = p_quote for update;
  if c.status = 'signed' then
    raise exception 'הסכם זה כבר נחתם — לא ניתן לשנות אותו. / هذه الاتفاقية موقّعة ولا يمكن تغييرها.';
  end if;
  if p_mode = 'create' and c.id is not null then
    raise exception 'להצעה הזו כבר יש הסכם — פתחו אותו / لهذا العرض اتفاقية — افتحوها';
  end if;
  if p_mode <> 'create' and c.id is null then
    raise exception 'להצעה הזו אין הסכם עדיין / لا توجد لهذا العرض اتفاقية بعد';
  end if;
  b := quotes.contract_basis(q);

  if p_mode = 'refresh' then
    if c.content ->> 'v' is distinct from '2' then
      raise exception 'ההסכם הזה נכתב בתבנית הקודמת — הפיקו אותו מחדש / هذه الاتفاقية مكتوبة بالقالب السابق — أنشئوها من جديد';
    end if;
    made := quotes.refreshed_content(c.content, b);
  else
    select s.contract_template into t from quotes.settings s where s.id;
    if t is null or t = '{}'::jsonb then
      raise exception 'תבנית ההסכם ריקה — מלאו אותה בהגדרות / قالب الاتفاقية فارغ — املؤوه في الإعدادات';
    end if;
    made := jsonb_build_object(
      'v', 2,
      'company', t -> 'company', 'customer', b.customer_name,
      'signer', t -> 'signer', 'declaration', t -> 'declaration',
      'clauses', t -> 'clauses',
      'facts', quotes.contract_quote_facts(b) || quotes.contract_template_facts(t -> 'facts', b.guests),
      'appendix', quotes.contract_appendix(b));
  end if;

  if c.id is null then
    insert into quotes.contracts (quote_id, content) values (p_quote, made) returning * into c;
  else
    update quotes.contracts
    set content = made, status = 'draft', sent_date = null, generated_date = current_date
    where id = c.id
    returning * into c;
  end if;
  return c;
end
$$;

-- The owner's door. Building reads the whole quote, so it needs quotes.view as
-- well: the appendix is the quote's details and prices.
drop function if exists quotes.generate_contract(uuid, boolean);
create or replace function quotes.generate_contract(p_quote uuid, p_mode text default 'create')
returns quotes.contracts language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  perform core.require('quotes.contracts');
  perform core.require('quotes.view');
  return quotes.build_contract(p_quote, p_mode);
end
$$;

-- p_facts: [{ "key", "value", "note" }] for lines the template set; a key the
-- contract does not hold, or one the quote fills, is refused. It returns the
-- whole contract, appendix included, so it needs quotes.view as well.
create or replace function quotes.save_contract_text(p_contract uuid, p_clauses jsonb, p_facts jsonb)
returns quotes.contracts language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  c     quotes.contracts;
  edits jsonb;
  facts jsonb;
begin
  perform core.require('quotes.contracts');
  perform core.require('quotes.view');
  select * into c from quotes.contracts where id = p_contract for update;
  if not found then
    raise exception 'ההסכם לא נמצא / لم يُعثر على الاتفاقية';
  end if;
  if c.status = 'signed' then
    raise exception 'הסכם זה כבר נחתם — לא ניתן לשנות אותו. / هذه الاتفاقية موقّعة ولا يمكن تغييرها.';
  end if;
  if c.content ->> 'v' is distinct from '2' then
    raise exception 'ההסכם הזה נכתב בתבנית הקודמת — הפיקו אותו מחדש / هذه الاتفاقية مكتوبة بالقالب السابق — أنشئوها من جديد';
  end if;
  perform quotes.assert_clauses(p_clauses);
  if jsonb_typeof(p_facts) is distinct from 'array' or jsonb_array_length(p_facts) > 30 then
    raise exception 'בעיקרי ההסכם עד 30 שורות / في أهم بنود الاتفاقية حتى 30 سطرًا';
  end if;

  if exists (select 1 from jsonb_array_elements(p_facts) p
             where jsonb_typeof(p) is distinct from 'object' or (p - 'key' - 'value' - 'note') <> '{}'::jsonb
                or jsonb_typeof(p -> 'key') is distinct from 'string' or not quotes.fact_text_ok(p)
                or not exists (select 1 from jsonb_array_elements(c.content -> 'facts') f
                               where f ->> 'key' = p ->> 'key' and f ->> 'src' = 'template')) then
    raise exception 'אפשר לשנות רק ערך והערה (עד 300 תווים) של שורה שהתבנית קבעה / يمكن تغيير القيمة والملاحظة فقط (حتى 300 حرف) لسطر حدّده القالب';
  end if;
  -- one edit per key (a key sent twice: the last one)
  edits := coalesce((select jsonb_object_agg(p ->> 'key', p) from jsonb_array_elements(p_facts) p), '{}'::jsonb);
  facts := coalesce((select jsonb_agg(case when f ->> 'src' = 'template' and edits ? (f ->> 'key')
                                           then f || jsonb_build_object('value', edits -> (f ->> 'key') -> 'value',
                                                                        'note', edits -> (f ->> 'key') -> 'note')
                                           else f end order by ord)
                     from jsonb_array_elements(c.content -> 'facts') with ordinality as e(f, ord)), '[]'::jsonb);

  update quotes.contracts
  set content = content || jsonb_build_object('clauses', p_clauses, 'facts', facts),
      status = 'draft', sent_date = null
  where id = c.id
  returning * into c;
  return c;
end
$$;

-- ---------------------------------------------------------------------
--  5) Grants — born revoked (revoke-before-grant, 30_quotes.sql). The two
--     doors are for a signed-in user and check 'quotes.contracts' inside;
--     everything else is called by them or by the trigger alone.
-- ---------------------------------------------------------------------
revoke all on function quotes.is_text(jsonb, integer, integer) from public, anon, authenticated;
revoke all on function quotes.contract_quote_keys() from public, anon, authenticated;
revoke all on function quotes.fact_text_ok(jsonb) from public, anon, authenticated;
revoke all on function quotes.assert_clauses(jsonb) from public, anon, authenticated;
revoke all on function quotes.assert_template_facts(jsonb) from public, anon, authenticated;
revoke all on function quotes.assert_contract_template(jsonb) from public, anon, authenticated;
revoke all on function quotes.check_contract_template() from public, anon, authenticated;
revoke all on function quotes.contract_quote_facts(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.contract_appendix(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.contract_template_facts(jsonb, text) from public, anon, authenticated;
revoke all on function quotes.contract_basis(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.refreshed_content(jsonb, quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.build_contract(uuid, text) from public, anon, authenticated;

revoke all on function quotes.generate_contract(uuid, text) from public, anon, authenticated;
grant execute on function quotes.generate_contract(uuid, text) to authenticated;
revoke all on function quotes.save_contract_text(uuid, jsonb, jsonb) from public, anon, authenticated;
grant execute on function quotes.save_contract_text(uuid, jsonb, jsonb) to authenticated;

-- ---------------------------------------------------------------------
--  6) Reading a contract needs quotes.view (ARCHITECTURE §2: contract content
--     is read at quotes.view). 30_quotes.sql gave quotes.contracts one FOR ALL
--     policy, and a FOR ALL policy grants SELECT too: a role with contracts
--     but not view read every contract, and from this file on a contract
--     holds its quote whole — the appendix. The write policy is split into
--     insert / update / delete, so reading is the select policy's alone.
--     (Re-running 30_quotes.sql would bring the FOR ALL policy back; run this
--     file after it, as the file order does.)
-- ---------------------------------------------------------------------
drop policy if exists "quotes_contracts_write"  on quotes.contracts;
drop policy if exists "quotes_contracts_insert" on quotes.contracts;
drop policy if exists "quotes_contracts_update" on quotes.contracts;
drop policy if exists "quotes_contracts_delete" on quotes.contracts;
create policy "quotes_contracts_insert" on quotes.contracts for insert to authenticated
  with check ((select core.has_permission('quotes.contracts')));
create policy "quotes_contracts_update" on quotes.contracts for update to authenticated
  using ((select core.has_permission('quotes.contracts')))
  with check ((select core.has_permission('quotes.contracts')));
create policy "quotes_contracts_delete" on quotes.contracts for delete to authenticated
  using ((select core.has_permission('quotes.contracts')));
