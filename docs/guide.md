# CoCo Pay guide

[بالعربية](guide.ar.md)

## How it works

1. Your store asks the server for a payment and sends the customer to its page.
2. The customer transfers the money, then writes the last 4 digits of the transaction number, or of their mobile when they paid
   from InstaPay to a wallet: there each side gets a transaction number of its own.
3. The app on your phone reads the "money received" SMS and sends the amount and those digits.
4. The server matches them and tells your store the order is paid.

The money goes straight to your wallet or bank. The message itself never leaves your phone.

## 1. Run the server

You need a Linux server with Docker, and a domain that points to it (ports 80 and 443 open).

```sh
git clone https://github.com/sameh-abdelsalam/coco-pay && cd coco-pay/server
cp .env.example .env     # write the domain, and a key from "openssl rand -hex 32" in each empty line
docker compose up -d --build
curl https://pay.example.com/healthz    # {"status":"ok"}
```

- **Update:** `git pull && docker compose up -d --build`. The database updates itself.
- **Backup:** `docker compose exec -T db pg_dump -U cocopay cocopay | gzip > cocopay.sql.gz`, and keep `.env` in a safe
  place. A lost `SECRET_KEY` changes every webhook secret.
- **Without Docker:** `go build` gives one file. It needs PostgreSQL 14 or later and the settings below, behind any
  proxy that gives https.

| Setting | What it is |
|---|---|
| `DATABASE_URL` | `postgres://user:password@host:5432/cocopay` |
| `ADMIN_KEY` | creates stores, 32 characters or more. Only for you |
| `SECRET_KEY` | signs the messages to your store, 32 characters or more |
| `PUBLIC_URL` | the address customers and phones use, like `https://pay.example.com` |
| `ADDR` | where it listens, `:8080` when left out |
| `TRUST_PROXY` | `on` when your own proxy sets `X-Real-IP`; otherwise all visitors share one limit |

## 2. Make a store

```sh
curl -X POST https://pay.example.com/v1/stores -H "Authorization: Bearer $ADMIN_KEY" \
  -d '{"name":"My store","webhook_url":"https://shop.example.com/cocopay"}'
```

The answer holds `key` (shown once: your store's key) and `webhook_secret`. `minutes` sets the page's countdown, 10 when
left out. A platform with many stores can use its own ids with `PUT /v1/stores/{id}`, and act for a store with the
admin key and the header `X-Store: {id}`.

## 3. Link the phone

```sh
curl -X POST https://pay.example.com/v1/pair-codes -H "Authorization: Bearer $KEY"
```

Show `link` as a QR code and scan it from the app, or open it on the phone itself. The code works once, for 10 minutes.
Then allow the permissions and choose who sends your transfer messages. Keep the phone on and connected.

## 4. Take a payment

```sh
curl -X POST https://pay.example.com/v1/payments -H "Authorization: Bearer $KEY" -d '{
  "reference": "ORDER-1001",
  "amount": 50000,
  "accounts": [{"type":"wallet","value":"01000000000"}, {"type":"instapay","value":"store@instapay","name":"My store"}],
  "contact": {"whatsapp":"201000000000","phone":"01000000000"},
  "return_url": "https://shop.example.com/orders/1001"
}'
```

Send the customer to `pay_url`.

- `amount` is in piasters: 50000 is 500 pounds.
- `accounts`: `type` is `wallet`, `instapay` or `bank`.
- `since` is when the order was made, if that was earlier: money from before it never pays it.
- `label` is what the customer sees instead of `reference`. `valid_for` is how many seconds the link works, a day when
  left out.
- The same `reference` again changes the payment (a new amount), and never a paid one.

`status` is `pending`, `paid`, `failed` (the countdown ended), `cancelled` or `expired`. A failed payment still turns
`paid` if its message comes late, until `expires_at`.

## 5. Hear about it

The server sends a POST to `webhook_url`:

| `type` | When | `data` |
|---|---|---|
| `payment.paid` | the payment is confirmed | the payment |
| `payment.failed` | the countdown ended | the payment |
| `device.changed` | a phone was linked, removed, or reports something else | the phone |
| `device.silent` | a phone said nothing for 3 hours: messages may not be read | the phone |

Answer with a 2xx status within 10 seconds. Anything else is tried again for three days, so the same message (`id`) may
come twice, and messages may come out of order: read `data.status`.

**Check every message.** `CocoPay-Signature` is `t=<time>,v1=<signature>`, and the signature is the HMAC-SHA256 of
`<time>.<body>` with your `webhook_secret`. Refuse a wrong signature or a time older than 5 minutes. Examples:
[PHP](examples/webhook.php), [Node.js](examples/webhook.mjs).

## All the requests

Every request and answer is JSON. A store's requests carry `Authorization: Bearer sk_...`. An error is
`{"error":{"code":"...","message":"..."}}`: the code does not change, the message is for people.

| Request | What it does |
|---|---|
| `POST /v1/stores` | makes a store (admin key) |
| `PUT /v1/stores/{id}` | makes or changes a store with your own id, a UUID (admin key) |
| `POST /v1/stores/{id}/key` | a new key; the old one stops (admin key) |
| `DELETE /v1/stores/{id}` | deletes a store with all it has (admin key) |
| `POST /v1/pair-codes` | a code that links a phone |
| `GET /v1/devices` | the linked phones, when each was last seen, and its health |
| `DELETE /v1/devices/{id}` | stops a phone |
| `POST /v1/payments` | makes or changes a payment |
| `GET /v1/payments/{id}` | one payment |
| `POST /v1/payments/{id}/claim` | `{"last4":"1234"}`, when you have your own payment page |
| `POST /v1/payments/{id}/confirm` | `{"by":"Mona"}`, confirms by hand. Add `"transfer":"<id>"` to use up that transfer |
| `POST /v1/payments/{id}/cancel` | closes it |
| `GET /v1/transfers` | the last 200 transfers, and what each paid |

## What confirms a payment

All of these: the exact amount, the last 4 digits (of the transaction number, or of the mobile the
money came from), a message that came after the payment was made, and a transfer that
paid nothing before. If two open payments fit one transfer, neither is confirmed: the customer contacts the store.
A customer may write 3 different numbers for one payment.

A message that looks like it came from your wallet but was sent by someone else would be read as real. Choose the
senders with care, and compare your wallet's balance from time to time.
