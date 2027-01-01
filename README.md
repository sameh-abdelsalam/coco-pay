# CoCo Pay

CoCo Pay confirms wallet and bank transfers for online stores in Egypt. An Android app on the
merchant's phone reads the "money received" SMS of the senders the merchant trusts, and a small
server matches it with the waiting payment by the exact amount and the last 4 digits of the
transaction number. The money goes straight to the merchant; CoCo Pay never holds it.

**Status: not released yet.** It is tested on GitHub, not yet with real transfers on a real phone. The plan (Arabic) is
in [PLAN.md](PLAN.md).

- `app/`: the Android app (Flutter)
- `server/`: the server and the payment page (Go, PostgreSQL)
- [docs/guide.md](docs/guide.md): how to run it and link a store

## كوكو باي

تطبيق وسيرفر يؤكدان تحويلات المحافظ والبنوك للمتاجر في مصر تلقائيًا، بقراءة رسائل الاستلام على هاتف
التاجر. المبلغ يصل إلى التاجر مباشرة ولا يمر بكوكو باي. لم يصدر بعد: اختباراته تعمل على جيت هب، ولم
يُجرَّب بتحويلات حقيقية على هاتف حقيقي. [دليل التشغيل والربط](docs/guide.ar.md)، و[الخطة](PLAN.md).
