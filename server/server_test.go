package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

type rig struct {
	*testing.T
	s    *server
	url  string
	key  string // the store's
	dev  string // the phone's
	id   uuid.UUID
	hook chan hookCall
}

type hookCall struct {
	signature string
	body      []byte
}

const testAdmin = "test-admin-key-test-admin-key-32"

func start(t *testing.T) *rig {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL is not set")
	}
	pool, err := openPool(context.Background(), dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	if err := migrate(context.Background(), pool); err != nil {
		t.Fatal(err)
	}
	r := &rig{T: t, hook: make(chan hookCall, 100)}
	r.s = newServer(config{adminKey: testAdmin, secretKey: "test-secret-key-test-secret-key-32", publicURL: "https://pay.example.com"}, pool)
	web := httptest.NewServer(r.s.routes())
	t.Cleanup(web.Close)
	r.url = web.URL
	hook := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, q *http.Request) {
		body, _ := io.ReadAll(q.Body)
		r.hook <- hookCall{q.Header.Get("CocoPay-Signature"), body}
	}))
	t.Cleanup(hook.Close)

	store := r.ok("POST", "/v1/stores", testAdmin, map[string]any{"name": "متجر", "webhook_url": hook.URL})
	r.key, r.id = store["key"].(string), uuid.MustParse(store["id"].(string))
	r.dev = r.link()
	return r
}

func (r *rig) call(method, path, key string, body any) (int, map[string]any) {
	r.Helper()
	raw, _ := json.Marshal(body)
	req, _ := http.NewRequest(method, r.url+path, bytes.NewReader(raw))
	req.Header.Set("Authorization", "Bearer "+key)
	if key == testAdmin && r.id != uuid.Nil {
		req.Header.Set("X-Store", r.id.String())
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		r.Fatal(err)
	}
	defer res.Body.Close()
	var out map[string]any
	if err := json.NewDecoder(res.Body).Decode(&out); err != nil {
		r.Fatalf("%s %s: %v", method, path, err)
	}
	return res.StatusCode, out
}

func (r *rig) ok(method, path, key string, body any) map[string]any {
	r.Helper()
	code, out := r.call(method, path, key, body)
	if code != 200 {
		r.Fatalf("%s %s: %d %v", method, path, code, out)
	}
	return out
}

func (r *rig) refused(want string, method, path, key string, body any) {
	r.Helper()
	code, out := r.call(method, path, key, body)
	e, _ := out["error"].(map[string]any)
	if code == 200 || e["code"] != want {
		r.Fatalf("%s %s: wanted %s, got %d %v", method, path, want, code, out)
	}
}

func (r *rig) link() string {
	r.Helper()
	code := r.ok("POST", "/v1/pair-codes", r.key, nil)["code"]
	return r.ok("POST", "/v1/device/pair", "", map[string]any{"code": code, "name": "هاتف"})["key"].(string)
}

func (r *rig) payment(reference string, amount int) (id, page string) {
	r.Helper()
	p := r.ok("POST", "/v1/payments", r.key, map[string]any{"reference": reference, "amount": amount, "accounts": []any{map[string]any{"type": "wallet", "value": "01000000000"}}})
	return p["id"].(string), "/v1/pay/" + strings.TrimPrefix(p["pay_url"].(string), "https://pay.example.com/p/")
}

func (r *rig) message(id string, amount int, at time.Time, last4 ...string) map[string]any {
	return map[string]any{"id": id + strings.Repeat("0", 32-len(id)), "amount": amount, "last4": last4, "sender": "VF-Cash", "received_at": at}
}

func (r *rig) status(id, want string) map[string]any {
	r.Helper()
	p := r.ok("GET", "/v1/payments/"+id, r.key, nil)
	if p["status"] != want {
		r.Fatalf("payment is %v, wanted %s", p["status"], want)
	}
	return p
}

func (r *rig) exec(sql string, args ...any) {
	r.Helper()
	if _, err := r.s.pool.Exec(context.Background(), sql, args...); err != nil {
		r.Fatal(err)
	}
}

func TestPaidWhicheverComesFirst(t *testing.T) {
	r := start(t)
	// The customer writes the number, then the message arrives.
	a, page := r.payment("a", 50000)
	if v := r.ok("POST", page+"/claim", "", map[string]any{"last4": "رقم ٩٨٧٤٥٦١"}); v["status"] != "pending" || v["last_claim"] != "4561" || v["tries_left"] != 2.0 {
		t.Fatalf("after the number: %v", v)
	}
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("a", 50000, time.Now(), "1111", "4561"))
	if p := r.status(a, "paid"); p["paid_by"] != "auto" || p["transfer"].(map[string]any)["sender"] != "VF-Cash" {
		t.Fatalf("paid: %v", p)
	}
	// The message arrives first.
	b, page := r.payment("b", 70050)
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("b", 70050, time.Now(), "2222"))
	r.status(b, "pending")
	if v := r.ok("POST", page+"/claim", "", map[string]any{"last4": "2222"}); v["status"] != "paid" {
		t.Fatalf("message first: %v", v)
	}
	// The store asks again for a paid order: it stays as it was.
	if again, _ := r.payment("b", 99999); again != b || r.status(b, "paid")["amount"] != 70050.0 {
		t.Fatal("a paid payment changed")
	}
}

func TestOneTransferPaysOnce(t *testing.T) {
	r := start(t)
	a, page := r.payment("a", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "4561"})
	m := r.message("a", 50000, time.Now(), "4561")
	r.ok("POST", "/v1/device/transfers", r.dev, m)
	r.status(a, "paid")
	// A second order with the same number and amount, and the message again from another phone.
	b, page := r.payment("b", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "4561"})
	r.ok("POST", "/v1/device/transfers", r.link(), m)
	r.status(b, "pending")
	// The bank writes about the same transfer in its own words.
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("bank", 50000, time.Now(), "4561"))
	r.status(b, "pending")
	r.refused("transfer_used", "POST", "/v1/payments/"+b+"/confirm", r.key, map[string]any{"by": "منى", "transfer": m["id"]})
}

// The merchant confirms by hand, then the message comes: it pays nothing else.
func TestConfirmedByHandUsesItsTransfer(t *testing.T) {
	r := start(t)
	a, page := r.payment("a", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "4561"})
	r.ok("POST", "/v1/payments/"+a+"/confirm", r.key, map[string]any{"by": "منى"})
	b, page := r.payment("b", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "4561"})
	got := r.ok("POST", "/v1/device/transfers", r.dev, r.message("late", 50000, time.Now(), "4561"))
	if got["reference"] != "a" {
		t.Fatalf("the transfer went to %v", got["reference"])
	}
	r.status(b, "pending")
}

// From InstaPay to a wallet each side has its own transaction number: the customer writes the mobile.
func TestPaidByTheSendersMobile(t *testing.T) {
	r := start(t)
	from := func(id string, at time.Time, last4, mobile string) map[string]any {
		m := r.message(id, 50000, at, last4)
		m["from_last4"] = mobile
		return m
	}
	a, page := r.payment("a", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "01012340657"})
	r.ok("POST", "/v1/device/transfers", r.dev, from("other", time.Now(), "1111", "0658"))
	r.status(a, "pending")
	r.ok("POST", "/v1/device/transfers", r.dev, from("a", time.Now(), "6122", "0657"))
	if p := r.status(a, "paid"); p["transfer"].(map[string]any)["from_last4"] != "0657" {
		t.Fatalf("paid: %v", p)
	}
	// The same customer, the same amount again: a transfer of its own, not a second message of the first.
	b, page := r.payment("b", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "0657"})
	r.status(b, "pending")
	r.ok("POST", "/v1/device/transfers", r.dev, from("b", time.Now(), "7233", "0657"))
	r.status(b, "paid")
	// Confirmed by hand without a message an hour ago: the next order's money is not taken for it.
	c, page := r.payment("c", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "0657"})
	r.ok("POST", "/v1/payments/"+c+"/confirm", r.key, map[string]any{"by": "منى"})
	r.exec(`UPDATE payments SET paid_at = NOW() - INTERVAL '1 hour', created_at = NOW() - INTERVAL '2 hours' WHERE id = $1`, c)
	d, page := r.payment("d", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "0657"})
	r.ok("POST", "/v1/device/transfers", r.dev, from("d", time.Now(), "8344", "0657"))
	r.status(d, "paid")
	// Two open orders with one mobile: the store decides.
	e, page := r.payment("e", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "0657"})
	f, page := r.payment("f", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "0657"})
	r.ok("POST", "/v1/device/transfers", r.dev, from("ef", time.Now(), "9455", "0657"))
	r.status(e, "pending")
	r.status(f, "pending")
	r.refused("invalid", "POST", "/v1/device/transfers", r.dev, from("bad", time.Now(), "1234", "01012340657"))
}

// The customer paid right after ordering and opened the page an hour later.
func TestPaidBeforeThePageWasMade(t *testing.T) {
	r := start(t)
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("early", 50000, time.Now().Add(-50*time.Minute), "4561"))
	p := r.ok("POST", "/v1/payments", r.key, map[string]any{"reference": "a", "amount": 50000, "since": time.Now().Add(-time.Hour),
		"accounts": []any{map[string]any{"type": "wallet", "value": "01000000000"}}})
	r.ok("POST", "/v1/payments/"+p["id"].(string)+"/claim", r.key, map[string]any{"last4": "4561"})
	r.status(p["id"].(string), "paid")
}

func TestWhatDoesNotMatch(t *testing.T) {
	r := start(t)
	a, page := r.payment("a", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "4561"})
	for i, m := range []map[string]any{
		r.message("1", 49999, time.Now(), "4561"),
		r.message("2", 50000, time.Now(), "4562"),
		r.message("3", 50000, time.Now().Add(-25*time.Hour), "4561"),
	} {
		r.ok("POST", "/v1/device/transfers", r.dev, m)
		if r.ok("GET", "/v1/payments/"+a, r.key, nil)["status"] != "pending" {
			t.Fatalf("message %d paid", i+1)
		}
	}
	// Two orders that both fit: nobody can tell whose it is.
	_, page = r.payment("b", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "4561"})
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("5", 50000, time.Now(), "4561"))
	r.status(a, "pending")
	// The store decides, and that message is used up.
	r.ok("POST", "/v1/payments/"+a+"/confirm", testAdmin, map[string]any{"by": "منى", "transfer": r.message("5", 0, time.Now())["id"]})
	if r.status(a, "paid")["paid_by"] != "منى" {
		t.Fatal("who confirmed it is lost")
	}
	// Another store's phone and orders never meet.
	other := start(t)
	c, page := other.payment("c", 50000)
	other.ok("POST", page+"/claim", "", map[string]any{"last4": "7777"})
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("6", 50000, time.Now(), "7777"))
	other.status(c, "pending")
	r.refused("not_found", "GET", "/v1/payments/"+c, r.key, nil)
}

func TestTriesAndCountdown(t *testing.T) {
	r := start(t)
	a, page := r.payment("a", 50000)
	if v := r.ok("GET", page, "", nil); v["opened"] != false {
		t.Fatal("a link preview started the countdown")
	}
	first := r.ok("POST", page+"/open", "", nil)["seconds_left"].(float64)
	if first < 590 || first > 600 {
		t.Fatalf("countdown of %v seconds", first)
	}
	deadline := r.status(a, "pending")["deadline"]
	r.ok("POST", page+"/open", "", nil)
	if r.status(a, "pending")["deadline"] != deadline {
		t.Fatal("opening again moved the countdown")
	}
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "1000"})
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "1000"}) // the same number is not a new try
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "2000"})
	r.exec(`UPDATE payments SET deadline = NOW() - INTERVAL '1 second' WHERE id = $1`, a)
	r.status(a, "failed")
	r.refused("time_over", "POST", page+"/claim", "", map[string]any{"last4": "3000"})
	if v := r.ok("POST", page+"/retry", "", nil); v["status"] != "pending" || v["tries_left"] != 1.0 {
		t.Fatalf("retry: %v", v)
	}
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "3000"})
	r.refused("no_tries", "POST", page+"/claim", "", map[string]any{"last4": "4000"})
	r.exec(`UPDATE payments SET deadline = NOW() - INTERVAL '1 second' WHERE id = $1`, a)
	r.refused("no_tries", "POST", page+"/retry", "", nil)
	// A message that comes late still confirms it, by any number that was written.
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("a", 50000, time.Now(), "1000"))
	r.status(a, "paid")
}

func TestKeysAndPhones(t *testing.T) {
	r := start(t)
	r.refused("unauthorized", "POST", "/v1/stores", r.key, map[string]any{"name": "x"})
	r.refused("unauthorized", "GET", "/v1/devices", r.dev, nil)
	r.refused("unauthorized", "GET", "/v1/devices", r.key+"x", nil)
	r.refused("unauthorized", "PUT", "/v1/device/health", r.key, nil)
	code := r.ok("POST", "/v1/pair-codes", r.key, nil)["code"]
	if r.ok("POST", "/v1/device/pair/check", "", map[string]any{"code": code})["store"] != "متجر" {
		t.Fatal("the store's name is missing")
	}
	r.ok("POST", "/v1/device/pair", "", map[string]any{"code": code, "name": "هاتف"})
	r.refused("bad_code", "POST", "/v1/device/pair", "", map[string]any{"code": code, "name": "هاتف"})
	r.ok("PUT", "/v1/device/health", r.dev, map[string]any{"sms": true, "senders": 2})
	r.ok("DELETE", "/v1/device", r.dev, nil)
	r.refused("unauthorized", "GET", "/v1/device/transfers", r.dev, nil)
	if n := len(r.ok("GET", "/v1/devices", r.key, nil)["data"].([]any)); n != 1 {
		t.Fatalf("%d phones are linked", n)
	}
	// A new key stops the old one.
	old := r.key
	r.key = r.ok("POST", fmt.Sprintf("/v1/stores/%s/key", r.id), testAdmin, nil)["key"].(string)
	r.refused("unauthorized", "GET", "/v1/devices", old, nil)
	r.ok("GET", "/v1/devices", r.key, nil)
}

func TestStoreIsTold(t *testing.T) {
	r := start(t)
	ctx := context.Background()
	take := func(want string) {
		t.Helper()
		// Another test's store may be due too, so send until ours is told.
		for range 5 {
			if err := r.s.sendEvents(ctx); err != nil {
				t.Fatal(err)
			}
			select {
			case c := <-r.hook:
				var e struct {
					Type string         `json:"type"`
					Data map[string]any `json:"data"`
				}
				if err := json.Unmarshal(c.body, &e); err != nil || e.Type != want || e.Data["id"] == nil {
					t.Fatalf("wanted %s, got %s", want, c.body)
				}
				var at int64
				if _, err := fmt.Sscanf(c.signature, "t=%d,", &at); err != nil || c.signature != sign(r.s.webhookSecret(r.id), time.Unix(at, 0), c.body) {
					t.Fatalf("signature %q", c.signature)
				}
				return
			default:
			}
		}
		t.Fatalf("%s was not sent", want)
	}
	take("device.changed")
	a, page := r.payment("a", 50000)
	r.ok("POST", page+"/claim", "", map[string]any{"last4": "4561"})
	r.exec(`UPDATE payments SET deadline = NOW() - INTERVAL '1 second' WHERE id = $1`, a)
	if err := r.s.failLate(ctx); err != nil {
		t.Fatal(err)
	}
	take("payment.failed")
	r.ok("POST", "/v1/device/transfers", r.dev, r.message("a", 50000, time.Now(), "4561"))
	take("payment.paid")
	r.exec(`UPDATE devices SET last_seen_at = NOW() - INTERVAL '4 hours' WHERE store_id = $1`, r.id)
	if err := r.s.tellSilent(ctx); err != nil {
		t.Fatal(err)
	}
	take("device.silent")

	// A busy moment: everything due goes in one round, not 20 every 2 seconds.
	r.exec(`INSERT INTO events (store_id, type, object_id) SELECT $1, 'payment.paid', $2 FROM generate_series(1, 45)`, r.id, a)
	if err := r.s.sendEvents(ctx); err != nil {
		t.Fatal(err)
	}
	if n := len(r.hook); n < 45 {
		t.Fatalf("%d of 45 messages sent", n)
	}
}
