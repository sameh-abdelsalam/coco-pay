# Google Play: the words

What to paste in Play Console. Keep every line true to the app; a change in what is read or sent changes this page, the consent sheet and the privacy policy together.

- Package `com.cocoorders.coco_pay`, category Business, free, no ads, 18 and over
- Privacy policy: https://cocoorders.com/coco-pay-privacy

## Arabic (default)

**Name:** كوكو باي: تأكيد التحويلات

**Short:** يقرأ رسائل استلام المحافظ والبنوك ويؤكد طلبات متجرك تلقائيًا

**Full:**

كوكو باي لأصحاب المتاجر الإلكترونية. عندما يحوّل العميل ثمن طلبه على محفظتك أو حسابك البنكي، يقرأ التطبيق رسالة الاستلام على هاتفك، ويأخذ منها المبلغ وآخر 4 أرقام من رقم العملية ومن موبايل المحوّل، ويؤكد الطلب المطابق في متجرك.

قراءة رسائل SMS هي وظيفة التطبيق الأساسية، ولا يعمل بدونها:
- تختار أنت المحافظ والبنوك التي تُقرأ رسائلها، ولا تُحفظ رسائل غيرها ولا تُرسل.
- يصل إلى متجرك المبلغ وآخر 4 أرقام من رقم العملية ومن موبايل المحوّل واسم المرسل والوقت فقط. نص الرسالة لا يخرج من هاتفك.
- يعمل والتطبيق مغلق، مع إشعار ثابت يوضح أن القراءة تعمل.
- بدون إنترنت تُحفظ التحويلات على الهاتف وتُرسل عند عودة الاتصال.

في التطبيق:
- قائمة بكل تحويل وحالته، مع البحث بالمبلغ أو رقم العملية أو الطلب
- تقرير اليوم و7 أيام و30 يومًا
- ربط بالمتجر بمسح كود، دون حساب أو كلمة سر
- وضع تجربة يعمل من غير متجر

كوكو باي لا يستلم الأموال ولا يحوّلها ولا يطلب بيانات حسابك البنكي.

## English

**Name:** CoCo Pay: confirm transfers

**Short:** Reads wallet and bank receipt SMS and confirms your store's orders

**Full:**

CoCo Pay is for online store owners. When a customer transfers the price of an order to your wallet or bank account, the app reads the receipt message on your phone, takes the amount and the last 4 digits of the transaction number and of the mobile it came from, and confirms the matching order in your store.

Reading SMS is the app's core feature, and it does not work without it:
- You choose the wallets and banks whose messages are read. Messages from anyone else are never kept or sent.
- Your store receives only the amount, the last 4 digits of the transaction and of the mobile it came from, the sender's name and the time. A message's text never leaves your phone.
- It works while the app is closed, with a fixed notification that says reading is on.
- Without internet, transfers wait on the phone and are sent when it is back.

In the app:
- Every transfer and its state, with search by amount, transaction or order
- A report of today, 7 days and 30 days
- Linked to your store by scanning a code, with no account or password
- A trial that works without a store

CoCo Pay does not receive or move money and never asks for your bank details.

## For the reviewer (App access)

No account is needed. Open the app, tap "Skip", then "Try the app without linking". On the home page tap "Try a sample message", then "Read the message": the app reads the amount and the last digits and confirms a sample order.

To see it with a real SMS: in the same trial open "Trusted senders", agree, allow SMS and choose a sender. Then send the phone this message from that sender: `You have received EGP 450.00 from 01000000000. Transaction number 100200304821`. It appears in "Transfers" as confirmed, also when the app is closed.

## SMS permissions (READ_SMS, RECEIVE_SMS)

- Use: SMS-based financial transactions.
- Why: the app's only purpose is to confirm customers' wallet and bank transfers from the receipt SMS. RECEIVE_SMS reads a receipt when it arrives. READ_SMS lists the senders to choose from, and reads the receipts of chosen senders that arrived while the phone had stopped the app. Egyptian wallets and banks offer stores no other way to learn that a transfer arrived.

## Foreground service (specialUse)

Started by the user by linking a store or starting the trial. It reads receipts while the app is closed, shows a fixed notification the whole time, and ends when the user unlinks. Stopping it means customers' paid orders stay unconfirmed.

## Data safety

- Collected and sent to the linked store's server, encrypted in transit: financial info (amount, last 4 digits of the transaction), the last 4 digits of the mobile the money came from, messages (the sender's name and the time; not the text), device name.
- Not sold, not used for ads or tracking. Required for the app to work.
- Deleted from the phone by unlinking; from the server by the store, or by request through the privacy policy.

## Video (about a minute)

Trial opened; senders page, our consent, the phone's permission; a sender chosen; the app closed; a receipt arrives; the order shows as confirmed; the fixed notification.
