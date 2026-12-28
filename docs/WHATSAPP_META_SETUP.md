# إرسال الطلبيات للمصنع عبر WhatsApp Cloud API

## كيف بشتغل
1. التطبيق ما فيه حالة "مؤكَّد"، فالتأكيد = الطلب يتحوّل إلى **قيد التطريز** ويتزامن مع Firestore.
2. `onOrderConfirmed` بتحط الطلب بطابور Cloud Tasks، و`sendFactoryOrder` بتبعت القالب (لغاية 5 محاولات مع تأخير متزايد، ورسالة ورا رسالة).
3. `whatsappWebhook` بتستقبل حالة الرسالة (`sent` / `delivered` / `read` / `failed`).
4. `resendFactoryOrder` لإعادة إرسال طلب فشل (للمدير فقط).

رقم الطلبية بالرسالة أول 8 خانات من `sync_id`. التطبيق ما تغيّر، والتوكن ما بيوصله.

### وين بتنحفظ النتيجة (بدون migration)
`shops/{shopId}/factory_notifications/{sync_id}`:
`factory_notified`، `factory_notified_at`، `factory_notify_attempts`، `factory_notify_last_error`، `factory_notify_failed`، `wa_message_id`، `wa_status`.

ما انحطت على مستند الطلب نفسه لأن `firestore.rules` بترفض أي حقل زيادة وكانت مزامنة الطلب رح تخرب. المجموعة بتتكوّن لحالها، والقواعد الحالية مانعة التطبيق من الوصول إلها، وما بلزمها فهرس يدوي.

## 1) المتغيرات
انسخ `functions/.env.example` إلى `functions/.env`:

| المتغير | القيمة |
|---|---|
| `WA_PHONE_NUMBER_ID` | من WhatsApp > API Setup |
| `WA_WABA_ID` | معرّف حساب واتساب للأعمال (لسكربت القالب) |
| `FACTORY_PHONE` | رقم المصنع بصيغة دولية |
| `WA_TEMPLATE_NAME` | الافتراضي `new_order_factory` |
| `WA_TEMPLATE_LANG` | الافتراضي `ar` |
| `WA_API_VERSION` | الافتراضي `v23.0` |
| `WHATSAPP_DRY_RUN` | `true` = يسجّل الرسالة وما يبعت شي |
| `FACTORY_SHOP_ID` | رمز المتجر من إعدادات التطبيق (الافتراضي `hoodie_shop_main`) |
| `NOTIFY_REGION` | لازم يطابق موقع Firestore (الافتراضي `europe-west1`) |
| `TELEGRAM_BOT_TOKEN` / `TELEGRAM_CHAT_ID` | اختياري، للتنبيه عند الفشل |

الأسرار ما بتنحط بـ `.env` أبداً. للإنتاج (كل أمر بيسألك عن القيمة):
```powershell
firebase functions:secrets:set WA_TOKEN
```
```powershell
firebase functions:secrets:set WA_APP_SECRET
```
```powershell
firebase functions:secrets:set WA_VERIFY_TOKEN
```
```powershell
firebase functions:secrets:set ADMIN_API_KEY
```
- `WA_APP_SECRET`: من App settings > Basic في تطبيق `what-api`.
- `WA_VERIFY_TOKEN` و`ADMIN_API_KEY`: نص عشوائي طويل من اختيارك.

للسكربتات المحلية حط `WA_TOKEN` و`WA_APP_SECRET` و`WA_VERIFY_TOKEN` في `functions/.secret.local` (خارج git).

## 2) القالب
الأوامر من **جذر المشروع**:
```powershell
node --env-file=functions/.env --env-file=functions/.secret.local scripts/create-whatsapp-template.js
```
إذا فشل، أنشئه يدوياً من WhatsApp Manager > Message templates:
- الاسم `new_order_factory`، الفئة **Utility**، اللغة **Arabic** (`ar`)، المتغيرات Positional.
- نص الرسالة:
  ```
  طلبية جديدة رقم {{1}} من العميل {{2}}. التفاصيل: {{3}}. الإجمالي: {{4}} شيكل. يرجى التجهيز.
  ```
- أمثلة المتغيرات بالترتيب: `1024`، `أحمد`، `قميص×2 - بنطلون×1`، `150`.

استنى حالة **Approved** (ممكن تاخذ لغاية 24 ساعة). القالب المرسل للمراجعة ما بتقدر تعدّله وهو قيد المراجعة. إذا انرفض لأن المتغيرات كتير مقارنة بالنص (خطأ 2388293) طوّل النص الثابت في `TEMPLATE` واعمل قالب باسم جديد.
إذا Meta صنّفته Marketing، راجع النص: السعر بيختلف.

## 3) التجربة
**أولاً بدون إرسال:** حط `WHATSAPP_DRY_RUN=true` وشغّل:
```powershell
node --env-file=functions/.env scripts/send-test-template.js
```
**بعدها رسالة حقيقية وحدة:** خلّي `WHATSAPP_DRY_RUN` فاضي وشغّل:
```powershell
node --env-file=functions/.env --env-file=functions/.secret.local scripts/send-test-template.js
```
مع رقم Meta التجريبي لازم تضيف رقم المصنع بقائمة المستلمين في API Setup وتأكّده، وإلا بيطلع 131030.
"Accepted" معناها Meta استلمت الطلب، مش إن الرسالة وصلت.

## 4) النشر (أنت بتعمله)
- لازم خطة **Blaze**: نشر Cloud Functions والاتصال الخارجي (Meta) ما بيشتغلوا على Spark.
- تأكد من موقع Firestore: `eur3` ← `europe-west1`، `nam5` ← `us-central1`.

```powershell
npm --prefix functions install
```
```powershell
firebase deploy --only functions --project gen-lang-client-0331222558
```
إذا كنت ناشر دوال OpenWA من قبل، Firebase رح يسألك عن حذف `openwaWebhook`؛ وافق.
إذا ظهر `PERMISSION_DENIED` عند إضافة المهمة للطابور، أعطِ حساب `<project-number>-compute@developer.gserviceaccount.com` دوري **Cloud Tasks Enqueuer** و**Cloud Run Invoker**.

## 5) الـ Webhook
بعد النشر خذ رابط `whatsappWebhook`، وبتطبيق `what-api`: **WhatsApp > Configuration** (أو Use cases > Customize > Configuration):
- Callback URL = الرابط، Verify token = نفس `WA_VERIFY_TOKEN`.
- اشترك بحقل **messages**.

إذا التحقق نجح وما وصلت أحداث، تأكد إن التطبيق مشترك بحساب واتساب نفسه (من Graph API Explorer: `POST /<WA_WABA_ID>/subscribed_apps`).

### تجربة محلية
من جذر المشروع، شغّل المحاكي (بياخد الأسرار من `functions/.secret.local`):
```powershell
firebase emulators:start --only functions --project gen-lang-client-0331222558
```
رابط الدالة المحلي:
`http://127.0.0.1:5001/gen-lang-client-0331222558/europe-west1/whatsappWebhook`

حدث موقّع وهمي:
```powershell
node --env-file=functions/.secret.local scripts/simulate-webhook.js http://127.0.0.1:5001/gen-lang-client-0331222558/europe-west1/whatsappWebhook wamid.TEST delivered
```
لتخلّي Meta توصل للمحلي افتح نفق، وضيف مسار الدالة على رابط النفق:
```powershell
cloudflared tunnel --url http://127.0.0.1:5001
```
تنبيه: المحاكي هون بيشغّل الدوال بس، فتحديثات الحالة ممكن تكتب على Firestore **الحقيقي**. استعمل `wamid` وهمي (ما بيطابق أي طلب).

## 6) إعادة الإرسال
`orderId` = اسم المستند في `factory_notifications`:
```powershell
Invoke-RestMethod -Method Post -Uri '<resendFactoryOrder URL>' -Headers @{ 'X-Admin-Key' = '<ADMIN_API_KEY>' } -ContentType 'application/json' -Body '{"orderId":"<sync_id>"}'
```

## 7) الأخطاء
| الكود | المعنى | شو بصير / شو تعمل |
|---|---|---|
| 190 | توكن غلط أو منتهي | فشل فوري + تنبيه. حدّث `WA_TOKEN` وانشر |
| 132001 | القالب مش موجود بهاي اللغة أو مش Approved | فشل فوري. راجع الاسم واللغة |
| 132000 / 132012 | عدد أو صيغة المتغيرات غلط | فشل فوري. القالب ما بيطابق الكود |
| 132015 | القالب موقوف لضعف الجودة | فشل فوري. عدّل القالب |
| 131030 | المستلم مش بالقائمة (رقم تجريبي) | فشل فوري. أضفه في API Setup |
| 131042 | مشكلة دفع أو أهلية | إعادة محاولة. ضيف وسيلة دفع |
| 131047 | خارج نافذة 24 ساعة | ما بصير مع القوالب |
| 368 | الحساب مقيّد لمخالفة سياسة | فشل فوري. راجع Business Support |
| 429 / 130429 / 131056 | إرسال أسرع من المسموح | إعادة محاولة |
| 131000 / 131016 / 5xx / انقطاع شبكة | مشكلة مؤقتة | إعادة محاولة |

## حدود
- القوالب بدها وسيلة دفع على حساب واتساب، وكل رسالة Utility واصلة خارج نافذة 24 ساعة بتنحسب. فلسطين (+970) على الأغلب ضمن فئة "Other" بجدول الأسعار؛ تأكد من الجدول الرسمي.
- نافذة 24 ساعة بتنفتح لما المصنع يبعتلك. برّاها ما بينفع غير قالب Approved.
- الرقم التجريبي بيبعت بس للأرقام اللي أكّدتها يدوياً.
- الرسالة مرة وحدة للطلب: التعديل أو الإلغاء بعدها ما بينبعت. طلب بيقفز من "جديد" لـ"جاهز" ما بينبعت.
- إذا انقطع الاتصال بعد ما Meta استلمت وقبل ما يوصل الرد، ممكن تنبعت مرتين.
- التفاصيل الطويلة كتير بتنقص (أول شي روابط التصاميم) وبتنكتب علامة "تفاصيل ناقصة".
- قواعد Firestore الحالية بتسمح لأي مستخدم مجهول بيعرف رمز المتجر يكتب طلبات، يعني ممكن حدا يزوّر طلب وينبعت للمصنع (ويقرأ بيانات الزبائن). الأفضل تقييدها.
