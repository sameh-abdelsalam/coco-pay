// Every screen and part of the installed app, one by one, in its trial (no server needed, so the
// released build is walked as it ships). SMALL=1: a small phone with large letters.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { adb, app, closeApp, open, restartPhone, screen, sees, sh, sleep, sleepPhone, sms, step, tap as touch, until, wakePhone, wallet } from './emulator.mjs';

const small = process.env.SMALL === '1';
const words = () => screen().map((n) => n.text).filter(Boolean);
const back = () => sh('input keyevent KEYCODE_BACK');
const granted = (p) => new RegExp(`android.permission.${p}: granted=true`).test(sh(`dumpsys package ${app}`));
const notice = () => sh('dumpsys notification --noredact').split('NotificationRecord').filter((n) => n.includes(app)).join('\n');
const swipe = (up = true) => sh(small ? `input swipe 360 ${up ? '900 360 400' : '400 360 900'} 900` : `input swipe 540 ${up ? '1700 540 800' : '800 540 1700'} 900`);
/** Scrolls to a thing below the edge, or under the floating bar, before touching it. */
async function tap(text, { bar = false } = {}) {
  const has = (n) => (text instanceof RegExp ? text.test(n.text) : n.text.includes(text));
  for (let i = 0; i < 6 && !bar; i++) {
    const seen = screen();
    const nav = seen.find((n) => /^(Transfers|التحويلات)$/.test(n.text) && n.y > (small ? 1000 : 1900));
    const n = seen.filter(has).at(-1);
    if (n && !(nav && n.y > nav.y - (small ? 90 : 160))) break;
    if (n || i > 1) swipe();
    await sleep(1800); // a page still moving swallows the touch
  }
  await touch(text);
}
/** Opened again, the app shows its intro until it is hidden for good. */
async function reopen() {
  open();
  const seen = await until('the intro or the pages', 60, () => words().find((t) => /^(Don't show again|Transfers)$/.test(t)));
  if (seen !== 'Transfers') await touch("Don't show again");
}
const tab = (name) => tap(new RegExp(`^${name}$`), { bar: true });
const receipt = (pounds, number) => `You have received EGP ${pounds}.00 from 01000000000. Transaction number ${number}`;
const noticed = (pounds, what, seconds = 90) => until(`${what}: the notification says ${pounds} EGP confirmed`, seconds, () => notice().includes(`Last transfer: ${pounds} EGP, confirmed`));

adb('logcat', '-G', '16M');
sh('settings put global hide_error_dialogs 1');
if (small) sh('wm size 720x1280; wm density 320; settings put system font_scale 1.3');
sms(wallet, 'Your balance is EGP 500'); // the wallet and a friend are in the phone's messages
sms('2222', 'See you tomorrow');
open();

// 1. The intro, forward and back, then hidden for good.
await sees('No payment gateway needed', 90);
await tap('Next');
await sees('The app reads the transfer message');
await tap('Previous');
await sees('No payment gateway needed');
for (const title of ['The app reads the transfer message', 'The order is confirmed at once', 'Your messages stay private']) {
  await tap('Next');
  await sees(title);
}
await tap('Get started');
step('1. intro: four pages, next, previous, start');

// 2. The linking page, with nothing to paste.
await sees('Link this phone to a store');
await tap('Paste the link');
await sees('No link copied');
await tap(/^OK$/);
step('2. linking page: pasting nothing is explained');

// 3. The trial's sample message.
await tap('Try the app without linking');
await tap('Try a sample message');
await sees('You have received EGP');
await tap('Read the message');
const order = (await sees(/Order OR-\d{4} confirmed/)).text.match(/OR-(\d{4})/)[1];
await tap(/^OK$/);
step('3. sample message: read and confirmed');

// 4. The report and the list.
for (const days of ['7 days', '30 days', 'Today']) {
  await tap(new RegExp(`^${days}$`));
  await sees('Confirmed an order (1)');
}
await tab('Transfers');
await sees(`Confirmed OR-${order}`);
await tap(/^Search$/, { bar: true });
await sleep(1500);
sh(`input text ${order}`);
await sees(`Last digits ${order}`);
sh('input text 999999');
await sees('No results');
back(); // the keyboard
await tap(/^Search$/, { bar: true });
await sees(`Confirmed OR-${order}`);
step('4. report of today, 7 and 30 days; list; search found and not found');

// 5. Permissions: our words first, a no asks for nothing, a yes asks the phone. Filmed from here to 7a
// for Google Play: a film is 3 minutes at most.
const film = small ? null : spawn('adb', ['shell', 'screenrecord --bit-rate 6000000 --time-limit 175 /sdcard/walk.mp4']);
await tab('Settings');
await tap('Permissions');
await sees('Permissions needed');
await tap(/^Allow$/); // the last one: notifications
await sees('send you notifications');
await touch(/^allow$/i); // the phone writes it in capitals
await until('notifications allowed', 20, () => granted('POST_NOTIFICATIONS'));
await tap(/^Allow$/);
await sees('Reading receipt messages');
await tap('I do not agree');
await sleep(2500);
assert.ok(!words().some((t) => t.includes('SMS messages?')), 'the phone asked after a no');
assert.ok(!granted('READ_SMS'));
await tap(/^Allow$/);
await tap('I agree');
await sees(/view SMS messages/);
await touch(/^allow$/i); // the phone writes it in capitals
await until('messages allowed', 20, () => granted('READ_SMS') && granted('RECEIVE_SMS'));
await sees('All permissions are on');
await tap('Continue');
step('5. permissions: no means no, yes asks the phone, both given');

// 6. The senders.
await tab('Home');
swipe(false);
await tap('Trusted senders');
await sees('Who sends your receipts?');
assert.ok(words().some((t) => t.includes('2222')) || small, 'both senders are listed');
await tap(new RegExp(`^${wallet}`));
await tap('Save (1)');
await until('back on the home page', 20, () => words().some((t) => t.includes('Trusted senders')) && !words().some((t) => t.includes('Senders saved')));
swipe(false);
await sees('Reading is on');
step('6. senders: listed, chosen, saved; reading is on');

// 7. Real messages: the app open, then closed, asleep and after a restart. The notification tells.
sms(wallet, receipt(310, 200300400511));
await noticed(310, 'app open');
closeApp();
sms(wallet, receipt(320, 200300400522));
await noticed(320, 'app closed');
step('7a. real messages: app open, app closed');
if (film) {
  sh('cmd statusbar expand-notifications');
  await sleep(4000);
  sh('cmd statusbar collapse');
  await reopen();
  await tab('Transfers');
  await sees('Last digits 0522');
  await sleep(3000);
  sh('pkill -INT screenrecord');
  await sleep(3000);
  adb('pull', '/sdcard/walk.mp4', 'walk.mp4');
  closeApp();
}
await sleepPhone();
sms(wallet, receipt(330, 200300400533));
await noticed(330, 'asleep');
wakePhone();
step('7b. real message: phone asleep');

// What must be left alone: another sender, a balance, money out, the same message again.
sms('2222', receipt(999, 200300400599));
sms(wallet, 'Your balance is EGP 888.00');
sms(wallet, 'EGP 777.00 was deducted from your account. Transaction number 200300400577');
sms(wallet, receipt(330, 200300400533));
await sleep(12_000);
await reopen();
await tab('Transfers');
await sees('Last digits 0533');
const list = words().join('\n');
for (const wrong of ['999', '888', '777']) assert.ok(!list.includes(`${wrong} EGP`), `${wrong} was read`);
assert.equal(list.split('Last digits 0533').length, 2, 'a message read twice counts once');
step('8. left alone: another sender, a balance, money out, a repeated message');

// 9. The internet off and on.
sh('svc wifi disable; svc data disable');
await sees('No internet.');
sh('svc wifi enable; svc data enable');
await until('the strip gone', 90, () => { const w = words(); return w.length && !w.some((t) => t.includes('No internet.')); });
step('9. offline strip comes and goes');

if (!small) {
  await restartPhone();
  sms(wallet, receipt(340, 200300400544));
  await noticed(340, 'after a restart', 180);
  step('10. after a restart of the phone, nobody opened the app');
}

// 11. Arabic for this app alone, every page; then turned on its side.
sh(`cmd locale set-app-locales ${app} --locales ar-EG`);
open();
await sees('وضع التجربة');
const english = (w) => w.filter((t) => /[A-Za-z]{3,} [A-Za-z]{2,}/.test(t) && !/CoCo Orders/.test(t));
assert.deepEqual(english(words()), [], 'English on the Arabic home page');
await tab('الإعدادات');
await sees('سياسة الخصوصية');
assert.deepEqual(english(words()), []);
await tap('سياسة الخصوصية');
await sees('coco-pay-privacy');
back(); // the browser opens over the app's own page, as a person leaves it
await tab('التحويلات');
await sees('آخر أرقام العملية 0533');
sh('settings put system accelerometer_rotation 0; settings put system user_rotation 1');
await sees('التحويلات المقروءة');
sh('settings put system user_rotation 0');
step('11. Arabic pages, the privacy page, and the phone on its side');

// 12. The permission taken back in the phone's settings is said; then the trial ends and cleans up.
sh(`pm revoke ${app} android.permission.READ_SMS`);
await sleep(3000);
open();
await sees('وضع التجربة', 60);
if (small) swipe();
await sees(/عرض الصلاحيات الناقصة/);
await tab('الإعدادات');
await tap('إنهاء التجربة');
await tap(/^إنهاء$/);
await sees('مسح الكود');
await until('the fixed notification gone', 20, () => !notice().includes('channel=coco_running'));
step('12. a permission taken back is said; the trial ends, its notification goes');

// Nothing broke on the way, and the intro stays hidden.
sh(`am force-stop ${app}`);
open();
await sees('مسح الكود', 60);
const log = adb('logcat', '-d');
const broken = log.split('\n').filter((l) => /overflowed by|EXCEPTION CAUGHT|Unhandled Exception|ANR in com\.cocoorders/.test(l) || (/AndroidRuntime/.test(l) && /cocoorders/.test(l)));
assert.deepEqual(broken, [], 'errors in the phone log');
step('all parts passed, nothing in the error log');
