// Receives CoCo Pay messages. Run: COCOPAY_SECRET=... node webhook.mjs
import { createHmac, timingSafeEqual } from 'node:crypto';
import { createServer } from 'node:http';

const secret = process.env.COCOPAY_SECRET;
if (!secret) throw new Error('COCOPAY_SECRET is missing');

function verified(header, body) {
  const m = /^t=(\d+),v1=([0-9a-f]{64})$/.exec(header ?? '');
  if (!m || Math.abs(Date.now() / 1000 - Number(m[1])) > 300) return false;
  return timingSafeEqual(createHmac('sha256', secret).update(`${m[1]}.${body}`).digest(), Buffer.from(m[2], 'hex'));
}

createServer(async (req, res) => {
  let body = '';
  for await (const part of req.setEncoding('utf8')) body += part;
  if (!verified(req.headers['cocopay-signature'], body)) return res.writeHead(401).end();
  const event = JSON.parse(body);
  if (event.type === 'payment.paid') {
    // Mark the order event.data.reference as paid, once: the same message may come twice.
    // Compare event.data.amount (piasters) with the order's total first.
    console.log('paid:', event.data.reference, event.data.amount);
  }
  res.writeHead(200).end();
}).listen(process.env.PORT ?? 3000);
