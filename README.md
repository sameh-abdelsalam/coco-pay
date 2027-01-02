<p align="center"><img src="docs/images/banner.png" alt="CoCo Pay: confirms wallet and bank transfers for online stores in Egypt" width="100%"></p>

<p align="center">
  <a href="README.ar.md"><b>اقرأ بالعربية</b></a> ·
  <a href="docs/guide.md">Guide</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="docs/PLAN.md">Plan</a>
</p>

<p align="center">
  <a href="https://github.com/sameh-abdelsalam/coco-pay/actions/workflows/server.yml"><img src="https://github.com/sameh-abdelsalam/coco-pay/actions/workflows/server.yml/badge.svg?branch=main" alt="Server tests"></a>
  <a href="https://github.com/sameh-abdelsalam/coco-pay/actions/workflows/app.yml"><img src="https://github.com/sameh-abdelsalam/coco-pay/actions/workflows/app.yml/badge.svg?branch=main" alt="App tests"></a>
</p>

Many stores in Egypt are paid by a transfer to a mobile wallet or InstaPay, and someone checks every transfer by hand.
CoCo Pay does that check. An Android app on the merchant's phone reads the "money received" SMS, and a small server
matches it with the waiting order.

**The money goes straight to the merchant.** CoCo Pay never receives, holds or moves it.

<p align="center">
  <img src="docs/images/pay-page.png" height="400" alt="The payment page the customer sees">
  <img src="app/store/1-home.png" height="400" alt="The app's home page: reading is on">
  <img src="app/store/2-transfers.png" height="400" alt="Every transfer and the order it confirmed">
</p>

## How it works

```mermaid
sequenceDiagram
    actor C as Customer
    participant S as Your store
    participant P as CoCo Pay server
    participant A as App on your phone
    S->>P: New payment (amount, your wallet)
    P-->>S: Link of the payment page
    S->>C: Opens the page
    C->>A: Transfers to your wallet, and its SMS arrives
    C->>P: Writes the last 4 digits
    A->>P: Amount and last 4 digits
    P->>P: Matches the two
    P->>S: Signed message: paid
    P-->>C: Payment confirmed
```

A payment is confirmed only when all of these are true:

- the amount is exactly the same;
- the last 4 digits are those of the transaction number, or of the mobile the money came from;
- the message came after the payment was made;
- the transfer has not paid anything before.

If two open payments fit one transfer, neither is confirmed and the customer contacts the store.

## What is in it

- **Private by design:** the message's text never leaves the phone. Only the amount, the last 4 digits, the sender's
  name and the time are sent, and only for the senders you choose.
- **Works in the background:** with the app closed. Without internet, transfers wait on the phone.
- **A ready payment page:** countdown, copy buttons and 3 tries. Or build your own page on the API.
- **Many stores on one server:** each with its own key, phones and webhook secret.
- **Signed webhooks:** tried again for three days, with examples in [PHP](docs/examples/webhook.php) and
  [Node.js](docs/examples/webhook.mjs).
- **Tells you when it stops:** your store hears when a phone has said nothing for 3 hours.

## Quick start

You need a Linux server with Docker, and a domain that points to it.

```sh
git clone https://github.com/sameh-abdelsalam/coco-pay && cd coco-pay/server
cp .env.example .env     # write the domain, and a key from "openssl rand -hex 32" in each empty line
docker compose up -d --build
curl https://pay.example.com/healthz    # {"status":"ok"}
```

Then make a store, link the phone and ask for the first payment: the [guide](docs/guide.md) has every step and every
request. To build the app, see [app/](app/README.md).

## Status

CoCo Pay is early. Try it with small amounts before you depend on it.

| Part | State |
|---|---|
| Server and payment page | Running inside [CoCo Orders](https://cocoorders.com) |
| Android app 0.2.1 | In a closed test on Google Play, not public yet |
| Real transfers | First tries on a real phone on 1 January 2027; not every bank and wallet is tried |
| InstaPay to a wallet | Matched by the sender's mobile; still to be tried with more senders |

**Know before you use it**

- Android 8 or later only. iPhone lets no app read SMS.
- The phone must stay on and connected.
- A bank or wallet that sends no SMS cannot be confirmed.
- A forged SMS that carries your wallet's name would be read as real. Compare your wallet's balance from time to time.

## The code

| Folder | What it is | Made with |
|---|---|---|
| [`app/`](app/README.md) | the Android app: reads the message and sends what it found | Flutter |
| [`server/`](server/README.md) | payments, matching, the payment page and webhooks | Go, PostgreSQL |
| [`docs/`](docs/guide.md) | the guide, webhook examples and the plan | |

Every change is tested on GitHub: the server under load, the payment page in a real browser, and the installed app on
Android emulators that receive SMS.

## Help

- A message was not read, or was read wrong? [Send its wording](https://github.com/sameh-abdelsalam/coco-pay/issues/new/choose),
  without personal details. This helps the most.
- Want to change something? Read [CONTRIBUTING.md](CONTRIBUTING.md).
- Found a security hole? Report it in private: [SECURITY.md](SECURITY.md).

Made by [Sameh Reda](https://github.com/sameh-abdelsalam), for [CoCo Orders](https://cocoorders.com) and any other store.
