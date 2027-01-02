# Security

Please do not open a public issue for a security hole.

Report it in private: [open a private report](https://github.com/sameh-abdelsalam/coco-pay/security/advisories/new).
Say what an attacker can do and how to see it happen. Do not try it on a store or a phone that is not yours.

Fixes go to the newest version on `main`.

## Known limit

A forged SMS that carries a trusted sender's name is read as real, because Android shows the app only the name. It
confirms a payment only if its amount and digits also match a waiting one. Choose the senders with care, and compare
your wallet's balance from time to time.

## بالعربية

لا تنشر الثغرة في بلاغ عام. أرسلها بشكل خاص من الرابط السابق، واشرح أثرها وكيف تظهر.
