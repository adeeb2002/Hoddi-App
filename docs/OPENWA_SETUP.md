# إرسال الطلبيات للمصنع على واتساب (OpenWA)

## كيف بشتغل
لما طلب يتحوّل إلى **قيد التطريز** ويتزامن مع Firestore:
1. الدالة `onOrderConfirmed` بتحط الطلب بطابور Cloud Tasks.
2. الدالة `sendFactoryOrder` بتبعت رسالة نصية للمصنع (رسالة ورا رسالة، ولغاية 5 محاولات).
3. النتيجة بتنحفظ في `shops/{shopId}/factory_notifications/{syncId}`:
   `factory_notified` و`factory_notified_at` و`factory_notify_attempts` و`factory_notify_last_error` و`openwa_message_id` و`factory_notify_failed`.

ما في migration لازم تشغّله: المجموعة بتتكوّن لحالها، وقواعد Firestore الحالية مانعة التطبيق من الوصول إلها.
(ما انحطت الحقول على الطلب نفسه لأن القواعد بترفض أي حقل زيادة، وكانت المزامنة رح تخرب.)

رقم الطلبية بالرسالة هو أول 8 خانات من `sync_id`، لأن رقم `#` اللي بالتطبيق محلي وبيختلف من جهاز لجهاز.

## 1) تشغيل OpenWA على ويندوز (Docker Desktop)
```powershell
git clone https://github.com/rmyndharis/OpenWA.git
cd OpenWA
docker compose -f docker-compose.dev.yml up -d
```
اللوحة والـ API على `http://localhost:2785`.

قراءة مفتاح الـ API (لا تبعته لحدا ولا تحطه بالكود):
```powershell
docker exec openwa-api cat /app/data/.api-key
```

## 2) إنشاء الجلسة ومسح QR (برقم +970 المخصص)
```powershell
$key = docker exec openwa-api cat /app/data/.api-key
$h = @{ 'X-API-Key' = $key }
$s = Invoke-RestMethod -Method Post -Uri http://localhost:2785/api/sessions -Headers $h -ContentType 'application/json' -Body '{"name":"factory"}'
$s.id
Invoke-RestMethod -Method Post -Uri "http://localhost:2785/api/sessions/$($s.id)/start" -Headers $h
```
افتح اللوحة `http://localhost:2785`، اعرض QR للجلسة، وامسحه من واتساب الرقم المخصص: **الأجهزة المرتبطة ← ربط جهاز**.
قيمة `$s.id` هي `OPENWA_SESSION_ID`.

خلّي المصنع يبعت رسالة للرقم المخصص أول مرة: هيك المحادثة ما بتنحسب "تواصل بارد" وبيقل خطر الحظر.

## 3) تجربة يدوية بطلب واحد
من نفس نافذة PowerShell (بدّل رقم المصنع، أرقام فقط):
```powershell
Invoke-RestMethod -Method Post -Uri "http://localhost:2785/api/sessions/$($s.id)/messages/send-text" -Headers $h -ContentType 'application/json' -Body '{"chatId":"970XXXXXXXXX@c.us","text":"test"}'
```
وصول `messageId` معناه إن البوابة **استلمت** الرسالة، مش إنها وصلت.

تجربة كود الإرسال نفسه بطلب وهمي (**بتبعت رسالة حقيقية**)، من مجلد `functions`:
```powershell
$env:OPENWA_URL='http://localhost:2785'; $env:OPENWA_API_KEY=$key; $env:OPENWA_SESSION_ID=$s.id; $env:FACTORY_PHONE='+970XXXXXXXXX'
node -e "require('./src/whatsappNotifier').sendOrderToFactory({sync_id:'test0001',customer_name:'تجربة',items:[{product_name:'هودي',size:'L',quantity:1}],total_price:1}).then(console.log)"
```

## 4) مهم قبل النشر
- **Cloud Functions ما بتقدر توصل لـ `localhost`.** لازم OpenWA يكون على الإنترنت بـ HTTPS (القسم 8) قبل ما يشتغل الإرسال التلقائي.
- لازم خطة **Blaze** (بطاقة دفع). على خطة Spark النشر بيفشل. استهلاك متجر صغير عادةً ضمن الحصة المجانية، وحط تنبيه ميزانية.
- `NOTIFY_REGION` لازم يطابق موقع قاعدة Firestore:
  ```powershell
  firebase firestore:databases:get "(default)" --project gen-lang-client-0331222558
  ```
  `eur3` ← `europe-west1` (الافتراضي) · `nam5` ← `us-central1` · غير هيك ← نفس اسم المنطقة.

## 5) متغيرات البيئة
انسخ `functions/.env.example` إلى `functions/.env` وعبّيه:

| المتغير | القيمة |
|---|---|
| `OPENWA_URL` | رابط HTTPS للبوابة |
| `OPENWA_SESSION_ID` | معرّف الجلسة |
| `FACTORY_PHONE` | رقم المصنع بصيغة دولية |
| `FACTORY_SHOP_ID` | رمز المتجر من إعدادات التطبيق (الافتراضي `hoodie_shop_main`) |
| `CURRENCY` | رمز العملة (الافتراضي `₪`؛ عملة التطبيق محفوظة على الجهاز فقط) |
| `NOTIFY_REGION` | اختياري |
| `TELEGRAM_BOT_TOKEN` / `TELEGRAM_CHAT_ID` | اختياري، للتنبيه عند الفشل |

الأسرار الثلاثة (ADMIN وWEBHOOK: نص عشوائي طويل، 32 خانة أو أكثر). الأمر بيسألك عن القيمة:
```powershell
firebase functions:secrets:set OPENWA_API_KEY
```
```powershell
firebase functions:secrets:set ADMIN_API_KEY
```
```powershell
firebase functions:secrets:set OPENWA_WEBHOOK_SECRET
```

## 6) النشر والتجربة من أولها لآخرها
```powershell
npm --prefix functions install
```
```powershell
firebase deploy --only functions --project gen-lang-client-0331222558
```
إذا ظهر بالسجل `PERMISSION_DENIED` عند إضافة المهمة للطابور، أعطِ حساب الخدمة الافتراضي (`<project-number>-compute@developer.gserviceaccount.com`) دوري **Cloud Tasks Enqueuer** و**Cloud Run Invoker** من IAM.

بعدين حوّل طلب تجريبي إلى **قيد التطريز** وشوف السجل:
```powershell
firebase functions:log --project gen-lang-client-0331222558
```

**إعادة إرسال طلب فشل** (للمدير فقط؛ `orderId` هو `sync_id` الكامل، اسم المستند في `factory_notifications`):
```powershell
Invoke-RestMethod -Method Post -Uri '<resendFactoryOrder URL>' -Headers @{ 'X-Admin-Key' = '<ADMIN_API_KEY>' } -ContentType 'application/json' -Body '{"orderId":"<sync_id>"}'
```

## 7) تنبيه انقطاع الجلسة (اختياري)
```powershell
Invoke-RestMethod -Method Post -Uri "<OPENWA_URL>/api/sessions/<sessionId>/webhooks" -Headers @{ 'X-API-Key' = '<key>' } -ContentType 'application/json' -Body '{"url":"<openwaWebhook URL>","events":["session.status"],"secret":"<OPENWA_WEBHOOK_SECRET>"}'
```
البوابة بتوقّع كل طلب بـ HMAC-SHA256 (ترويسة `X-OpenWA-Signature`) والدالة بترفض أي توقيع غلط.
التنبيه بينكتب بالسجل، وعلى تيليجرام إذا كان مضبوط.

## 8) النقل إلى VPS
- سيرفر شغّال 24/7، عليه Docker، ونفس خطوات القسم 1.
- اربط المنفذ على المحلي فقط (`127.0.0.1:2785:2785` في ملف compose) و**لا تفتح 2785 للإنترنت**.
- حط قدامه reverse proxy بـ HTTPS. مثال Caddy (`Caddyfile`):
  ```
  wa.example.com {
      reverse_proxy 127.0.0.1:2785
  }
  ```
- فعّل `SEND_PACING_ENABLED=true` في إعدادات OpenWA.
- حافظ على data volume (فيه جلسة واتساب والمفتاح): **لا تستعمل** `docker compose down -v`، وخذ منه نسخة احتياطية.
- لوحة التحكم رح تكون على الإنترنت: خلي المفتاح سري، والأفضل تقيّد الوصول إلها بـ IP أو كلمة سر إضافية.

## حدود ومخاطر
- OpenWA بوابة **غير رسمية**: واتساب ممكن يحظر الرقم. استعمل رقم مخصص، مش رقمك.
- إذا السيرفر طفى أو الجلسة انفصلت، الرسائل بتفشل بعد 5 محاولات ولازم إعادة إرسال.
- إذا انقطع الاتصال بعد ما البوابة استلمت الرسالة وقبل ما يوصل الرد، ممكن تنبعت مرتين.
- الرسالة بتنبعت مرة وحدة للطلب: تعديله بعدها **ما** بيبعت تحديث، وإلغاؤه ما بيبعت إشعار.
- طلب بيقفز من "جديد" لـ"جاهز" مباشرة ما بينبعت.
- قواعد Firestore الحالية بتسمح لأي مستخدم مجهول بيعرف رمز المتجر يقرأ ويكتب الطلبات. يعني ممكن حدا يزوّر طلب وينبعت للمصنع (وكمان يقرأ بيانات الزبائن). الأفضل تقييد القواعد بحسابات محددة.
