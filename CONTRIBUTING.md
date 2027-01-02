# Contributing

Issues and pull requests are welcome, in Arabic or English. تقدر تكتب بالعربي.

## The most useful help

The wording of a real "money received" SMS from your bank or wallet. Use the "A message was not read" form and change
every name, number and balance first.

## Changing the code

1. For anything bigger than a small fix, open an issue first so we agree on it.
2. Make a branch from `main` and keep the change to one thing.
3. Add or change a test with it. A message rule needs its message in `app/test/message_test.dart`.
4. Run the checks, then open a pull request. GitHub runs all of them again.

```sh
cd app && flutter analyze && flutter test
cd server && gofmt -l . && go vet ./... && go test ./...    # needs TEST_DATABASE_URL, see server/README.md
```

## Rules that do not change

- A message's text never leaves the phone.
- Anything unclear confirms nothing.
- One transfer confirms one payment, and the database enforces it.
- Amounts are whole piasters, never fractions.
- What is read or sent changes together with the consent screen and the Google Play text (`app/store/LISTING.md`).
- Every text in the app is in Arabic and English (`app/lib/language.dart`).
