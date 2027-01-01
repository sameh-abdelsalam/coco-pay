package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
)

// One transfer and many orders that ask for it in the same moment: it pays one at most.
func TestRaceForOneTransfer(t *testing.T) {
	r := start(t)
	const orders = 40
	pages := make([]string, orders)
	for i := range pages {
		_, pages[i] = r.payment(fmt.Sprint("race-", i), 50000)
	}
	m := r.message("race", 50000, time.Now(), "4561")
	var all sync.WaitGroup
	for i := range pages {
		all.Go(func() { r.call("POST", pages[i]+"/claim", "", map[string]any{"last4": "4561"}) })
		if i%8 == 0 {
			all.Go(func() { r.call("POST", "/v1/device/transfers", r.dev, m) })
		}
	}
	all.Wait()
	var paid, spent int
	if err := r.s.pool.QueryRow(context.Background(), `SELECT (SELECT COUNT(*) FROM payments WHERE store_id = $1 AND status = 'paid'),
		(SELECT COUNT(*) FROM transfers WHERE store_id = $1 AND payment_id IS NOT NULL)`, r.id).Scan(&paid, &spent); err != nil {
		t.Fatal(err)
	}
	if paid > 1 || paid != spent {
		t.Fatalf("one transfer paid %d orders (%d transfers used)", paid, spent)
	}
}

// Run with LOAD=on: a year of old rows, then thousands of whole payments over HTTP with many
// stores at once, half of them in one busy store.
func TestLoad(t *testing.T) {
	if os.Getenv("LOAD") != "on" {
		t.Skip("LOAD is not on")
	}
	const stores, payments, workers, old = 50, 6000, 100, 300_000
	r := start(t)
	r.s.cfg.trustProxy = true // every customer comes from an address of their own
	ctx := context.Background()
	type shop struct {
		id       uuid.UUID
		key, dev string
	}
	shops := make([]shop, stores)
	for i := range shops {
		s := r.ok("POST", "/v1/stores", testAdmin, map[string]any{"name": "load"})
		r.key = s["key"].(string)
		clear(r.s.limits.seen) // 50 phones linked from one address in a minute
		shops[i] = shop{uuid.MustParse(s["id"].(string)), r.key, r.link()}
	}
	busy := shops[0].id
	r.exec(`INSERT INTO payments (id, store_id, token, reference, label, amount, accounts, status, claims, expires_at, created_at)
		SELECT gen_random_uuid(), $1, 'old-' || i, 'old-' || i, 'old', 100 * (1 + i % 5000), '[]', CASE WHEN i % 3 = 0 THEN 'failed' ELSE 'paid' END,
			ARRAY[lpad((i % 10000)::text, 4, '0')], NOW() - INTERVAL '1 day', NOW() - INTERVAL '2 days' FROM generate_series(1, $2::int) i`, busy, old)
	r.exec(`INSERT INTO transfers (store_id, id, device_id, amount, last4, sender, received_at)
		SELECT $1, 'old-' || i, (SELECT id FROM devices WHERE store_id = $1 LIMIT 1), 100 * (1 + i % 5000), ARRAY[lpad((i % 10000)::text, 4, '0')], 'x', NOW() - INTERVAL '2 days'
		FROM generate_series(1, $2::int) i`, busy, old)
	r.exec(`ANALYZE`)

	web := httptest.NewServer(r.s.routes())
	defer web.Close()
	client := &http.Client{Transport: &http.Transport{MaxIdleConnsPerHost: workers}, Timeout: 30 * time.Second}
	var mu sync.Mutex
	took := map[string][]time.Duration{}
	var wrong, unpaid atomic.Int64
	call := func(kind, method, path, key, ip string, body any) map[string]any {
		raw, _ := json.Marshal(body)
		req, _ := http.NewRequest(method, web.URL+path, bytes.NewReader(raw))
		req.Header.Set("Authorization", "Bearer "+key)
		req.Header.Set("X-Real-IP", ip)
		began := time.Now()
		res, err := client.Do(req)
		if err != nil {
			wrong.Add(1)
			return nil
		}
		defer res.Body.Close()
		var out map[string]any
		_ = json.NewDecoder(res.Body).Decode(&out)
		if res.StatusCode != 200 {
			if wrong.Add(1) < 5 {
				t.Logf("%s: %d %v", kind, res.StatusCode, out)
			}
		}
		mu.Lock()
		took[kind] = append(took[kind], time.Since(began))
		mu.Unlock()
		return out
	}
	jobs := make(chan int)
	var all sync.WaitGroup
	began := time.Now()
	for range workers {
		all.Go(func() {
			for i := range jobs {
				s := shops[0]
				if i%2 == 0 {
					s = shops[1+i/2%(stores-1)]
				}
				amount, last4 := 10000+i*7, fmt.Sprintf("%04d", rand.IntN(10000))
				ip := fmt.Sprintf("10.%d.%d.1", i/250, i%250)
				p := call("create", "POST", "/v1/payments", s.key, ip, map[string]any{"reference": fmt.Sprint("load-", i), "amount": amount, "accounts": []any{map[string]any{"type": "wallet", "value": "01000000000"}}})
				link, _ := p["pay_url"].(string)
				page := "/v1/pay/" + strings.TrimPrefix(link, "https://pay.example.com/p/")
				call("open", "POST", page+"/open", "", ip, nil)
				for range 3 {
					call("look", "GET", page, "", ip, nil)
				}
				transfer := func() {
					call("transfer", "POST", "/v1/device/transfers", s.dev, ip, map[string]any{"id": fmt.Sprintf("load-transfer-%08d", i), "amount": amount, "last4": []string{last4}, "sender": "VF-Cash", "received_at": time.Now()})
				}
				if i%3 == 0 {
					transfer()
				}
				call("claim", "POST", page+"/claim", "", ip, map[string]any{"last4": last4})
				if i%3 != 0 {
					transfer()
				}
				if call("look", "GET", page, "", ip, nil)["status"] != "paid" {
					unpaid.Add(1)
				}
			}
		})
	}
	for i := range payments {
		jobs <- i
	}
	close(jobs)
	all.Wait()
	total := time.Since(began)

	n := 0
	for kind, d := range took {
		slices.Sort(d)
		n += len(d)
		at := func(p int) time.Duration { return d[len(d)*p/100].Round(time.Millisecond) }
		t.Logf("%-9s %6d requests, half under %v, 95%% under %v, 99%% under %v", kind, len(d), at(50), at(95), at(99))
		if at(95) > time.Second {
			t.Errorf("%s is slow", kind)
		}
	}
	t.Logf("%d payments and %d requests in %v: %.0f requests a second", payments, n, total.Round(time.Millisecond), float64(n)/total.Seconds())
	if wrong.Load() > 0 || unpaid.Load() > 0 {
		t.Errorf("%d requests failed, %d payments were not confirmed", wrong.Load(), unpaid.Load())
	}
	var twice int
	if err := r.s.pool.QueryRow(ctx, `SELECT COUNT(*) FROM payments p LEFT JOIN transfers t ON t.payment_id = p.id
		WHERE p.reference LIKE 'load-%' AND p.status = 'paid' AND (t.id IS NULL OR t.amount <> p.amount OR NOT t.last4 && p.claims)`).Scan(&twice); err != nil || twice > 0 {
		t.Errorf("%d payments were paid by the wrong transfer, %v", twice, err)
	}
}
