# Kesraa KPI / Performance Evaluation System

تطبيق ويب يعتمد على الـ roles لإدارة دورة تقييم الأداء الربع سنوي (quarterly) في كسرة: تقييم الـ KPIs، workflow للموافقة على عدة مستويات، تحليل بمساعدة AI، رؤية (visibility) محددة حسب كل قسم (department-scoped)، وسجل تدقيق (audit trail) لكل تغيير يحصل.

> الاسم بالعربي (كما هو مسجل في [`metadata.json`](metadata.json)): **نظام تقييم الأداء المؤسسي**

## جدول المحتويات

- [إيه هو المشروع ده](#إيه-هو-المشروع-ده)
- [أهم المزايا (Key features)](#أهم-المزايا-key-features)
- [مين بيستخدمه](#مين-بيستخدمه)
- [التقنيات المستخدمة (Technology stack)](#التقنيات-المستخدمة-technology-stack)
- [البنية المعمارية (Architecture)](#البنية-المعمارية-architecture)
- [هيكل الـ Repository](#هيكل-الـ-repository)
- [البدء (Getting started)](#البدء-getting-started)
- [متغيرات البيئة (Environment variables)](#متغيرات-البيئة-environment-variables)
- [إعداد Database و Supabase](#إعداد-database-و-supabase)
- [الاختبارات (Testing)](#الاختبارات-testing)
- [النشر (Deployment)](#النشر-deployment)
- [ملاحظات الأمان والخصوصية](#ملاحظات-الأمان-والخصوصية)
- [القيود الحالية (Known limitations)](#القيود-الحالية-known-limitations)
- [المساهمة (Contributing)](#المساهمة-contributing)
- [الترخيص (License)](#الترخيص-license)

## إيه هو المشروع ده

كسرة وكالة تسويق (marketing agency) عندها أكتر من department للتنفيذ (media buying، SEO، social media، account management، creative، AI & automation) بالإضافة لقسم sales/tele-sales. النظام ده بيحل محل طريقة التقييم القديمة اللي كانت تعتمد على spreadsheets، وبيبقى مصدر واحد موثوق لـ:

- تعريف KPIs خاصة بكل department أو على مستوى الشركة كلها، مع أوزان (weights) لكل واحد،
- تنفيذ تقييم ربع سنوي (quarterly) لكل موظف مقابل الـ KPIs دي،
- تمرير كل تقييم عبر workflow بالشكل: draft → review → approval، مع توجيهه لـ reviewer الصح حسب role وdepartment الموظف،
- إعطاء كل role بالظبط الصلاحيات (visibility and actions) اللي المفروض تكون عنده، مش أكتر ولا أقل،
- الاحتفاظ بـ audit log ثابت (immutable) لأي تغيير في الحسابات أو التقييمات.

## أهم المزايا (Key features)

- **تقييمات مبنية على KPIs** — كل KPI إما يكون من نوع `RUBRIC` (بيتقيّم بشكل بشري (human) مقابل مستويات وصفية/qualitative bands) أو من نوع `METRIC` (بيتحسب تلقائيًا من رقم مسجّل مقابل target، زي KPI خاص بالـ Sales بيتقاس بالـ SAR، أو عدد (count)، أو نسبة مئوية (percentage)، أو ثواني).
- **Scoring مرتبط بالمستوى (Level-aware)** — أوزان وتوقعات الـ KPI بتتغير حسب مستوى الموظف (Junior / Mid / Senior / Team Leader)، وأدوار الـ Sales/TeleSales ليها نظام أوزان (weighting) مستقل بدل الـ rescale العام الخاص بالـ Team Leader.
- **Workflow موافقة متعدد المستويات** — `DRAFT → UNDER_REVIEW → APPROVED`، مع قواعد خاصة بكل department لإعادة الفتح (reopening) أو إعادة التوجيه (reassignment) بحيث التقييم يرجع دايمًا لـ reviewer الصح.
- **صلاحيات محددة حسب الـ department** — الـ Team Leader بيدير ويقيّم أعضاء قسمه (department) بس، وصلاحية الـ administrator ممكن كمان تتحدد (scoped) لـ departments معينة (زي admin مسؤول عن Sales بس) بدل ما تكون على مستوى النظام كله.
- **تحليل بمساعدة AI** — لوحة AI insights اختيارية (باستخدام Google Gemini) بتلخص نقاط القوة والضعف عند الموظف، وتقترح خطة عمل (action plan) بناءً على بيانات التقييم.
- **إدارة الموظفين (Employee management)** — فيه Supabase Edge Function واحدة بس هي المكان الوحيد اللي ممكن منه إنشاء أو تعديل بيانات موظف، وده بيضمن تطبيق قواعد الـ role، وconcurrency تفاؤلية (optimistic concurrency) (عشان لو اتنين admins بيعدّلوا نفس الموظف في نفس الوقت محدش يمسح تعديل التاني من غير ما يعرف)، وتسجيل كل تعديل في الـ audit log.
- **إعداد الحساب عن طريق Invite** — الموظف الجديد بياخد رابط invite/recovery من Supabase Auth بدل ما يتدّيله password مباشر.
- **Audit log** — أي إجراء حساس يخص الحسابات أو التقييمات بيتسجل مع تحديد مين عمله وإمتى، وده ظاهر للـ roles اللي ليها صلاحية الاطلاع على الـ audit log.
- **استيراد/تصدير CSV** للتعامل مع بيانات الموظفين بالجملة من قبل الـ administrators.

## مين بيستخدمه

الوصول (Access) بيعتمد على الـ role؛ كل role بيدّي مجموعة ثابتة من الصلاحيات (manage settings، manage employees، evaluate، approve، publish، view executive dashboard، view audit logs، view KPI weights)، وبعض الـ roles صلاحيتها الإدارية ممكن كمان تتحدد (scoped) على departments معينة.

| Role | الغرض العام |
|---|---|
| `ADMIN` | وصول كامل على كل الـ departments. |
| `HR` | نفس مجموعة صلاحيات `ADMIN` (إدارة الموظفين والتقييمات). |
| `CEO` | إشراف على الشركة كلها: executive dashboard، audit log، الإعدادات (settings)، ونشر (publishing) دورة التقييم، بغض النظر عن أي تحديد (scoping) على مستوى department يخص صلاحية التقييم اليومية. |
| `HEAD_TECHNICAL` | بيدير ويقيّم الـ departments التقنية/التنفيذية (technical/delivery)، وله نفس الرؤية الاستثنائية الخاصة بالـ CEO على مستوى الشركة (settings، audit log، dashboard، KPI weights، publishing). |
| `TEAM_LEADER` | بيدير ويقيّم موظفي قسمه (department) بس. ومينفعش أبدًا يشوف أو يعدّل تقييمه هو الشخصي — ده دايمًا مسؤولية الإدارة (management) هي اللي تكتبه. |
| `EMPLOYEE` | بيشوف تقييمه الشخصي بس. وده بيشمل أي مسمى وظيفي (job title) مش عبارة عن permission tier منفصل (يعني مثلًا "AI Engineer" هو مسمى وظيفي لقسم AI & Automation، مش قيمة من قيم `system_role`). |

الـ departments الموجودة حاليًا في النظام: Account Management، Media Buying، SEO & Web Development، Social Media & Content، Creative، AI & Automation، Managerial، وSales (TeleSales/Sales Agents وTeam Leaders بتوعهم).

## التقنيات المستخدمة (Technology stack)

| الطبقة (Layer) | الاختيار |
|---|---|
| Frontend | React 19, TypeScript, Vite 6, React Router 7 |
| Styling | Tailwind CSS 4 |
| Charts | Recharts |
| Backend / data | Supabase (Postgres, Auth, Row Level Security, Edge Functions) |
| AI | Google Gemini (`@google/genai`) لميزة الـ insights/analysis الاختيارية |
| CI/CD | GitHub Actions → FTP deploy على Hostinger |

## البنية المعمارية (Architecture)

```mermaid
flowchart LR
    Browser["React SPA\n(Vite build)"]
    Auth["Supabase Auth\n(sessions, invite/recovery links)"]
    DB[("Postgres\n(RLS-protected tables)")]
    EdgeEM["Edge Function:\nemployee-management"]
    EdgeInv["Edge Function:\ninvite-employee"]
    Gemini["Google Gemini API\n(AI insights, optional)"]

    Browser -- "sign in / sign up" --> Auth
    Browser -- "read own profile,\nread evaluations (RLS-scoped)" --> DB
    Browser -- "create/update employee,\nenable/disable account" --> EdgeEM
    Browser -- "invite / resend setup link" --> EdgeInv
    EdgeEM -- "service-role mutation\n+ audit log entry" --> DB
    EdgeInv -- "create Auth user,\nsend invite/recovery email" --> Auth
    Browser -. "optional: generate\nperformance insights" .-> Gemini
```

قرارات التصميم الأساسية:

- **المتصفح (browser) مالوش أي صلاحية كتابة دائمة (standing write access) على جدول `employees`.** أي عملية create/update/account-enable/employment-change بتعدي من خلال Edge Function اسمها `employee-management`، واللي بتشتغل بصلاحية `service_role`، وبتعيد التحقق من صلاحية الطالب (caller) من جهة السيرفر، وبتكتب صف (row) في audit log في نفس الـ transaction الخاصة بالتعديل. فحوصات الـ role في الـ frontend دي بس لتحسين تجربة الاستخدام (UX convenience)، مش الحد الأمني (security boundary) الفعلي.
- **صلاحية الـ administrator بيتحكم فيها identity provider.** هل المستخدم الحالي عنده صلاحية administrator ولا لأ، ده بيتقرأ من Supabase Auth عن طريق `app_metadata.additional_permissions`، مش من قيمة ممكن المتصفح يبعتها ولا من `localStorage`. وصلاحية الـ administrator ممكن كمان تتحدد على departments معينة عن طريق `app_metadata`، بدل ما تكون دايمًا على مستوى النظام كله.
- **الـ Row Level Security هي اللي بتطبّق الحماية على جانب القراءة (read-side enforcement).** بيانات بروفايل المستخدم نفسه بتتجاب عن طريق policy خاصة بـ RLS بتطابق `auth.uid() = auth_user_id` — يعني الـ query نفسه مفيهوش أي فلتر ممكن الـ client يتلاعب فيه.
- **الـ frontend والـ database بيتم نشرهم (deploy) بشكل منفصل.** GitHub Actions بتبني وتنشر الـ frontend الثابت (static) بس؛ migrations الخاصة بـ Supabase ونشر الـ Edge Functions بيتم يدويًا (manually) (شوف [النشر (Deployment)](#النشر-deployment)).

## هيكل الـ Repository

```
.
├── src/
│   ├── auth/              # منطق الصلاحيات/الـ capabilities (خريطة role → capability)
│   ├── components/        # الواجهات والـ modals (dashboards، نماذج التقييم، شاشات الإدارة)
│   ├── config/            # بيانات أولية ثابتة (departments، تعريفات KPI الافتراضية)
│   ├── context/           # React context providers (حالة auth/session)
│   ├── lib/                # إعداد Supabase client
│   ├── locales/            # نصوص الواجهة (التسميات العربية للـ roles إلخ)
│   ├── services/           # منطق العمل الأساسي: محركات الحساب، خدمة AI، الـ audit، استيراد/تصدير CSV
│   ├── types/               # أنواع TypeScript المشتركة (domain types)
│   └── utils/                # دوال مساعدة (زي توحيد أسماء العرض الخاصة بالـ department/role)
├── supabase/
│   ├── functions/
│   │   ├── employee-management/   # المسار الوحيد اللي ممكن منه إنشاء/تعديل الموظفين
│   │   └── invite-employee/       # بيبعت روابط invite/recovery من Supabase Auth
│   ├── migrations/                 # SQL migrations (شوف الملاحظة تحت — مش بتتطبق تلقائيًا)
│   └── verification/                # سكريبتات SQL للقراءة فقط، لفحص حالة الـ production يدويًا
├── docs/                               # ملاحظات هندسية داعمة
├── .github/workflows/deploy.yml          # CI/CD خاص بالـ frontend فقط، نحو Hostinger
├── CLAUDE.md                              # ملاحظات تشغيل داخلية خاصة بجلسات العمل بمساعدة AI على هذا الـ repo
└── index.html, vite.config.ts, tsconfig.json
```

> فيه ملفين قديمين (legacy)، `firebase-blueprint.json` و`firestore.rules`، وملف معطّل (disabled stub) اسمه `src/config/firebase.ts`، باقيين من الهيكل الأصلي للمشروع. مفيش أي حاجة في `src/` بتعمل import لـ Firebase؛ كل التخزين بيعدي عن طريق Supabase. الملفات دي ممكن يتجاهلها المستخدم (أو تتشال في تنظيف مستقبلي) — شوف [القيود الحالية (Known limitations)](#القيود-الحالية-known-limitations).

## البدء (Getting started)

**المتطلبات (Prerequisites):** Node.js (نسخة بتوافق متطلبات Vite 6 — Node 20 LTS مؤكد إنه بيشتغل، وده اللي بيُستخدم في CI) وnpm. فيه كمان ملف `bun.lock` موجود، لكن package manager الموثّق والمتأكد منه عبر CI هو npm.

```bash
# 1. تثبيت الـ dependencies
npm install

# 2. نسخ ملف البيئة النموذجي وتعبئته بقيم حقيقية (شوف تحت)
cp .env.example .env

# 3. تشغيل dev server
npm run dev
```

سكريبتات تانية (من `package.json`):

| الأمر | الغرض |
|---|---|
| `npm run dev` | تشغيل Vite dev server |
| `npm run build` | بناء نسخة production بدون type-check (`vite build`) |
| `npm run lint` | فحص أنواع المشروع (type-check) (`tsc --noEmit`) — شغّل الأمر ده قبل أي commit |
| `npm run preview` | معاينة نسخة production محليًا |
| `npm run clean` | حذف مخرجات البناء `dist/` |

## متغيرات البيئة (Environment variables)

التطبيق بيقرأ القيم دي وقت الـ build/run عن طريق `import.meta.env`. **ممنوع تمامًا رفع ملف `.env` حقيقي على الـ repo** — الملف اللي المفروض يكون موجود في الـ repository هو `.env.example` بس (بقيم placeholder)، وملف `.gitignore` أصلاً بيستثني `.env` و`.env.*`.

| المتغير | مطلوب لـ | مثال |
|---|---|---|
| `VITE_SUPABASE_URL` | Supabase client (الـ auth وقراءة الـ database) | `https://YOUR_PROJECT_REF.supabase.co` |
| `VITE_SUPABASE_ANON_KEY` | Supabase client (مفتاح anon/public — آمن للاستخدام في المتصفح، **مش** service-role key) | `YOUR_SUPABASE_ANON_KEY` |
| `VITE_GEMINI_API_KEY` | ميزة AI insights الاختيارية | `YOUR_GEMINI_API_KEY` |

> **ملاحظة:** ملف `.env.example` الحالي في الـ repo بيسرد `VITE_GEMINI_API_KEY` بس. متغيري Supabase فوق مطلوبين فعليًا في `src/lib/supabase.ts` وموجودين فعلاً كـ GitHub Actions secrets في `.github/workflows/deploy.yml` — هما بس ناقصين من ملف المثال. يُفضَّل إضافتهم هناك عشان أي clone جديد يفشل بسرعة برسالة واضحة "missing env var" بدل تحذير صامت (`console.warn`).

نسخة الـ production بتوفّر المتغيرات دي كـ GitHub Actions repository secrets (`VITE_SUPABASE_URL`، `VITE_SUPABASE_ANON_KEY`، `VITE_GEMINI_API_KEY`، بالإضافة لبيانات اعتماد FTP المستخدمة فقط في خطوة الـ deploy) — مش كقيم مكتوبة في الـ repo نفسه.

## إعداد Database و Supabase

المشروع ده بيستخدم Supabase للـ Postgres، والـ Auth، وEdge Functions اتنين.

1. أنشئ مشروع Supabase، وحدد `VITE_SUPABASE_URL` / `VITE_SUPABASE_ANON_KEY` من إعدادات الـ API بتاعته.
2. طبّق SQL migrations الموجودة تحت `supabase/migrations/` **بترتيب اسم الملف (filename order)**، عن طريق Supabase SQL Editor (أو Supabase CLI). راجع كل ملف قبل تشغيله — بعضها مكتوب بحيث يكون آمن لو اتشغّل أكتر من مرة (idempotent guards)، وعلى الأقل ملف واحد (`202611140001_seed_dept_sales.sql`) موثّق فيه بوضوح إنه لازم يتشغّل *بعد* ما الـ frontend feature بتاعته يتنشر.
3. انشر الـ Edge Functions الاتنين:
   ```bash
   npx supabase functions deploy employee-management --project-ref YOUR_PROJECT_REF
   npx supabase functions deploy invite-employee --project-ref YOUR_PROJECT_REF
   ```
4. اضبط redirect URL الخاص بـ Supabase Auth المستخدم في `invite-employee` بحيث يشاور على مسار `/auth/setup-password` في نسخة الـ deployment بتاعتك.
5. استخدم السكريبتات في `supabase/verification/` للفحص (read-only) لحالة الـ database الفعلية (زي اتساق الـ role/constraint) قبل وبعد تطبيق أي migration.

**الـ migrations مش بتتطبق تلقائيًا.** GitHub Actions (`deploy.yml`) بس بيبني وينشر حزمة الـ frontend — ملوش أي بيانات اعتماد (credentials) لـ Supabase وأبدًا مش بيشغّل SQL. كل migration لازم تتراجع وتتشغّل يدويًا على مشروع Supabase المستهدف.

## الاختبارات (Testing)

مفيش automated test suite حاليًا (مفيش test runner متظبط في `package.json`) وقت كتابة الملف ده. بدل كده المشروع بيتأكد من صحته عن طريق:

- `npm run lint` (`tsc --noEmit`) — type-checking كـ gate للتأكد من الصحة،
- `npm run build` — للتأكد إن production bundle بيتبني بنجاح،
- السكريبتات للقراءة فقط في `supabase/verification/` — للتأكد من حالة الـ database الفعلية بعد أي migration،
- كام سكريبت مستقل في جذر الـ repo (`test-ai.js`، `test-supabase.mjs`) بيبدو إنهم فحوصات اتصال (connectivity checks) يدوية غير رسمية، مش suite حقيقي.

إضافة test runner حقيقي (unit/integration) مذكورة تحت [القيود الحالية (Known limitations)](#القيود-الحالية-known-limitations).

## النشر (Deployment)

```mermaid
flowchart LR
    Dev["Push to main"] --> GA["GitHub Actions\n(deploy.yml)"]
    GA --> Build["npm ci && npm run build"]
    Build --> FTP["FTP-Deploy-Action\nuploads dist/"]
    FTP --> Host["Hostinger\n(static hosting)"]
```

- أي push لفرع `main` بيشغّل `.github/workflows/deploy.yml`، واللي بيبني الـ frontend وينشر (FTP) مجلد `dist/` على Hostinger.
- الـ workflow بيتعامل مع الـ **frontend بس**. Migrations الخاصة بالـ database ونشر الـ Edge Functions دي خطوة منفصلة ويدوية (شوف [إعداد Database و Supabase](#إعداد-database-و-supabase)) — يعني merge لأي PR لوحده مش بيغيّر حاجة في الـ database.
- الـ repository secrets المطلوبة للـ workflow: `VITE_GEMINI_API_KEY`، `VITE_SUPABASE_URL`، `VITE_SUPABASE_ANON_KEY`، `FTP_SERVER`، `FTP_USERNAME`، `FTP_PASSWORD`، `FTP_TARGET_DIR`.

## ملاحظات الأمان والخصوصية

- ملف `.gitignore` بيستثني فعلاً `.env` و`.env.*` (بينما بيسمح بـ `.env.example`)، يعني ملفات البيئة المحلية مش متسجلة في الـ commits.
- مفتاح Supabase **anon** هو مفتاح عام (public) محمي بالـ RLS وآمن إنه يوصل للمتصفح — وهو مش service-role key. الـ service-role key بيُستخدم بس جوه بيئة السيرفر الخاصة بالـ Edge Functions ولازم أبدًا ميترفعش في كود الـ frontend ولا يتسجل في الـ repo.
- صلاحية الـ administrator بتتقرأ من Supabase Auth `app_metadata`، مش من أي حالة (state) قابلة للتحكم من الـ client، وكل تعديل على الموظفين بيتم التحقق منه من جديد من جهة السيرفر في Edge Function اسمها `employee-management` بدل ما يتصدّق عليه من المتصفح مباشرة.
- السكريبتات المستقلة والملاحظات الداخلية الموجودة في جذر الـ repo أو docs لازم تتراجع بشكل دوري للتأكد إنها خالية من أي بيانات اعتماد حقيقية أو بيانات شخصية قبل ما الـ repository يتشارك على نطاق أوسع.

## القيود الحالية (Known limitations)

- مفيش automated test suite متظبط لسه.
- ملف `.env.example` ناقص منه متغيرين Supabase اللي التطبيق فعليًا محتاجهم (شوف [متغيرات البيئة (Environment variables)](#متغيرات-البيئة-environment-variables)).
- `firebase-blueprint.json`، و`firestore.rules`، و`src/config/firebase.ts` دول كود/config ميت (dead code) باقي من الهيكل الأصلي للمشروع؛ Firebase مش مستخدم في أي مكان من البنية الحالية.
- Migrations الخاصة بالـ database ونشر الـ Edge Functions خطوات يدوية؛ ومفيش حاليًا أي خطوة في CI بتتأكد إن الـ migration اتطبقت فعليًا على مشروع Supabase المستهدف.

## المساهمة (Contributing)

- شغّل `npm run lint` و`npm run build` قبل ما تفتح pull request؛ لازم الاتنين ينجحوا.
- حافظ على التعديلات محدودة النطاق (scoped) — الكودبيز ده بيفضّل diffs صغيرة وقابلة للمراجعة، خصوصًا حوالين authentication وauthorization وmigrations.
- أي تعديل بيلمس `supabase/migrations/` لازم يتضمن كامل كود الـ SQL في وصف الـ pull request، لأن عملية الـ merge نفسها مش بتطبّقه (شوف [النشر (Deployment)](#النشر-deployment)).
- تجنب إضافة أي أسرار (secrets) أو بيانات اعتماد جديدة في ملفات الكود؛ استخدم environment variables وrepository secrets بدل من كده.

## الترخيص (License)

مفيش ملف license موجود حاليًا في الـ repository. لحد ما يتضاف واحد، كل الحقوق محفوظة افتراضيًا (all rights reserved) — راجع مع صاحب الـ repository قبل إعادة استخدام الكود ده.
