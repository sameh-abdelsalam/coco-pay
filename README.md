# CoCo Pay

CoCo Pay confirms wallet and bank transfers for online stores in Egypt. An Android app on the
merchant's phone reads the "money received" SMS of the senders the merchant trusts, and a small
server matches it with the waiting payment by the exact amount and the last 4 digits of the
transaction number. The money goes straight to the merchant; CoCo Pay never holds it.

**Status: early work, not ready to use.** The plan (Arabic) is in [PLAN.md](PLAN.md).

- `app/`: the Android app (Flutter)
- `server/`: the server (Go, PostgreSQL), not started
- `docs/`: how to install it and link a store, not started

## كوكو باي

تطبيق وسيرفر يؤكدان تحويلات المحافظ والبنوك للمتاجر في مصر تلقائيًا، بقراءة رسائل الاستلام على هاتف
التاجر. المبلغ يصل إلى التاجر مباشرة ولا يمر بكوكو باي. المشروع في بدايته وغير جاهز للاستخدام، والخطة في
[PLAN.md](PLAN.md).
