# القرارات المعمارية

ملخص ما اعتُمد في المواصفة النهائية، وما قررناه للنسخة الأولى، وما بقي مفتوحاً.

## النسخ

| النسخة | النطاق |
|---|---|
| 1 | الوكيل فقط، مخبز واحد، بدون سحابة. صفوف المخبز والوكيل تُنشأ محلياً عند التفعيل |
| 2 | خادم بسيط للتفعيل والمزامنة اليدوية (إرسال اليوم، تحديث) |
| 3 | تطبيق المالك: عدة مخابز، وكلاء، استبدال، قفل الأيام، تقارير |

المخطط يدعم النسخ الثلاث من الآن (جداول `bakeries` و`agents` و`agent_bakery`، وأعمدة `synced` و`device_id`)، فلا ترحيل مؤلم لاحقاً.

## القرارات الحاكمة

1. كاتب واحد لكل جدول، فلا تعارض كتابة يحتاج حلاً معقداً.
2. لا حذف فعلي. الإلغاء بـ `cancelled_at`.
3. دفعة يومية يدوية: الوكيل «إرسال اليوم»، والمالك «تحديث» و«قفل اليوم». لا WebSocket ولا مزامنة فورية.
4. لا إنترنت بعد التفعيل. المزامنة اختيارية عند توفر الشبكة.
5. عزل كامل بين المخابز.

## الصيغ وأين تُنفَّذ

| الصيغة (المواصفة) | الكود | القاعدة |
|---|---|---|
| §4.1 الإنتاج والمفروض والمتوسط | `summarizeProduction` | `v_day_totals` |
| §4.2 الشباك والتوزيع | `computeDayAccount`، `DistributorLine` | `v_distribution_lines` |
| §4.3 المصروفات (عامة / شخصية) | يُجمع من `expenses.scope` | `expenses` |
| §4.4 المخزون | `kneadedFlourKg`، `stockClosing` | `v_stock_closing` |
| §4.5 البنكجي والوكيل والتوريد | `computeBankajiAccount`، `computeDayAccount` | `day_accounts`، `remittances` |
| §5 منع تكرار دين الموزعين | مرحَّل داخل `agentCarryOut` فقط | `v_distributor_balances` (للمتابعة) |
| §6 القفل والرفض يتغلب | | triggers في `schema.sql` |

## قرارات معتمدة للنسخة الأولى

1. **التفعيل بلا إنترنت (معتمد):** المواصفة النهائية تفترض إنترنت مرة واحدة للتحقق من الرمز عبر الخادم، لكن السحابة غير متوفرة الآن. فالرمز **موقّع** بمفتاح خاص عند المصمم (Ed25519) ومرتبط بكود الجهاز، والتطبيق يحمل المفتاح العام فقط. فلا يعمل الرمز على جهاز آخر حتى لو شُورك. المفتاح الخاص لا يدخل المستودع. التفاصيل في [`ACTIVATION.md`](ACTIVATION.md).
2. **معرّف التطبيق (معتمد، مؤقت):** `com.abdoshams.makhbazak`. يُحسم قبل أول نشر في المتجر لأنه لا يتغير بعده.
3. **أول تشغيل (معتمد):** بدل شاشة «تسجيل الدخول» (تحتاج خادماً) يُطلب اسم المخبز واسم الوكيل (والهاتف اختيارياً) ثم إنشاء رمز PIN من 4 أرقام. بداية الوكيل في المخبز تُضبط على أول الشهر الحالي ليُتاح إدخال أيام سابقة من الشهر.
4. **قفل اليوم (معتمد):** في النسخة 1 يقفل الوكيل يومه على جهازه بعد «حفظ حساب اليوم»، ثم يصير القفل بيد المالك في النسخة 3.
5. **فتح يوم مقفل (معتمد، معدَّل):** لا يُفتح بإدخال PIN الطرفين على الهاتف نفسه. يحتاج موافقة المالك والوكيل **كلٌّ من جهازه**. لذلك **لا فتح لأي يوم مقفل في النسخة 1**، وطلب التعديل يُسجَّل «معلّقاً» (`edit_requests`) وينتظر وصول السحابة.
6. **لا زر «تخطي التفعيل» (معتمد، 0.11.0):** حُذف نهائياً من كل النسخ. لا يُفتح التطبيق إلا برمز موقّع صالح لكود الجهاز.

## قرارات مقترحة للنسخة الأولى (تحتاج تأكيدك)

1. **تشفير قاعدة البيانات (SQLCipher):** يُضاف بعد أول بناء ناجح، بمفتاح في Keystore.
2. **الخط:** Cairo يُضمَّن كملف داخل `assets/` لأن التطبيق يعمل بدون إنترنت.

## ترتيب البناء

1. (هذه المرحلة) مخطط قاعدة البيانات + المعادلات + الاختبارات + CI.
2. طبقة البيانات: فتح القاعدة وتنفيذ المخطط (`sqflite`)، ومستودعات الإنتاج والتوزيع والمصروفات والمخزون والتوريدات.
   - **منجز:** فتح القاعدة، الجهاز والتفعيل المحلي، الإعدادات، الأيام والقطعيات، والتحقق من رمز التفعيل بـ Dart.
   - **لاحقاً:** مستودعات المخزون والتوريدات وحساب اليوم.
3. الشاشات بترتيب الاستخدام (التفعيل وبيانات المخبز وPIN والإعدادات والإنتاج اليومي/القطعيات **والشباك والتوزيع والمصروفات** منجزة): المخزون ← الحسابات ← الأيام السابقة.
   - شاشة القطعيات: `ProductionController` يدير اليوم المعروض وطابور كتابة واحداً (كتابة سريعة متتابعة لا تتداخل)، والشاشة لا تحسب ولا تكتب SQL. الحفظ تلقائي مع كل تعديل، واليوم المقفل للقراءة فقط (والقاعدة نفسها ترفض الكتابة عليه)، ولا يُفتح يوم قبل بداية الوكيل ولا بعد اليوم.
   - شاشة الشباك والتوزيع: `DistributionController` بالنمط نفسه (طابور واحد، يوم مقفل للقراءة فقط، تاريخ بين بداية الوكيل واليوم). الحساب كله من `lib/core/accounting.dart` (`computeWindowAccount` و`totalDistribution`) والكتابة عبر `DayRepository.updatePrices` و`DistributionRepository`. الموزعون على مستوى المخبز (لا حذف: الاسم قابل للتعديل فقط)، ويظهر كلهم في اليوم المفتوح بصفر، أما اليوم المقفل فلا يظهر فيه إلا من سُجّل له شيء.
   - شاشة المصروفات: `ExpensesController` بالنمط نفسه. البنود ثابتة (`kind = fixed`) أو متحركة (`variable`) وكلاهما مصروف عام يُخصم من إيراد الشباك، أو شخصية للوكيل (`scope = agent_personal`) لا تدخل حساب اليوم ويُجمع إجماليها لكل أيام الشهر (`monthlyPersonal`). المجاميع من `summarizeExpenses` في `lib/core/accounting.dart`. الثوابت تُنسخ من `expense_templates` إلى كل يوم جديد داخل معاملة `DayRepository.getOrCreate`، وما يُغيَّر في اليوم الحالي من بند ثابت (إضافة أو تعديل أو حذف) ينتقل إلى قالبه (يُطابَق بالاسم)، أما في يوم سابق فيخص ذلك اليوم وحده. الإضافة والتعديل والحذف من نافذة واحدة، والحذف بخطوتين.
   - اختبارات الواجهة تستعمل مستودعات بديلة في الذاكرة (`test/support/fakes.dart`) فتجري كلها في الزمن المزيَّف بلا قاعدة بيانات؛ والقاعدة الحقيقية (ffi) تُختبر في `test/data/` وفي اختبارات المتحكمات (`*_controller_test.dart`). السبب: خلط قاعدة فعلية (دخل/خرج حقيقي) مع زمن الاختبار المزيَّف أفشل اختبارات 0.3.0.
   - التشخيص: في نسخ التجربة (debug) تعرض شاشة البداية رقم النسخة والمرحلة الجارية من التحميل (`lib/app/diagnostics.dart`)، وأي مرحلة تتجاوز 20 ثانية تُظهر شاشة خطأ باسمها بدل البقاء على شاشة البداية.
4. قفل اليوم وطلب التعديل وسجل التدقيق.
5. اختبارات على أجهزة حقيقية وبدون إنترنت، ثم إصدار أول APK موقّع.

## الشريط السفلي والأقسام

- `lib/features/home/app_shell.dart`: `AppShell` يعرض أقسام `ShellTab` بشريط سفلي. القسم يُبنى عند أول فتح فقط ثم يبقى حياً (`IndexedStack`). متحكمات الأقسام اليومية تنفّذ `DayScreenController` (`lib/features/common/day_screen_controller.dart`): `date` و`load` و`refresh` (تحديث صامت بلا شاشة تحميل). عند التبديل يأخذ القسم الجديد تاريخ القسم السابق، وإن رجعت لقسم أُعيد تحميله لتاريخ مشترك أو حُدّث صامتاً.
- ألوان الأقسام: `AccentColors` و`SectionAccent` (InheritedWidget) و`sectionTheme` في `lib/features/common/day_widgets.dart`. الشاشات تقرأ لونها بـ `SectionAccent.of(context)` (الافتراضي أخضر الإنتاج، فتعمل وحدها في الاختبارات).
- قائمة ⋮ (الإعدادات وقفل التطبيق) من `ShellActions` و`ShellMenuButton`، وتختفي إن لم يوجد الشريط.
- `HomeScreen` يربط الأقسام بالمتحكمات والمستودعات. ترتيب الأقسام: الإنتاج، التوزيع، المصروفات، الحساب، المخزون (المخزون الأخير). قسم الحساب: `AccountsScreen` (حساب البنكجي، حساب الوكيل، حفظ حساب اليوم).

## عجنة 25 كجم والإنتاج

العجنة الإضافية صف في `kneading_batches` (حجم 25) تكتبه شاشة المخزون. قطعيتها تُخزَّن في `sack_entries` برقم الخانة `extraBatchSeq = 101` (فوق حد الجوالات 100 فلا تختلط بها)، ولا تُحسب إلا إن كانت العجنة فعالة (`DayRepository.hasExtraBatch`). الحساب في `summarizeProduction`. **ملاحظة:** المشهد `v_day_totals` في المخطط لا يعرف هذه الخانة (يعدّها جوالاً)، فيُعدَّل عند بناء شاشات المالك.

## أيقونة التطبيق

مجلد `android/` يُولَّد في CI فقط. لذلك الأيقونة وشاشة الإقلاع الأصلية في `tools/android_res/` (بهيكل `res`)، وخطوة في `android.yml` تنسخها بعد التوليد وتضبط اسم التطبيق. لتغيير الشعار: عدّل هندسته في `lib/features/splash/brand_logo.dart` و`tools/make_icons.py` ثم شغّل `python3 tools/make_icons.py`.

## قاعدة اختبارات الواجهة

اختبارات الشاشات (`testWidgets`) تستعمل بدائل الذاكرة في `test/support/fakes.dart`، ولا تفتح قاعدة بيانات حقيقية. السبب: المتحكم الذي يُنشأ خارج الزمن المزيَّف (داخل `runAsync`) تُجدول استدعاءاته المتأخرة خارج `pump`، فلا تظهر النتائج في الشاشة، وفشل اختبار واحد يترك قاعدة الذاكرة مفتوحة فتتساقط بعده بقية الاختبارات. القاعدة الحقيقية تُختبر في `test/data/` واختبارات المتحكمات.

## ملاحظات الإصدار 0.7.0

- العجنات تُكتب من `ProductionController` (عبر `StockRepository.setBatchCount`)، و`StockController` يقرؤها فقط. `StockRepository.ensureDay` ترجع الأصناف المرحَّلة من أمس (`carried`) فتُعرض للقراءة فقط.
- قسم الحساب: `AccountsController` يقرأ الإنتاج والموزعين والمصروفات ويمرّرها إلى `computeBankajiAccount`، ويكتب التوريدة عبر `RemittanceRepository` (جدول `remittances`، توريدة واحدة لكل يوم وصاحب، بلا UPSERT).

## ملاحظات الإصدار 0.8.0

- `AccountRepository` (`lib/data/account_repository.dart`): `latestBefore(date)` يرجع آخر لقطة `day_accounts` قبل التاريخ (المرحَّل على الوكيل)، و`closeDay` يكتب اللقطة ثم يقفل اليوم في عملية واحدة (اللقطة أولاً لأن trigger يمنع إضافة لقطة ليوم مقفل). يرفض قفل يوم قبله يوم مفتوح (`firstOpenBefore`). `DayRepository.daysBetween` يعطي الأيام المفتوحة بين آخر لقطة واليوم المعروض.
- `AccountsController`: يحسب اليوم كاملاً من `computeDayAccount` (بما فيه `agentPersonalExpenses`) عبر `_figures`، والمرحَّل من أمس `_carryIn` = مرحَّل آخر لقطة ثم سلسلة الأيام المفتوحة بعدها حياً. التوريدة بالدور (`saveRemittance(role)`)، و`closeDay()` و`closeWarnings` (تنبيهات لا تمنع القفل).
- معادلة الوكيل صارت: `agentRequired = bankajiRequired + distributionTotal + agentCarryIn − agentPersonalExpenses`، والمرحَّل `agentCarryOut = agentRequired − agentRemitted` (قد يكون سالباً).
- `test/support/fakes.dart`: `FakeAccounts` (لقطات وقفل في الذاكرة، يقفل اليوم في `FakeDays`) و`FakeDays.daysBetween/lockDay`.

## ملاحظات الإصدار 0.9.0

- **أجور العمال:** أعمدة `kneader_rate/baker_rate/tawalji_rate` في `days` (لقطة من الإعدادات عند فتح اليوم كالأسعار)، ومفاتيح الإعدادات `kneader_rate/baker_rate/tawalji_rate`. المعادلة في `lib/core/accounting.dart`: `workersPayPerBatch` = `kneadersPerBatch(2) × العجان + الفران + الطاولجي`، و`computeWorkersPay(batches, ...)`، و`summarizeExpenses(..., workersPay)` يضيفه إلى الثابت (`ExpenseTotals.workers`). عدد العجنات من `DayRepository.batchCount` (مجموع `kneading_batches` غير الملغاة). `DayRepository.updateWorkerRates` يكتب اليوم، و`ExpensesController.updateWorkerRates` يكتب الإعدادات أيضاً إن كان اليوم هو اليوم الحالي. `AccountsController._figures` يحسب الأجور نفسها فتدخل المصروفات العامة وحساب البنكجي.
- **صورة الإشعار:** `RemittanceRepository.save(..., receiptImagePath)` (القيد في المخطط يقبل المرجع أو الصورة أصلاً). الالتقاط والنسخ في `lib/features/accounts/receipt_photos.dart` خلف واجهة `ReceiptPhotos` (`DeviceReceiptPhotos` للجهاز و`FakeReceiptPhotos` في الاختبارات)، فلا تلمس الشاشة `image_picker` مباشرة في الاختبارات.
- **الإعدادات ← الإنتاج:** `AppShellState.selectTab(int)` (علني) وتفتح `HomeScreen` الإعدادات بـ `push<bool>` وتنتقل إلى الإنتاج إن رجعت `true`.
- **شاشة الإقلاع الأصلية:** الصور (`splash_icon`, `splash_center`, `splash_from`) تولّدها `tools/make_icons.py` بجانب الأيقونة وتُنسخ بخطوة `android.yml` نفسها (لا تغيير في `android.yml`). أبعادها (dp) في ثوابت `make_icons.py` ومطابقة لـ`SplashScreen` في Flutter.
- **التفعيل من المتصفح:** `tools/activation_generator.html` صفحة واحدة بلا مكتبات (Ed25519 وSHA-512 وBase32 بـ BigInt) تولّد زوج المفاتيح وتصدر رموز `MKZ1` وتفحصها ذاتياً. اختبارها `tools/verify_activation_web.js` (يقارن بالبايت مع `cryptography` ومع `tools/activation.py` ومتجه RFC 8032).

## ملاحظات الإصدار 0.10.0

- **الأيام السابقة:** `HistoryRepository` (`lib/data/history_repository.dart`) يقرأ `day_accounts` مع `days` (`months()` و`closedDays(month)` الأحدث أولاً، بلا الملغى) ويكتب صفاً واحداً فقط في `edit_requests` (`requestEdit`: بحالة `pending` و`requested_by = 'agent'`، يرفض السبب الفارغ واليوم غير الموجود وغير المقفل والطلب المعلّق المكرر). لا يكتب في الأيام ولا في لقطاتها. `HistoryController` (`lib/features/history/`) بنمط المتحكمات الأخرى (طابور واحد، `error`، `notice`) وتنقّل بين الأشهر، و`HistoryPanel` يُعرض كتبويب ثالث داخل `AccountsScreen` (مُمرَّر اختيارياً `history:` فبدونه لا يظهر التبويب). يُحمَّل عند أول فتح للتبويب ويُحدَّث بصمت عند كل فتح.
- **حساب الشهر:** `summarizeMonth(List<DayFigures>)` في `lib/core/accounting.dart`: مجاميع الأيام المقفلة، والمرحَّل الافتتاحي من أول يوم والختامي من آخر يوم (الأيام تُمرَّر بالتاريخ تصاعدياً). المتطابقة: `agentDue − agentRemitted = agentCarryOut` (مختبَرة).
- **تسميات:** `arabicMonthLabel` و`arabicDayMonthLabel` و`arabicWeekdayLabel` و`daysCountLabel` في `lib/core/labels_ar.dart`.
- **الاختبارات:** `test/data/history_test.dart` (قاعدة حقيقية)، `test/history_controller_test.dart`، `test/history_screen_test.dart`، ومجموعة «حساب الشهر» في `test/accounting_test.dart`، و`FakeHistory` في `test/support/fakes.dart`.
- **التفعيل:** المفتاح العام وُضع في `lib/core/activation_config.dart` (`isActivationConfigured` صار true)، ويحرسه `test/activation_config_test.dart`.

## ملاحظات الإصدار 0.12.0

قرار المستخدم (2026-12-04 و2026-12-05): التطبيق **مجاني حتى 2026-12-31 بلا رمز**، ثم **اشتراك شهري** برمز تفعيل له تاريخ انتهاء، وعند الانتهاء **يُمنع الإدخال وتبقى القراءة والتصدير** لينقل المستخدم بياناته دون ضرر، وتظهر معلومات التواصل (واتساب وبريد وقناة تلجرام).

- **الترخيص:** `lib/core/license.dart` (`evaluateLicense` دالة صرفة، و`LicenseKeeper` للتخزين وحارس الساعة). التفاصيل في `docs/ACTIVATION.md`. رمز التفعيل صار بحقل خامس «آخر يوم صالح» (`ActivationInfo.validUntil`).
- **الإنفاذ على مستويين:** واجهة (`ReadOnlyHome` لا تبني شاشات الإدخال، و`HistoryPanel(readOnly)` يخفي أزرار طلب التعديل) وقاعدة (`PRAGMA query_only` عبر `_applyWriteGate`). `AppRoot` يبدّل بينهما عند تغيّر `controller.readOnly` ويعيد الحساب عند الاستئناف وكل 10 دقائق.
- **الاشتراك:** `SubscriptionPanel` (حالة + إرسال الكود للمطور + لصق الرمز + التصدير) تُستعمل في شاشة التفعيل لجهاز جديد، وشاشة القراءة فقط، و«القائمة ⋮ ← الاشتراك». `LicenseBanner` شريط فوق التنقل السفلي.
- **التصدير (للنقل لاحقاً):** `ExportRepository` ← `makhbazak-backup-*.json` (كل الجداول عدا `device` و`sync_*`، بمعرّفاتها كما هي، مع `identity` و`counts`) و`makhbazak-days-*.csv` (أيام مقفلة، UTF-8 + BOM). العقد في `docs/EXPORT_FORMAT.md` ليقرأه مستورد نسخة المالك والسحابة. المشاركة عبر `share_plus` (حزمة جديدة) خلف واجهة `DataSharer`.
- **القائمة ⋮:** صارت: الإعدادات (تختفي في القراءة فقط) · الاشتراك · تصدير البيانات · التواصل مع المطور · الخصوصية · قفل التطبيق.
- **التواصل:** أضيفت قناة تلجرام `https://t.me/makhbzak`.
- **الخصوصية:** `privacyPolicyVersion = 2` (قسم «الاشتراك والترخيص» وتنبيه النسخ الاحتياطي)، فيُطلب قبولها من جديد.
- **المولّد:** `tools/activation_generator.html` يختار مدة الاشتراك (30 يوماً افتراضياً) أو تاريخاً محدداً، و`tools/activation.py sign` يتطلب `--days` أو `--until`.

## ملاحظات الإصدار 0.11.0

- **لا تخطي للتفعيل:** حُذف الزر وما يتبعه من `AppController`؛ مرحلة `needsActivation` لا تخرج إلا برمز صالح (اختبار يحرس ذلك).
- **الموافقة على الخصوصية:** مرحلة أولى جديدة `AppStage.needsConsent` قبل التفعيل. القيمة `<رقم النسخة>|<وقت UTC>` تُحفظ في `SecretStore` تحت `privacy_consent` (لا في قاعدة البيانات لأنها تُطلب قبل وجود أي صف للجهاز) — `lib/core/privacy.dart`. رفع `privacyPolicyVersion` يعيد طلب الموافقة. النص في `lib/features/privacy/privacy_text.dart` والشاشة `PrivacyScreen` لها وضعان: موافقة (أوافق/لا أوافق) وقراءة من القائمة ⋮. نص عام يُراجَع مع مختص قانوني قبل النشر العام، وما يقوله عن «لا إرسال بيانات ولا إعلانات ولا تتبع» صحيح لهذه النسخة فقط ويجب تحديثه (ورفع الرقم) قبل أي مزامنة أو إعلانات.
- **التواصل مع المطور:** `ContactScreen` تفتح واتساب (`https://wa.me/249993985323`) والبريد (`mailto:`) عبر واجهة `ExternalLinks` (`DeviceExternalLinks` = `url_launcher` بوضع `externalApplication`، بلا `canLaunchUrl` فلا يلزم تعديل manifest). إن تعذر الفتح يُنسخ الرقم أو العنوان للحافظة. الحزمة الجديدة `url_launcher`.
- **القائمة ⋮:** `ShellActions` صارت تحمل `onContact` و`onPrivacy` بجانب الإعدادات والقفل (`AppShell` ← `HomeScreen`).
- **الخميرة:** مفتاح الإعداد `yeast_per_batch` (1 أو 0.75؛ وإن غاب فيتبع حجم العجنة: 37.5 ← 0.75، وغيره ← 1). المستخدم = عدد العجنات × المقدار (مشتق، يُحدَّث في `ensureDay` وعند كل تعديل للعجنات) في `lib/core/accounting.dart`. العمود الجديد `stock_daily.counted` (المتبقي الفعلي، قد يكون null): الافتتاحي لليوم التالي = `COALESCE(counted, المتبقي المحسوب)`، والنقص (المحسوب − الفعلي) يُظهر «العجانين عشقو ب X باكو» والزيادة ملاحظة هادئة.
- **ترقية المخطط إلى v2:** `schemaVersion = 2` و`upgradeSchema` في `lib/data/app_database.dart` تضيف `stock_daily.counted` للقواعد القديمة (v1) دون فقد بيانات، ويحرسها `test/data/database_test.dart` و`tools/verify_schema.py`.
- **الكاميرا:** حُذف خيار الكاميرا من صورة إشعار التحويل (`ReceiptPhotos.pick()` من المعرض فقط).
- **إضافة موزع:** حقل الاسم يظهر فوراً (`DistributionController.addDistributor([name])`).
- **الإعدادات:** «عجين إلا ربع 37.5 كجم» و«عجين كامل 50 كجم»، وقسم «الخميرة في العجنة الواحدة».
