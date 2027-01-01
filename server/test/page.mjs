// The payment page in a real browser, against a running server. CI starts both.
import assert from 'node:assert/strict';
import { chromium } from 'playwright';

const base = process.env.PUBLIC_URL;
async function api(method, path, key, body) {
  const r = await fetch(base + path, { method, headers: { Authorization: 'Bearer ' + key }, body: body && JSON.stringify(body) });
  const d = await r.json();
  assert.equal(r.status, 200, `${method} ${path}: ${JSON.stringify(d)}`);
  return d;
}
const store = await api('POST', '/v1/stores', process.env.ADMIN_KEY, { name: 'متجر <b>التجربة</b>', minutes: 1 });
const { code } = await api('POST', '/v1/pair-codes', store.key);
const phone = await api('POST', '/v1/device/pair', '', { code, name: 'test' });
const pay = (reference) => api('POST', '/v1/payments', store.key, {
  reference, amount: 50050, return_url: 'https://example.com/thanks', contact: { phone: '01000000000', whatsapp: '201000000000' },
  accounts: [{ type: 'wallet', value: '01012345678' }, { type: 'instapay', value: 'store@instapay', name: 'محمد' }],
});

const browser = await chromium.launch({ channel: 'chrome' });
const page = await browser.newPage({ viewport: { width: 360, height: 740 }, locale: 'ar-EG' });
const errors = [];
page.on('pageerror', (e) => errors.push(String(e)));
page.on('console', (m) => m.type() === 'error' && errors.push(m.text()));
const sees = (text) => page.getByText(text).first().waitFor({ state: 'visible', timeout: 10_000 });

// Writes the number, the message arrives, the page turns by itself.
await page.goto((await pay('one')).pay_url);
await sees('500.50 ج.م');
await sees('متجر <b>التجربة</b>');
await sees('store@instapay');
assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'the page is wider than a phone');
await page.getByRole('button', { name: 'تأكيد التحويل' }).click();
await sees('اكتب آخر 4 أرقام.');
await sees('حوّلت من انستا باي إلى محفظة؟');
await page.locator('#last4').pressSequentially('٤٥٦١');
await page.getByRole('button', { name: 'تأكيد التحويل' }).click();
await sees('ننتظر وصول التحويل');
await api('POST', '/v1/device/transfers', phone.key, { id: 'page-test-'.padEnd(32, '0'), amount: 50050, last4: ['6122'], from_last4: '4561', sender: 'VF-Cash', received_at: new Date().toISOString() });
await sees('تم تأكيد الدفع');
assert.equal(await page.getByRole('link', { name: 'العودة إلى المتجر' }).getAttribute('href'), 'https://example.com/thanks');

// The time ends, the customer tries again.
await page.goto((await pay('two')).pay_url);
await page.getByText('لم يتأكد الدفع').waitFor({ state: 'visible', timeout: 75_000 });
assert.ok(await page.getByRole('link', { name: 'واتساب' }).isVisible());
await page.getByRole('button', { name: 'إعادة المحاولة' }).click();
await page.locator('#last4').waitFor({ state: 'visible' });
assert.ok(await page.locator('#contact').isHidden());

await page.goto(base + '/pair#ABCDEFGH23');
assert.match(await page.getByRole('link').getAttribute('href'), /^cocopay:\/\/pair\?server=http.*&code=ABCDEFGH23$/);
assert.deepEqual(errors, []);
await browser.close();
console.log('the payment page works');
