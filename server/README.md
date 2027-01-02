# CoCo Pay server

One Go program with the payment page inside it, and PostgreSQL. How to run it and every request: [the guide](../docs/guide.md).

- `main.go`: settings, start and stop. `http.go`: the routes, keys and limits.
- `stores.go`: stores and their keys. `phones.go`: linking phones and the transfers they send.
- `payments.go`: payments and matching. `page.go`, `web/`: the payment page and the linking page.
- `work.go`: countdowns, webhooks and silent phones.
- `migrations/`: the tables; the server applies them when it starts.

```sh
TEST_DATABASE_URL=postgres://postgres:test@localhost:5432/postgres go test -race ./...
LOAD=on go test -run TestLoad -v .    # under load
```
