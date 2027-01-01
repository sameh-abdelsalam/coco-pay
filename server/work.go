package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// addEvent leaves a message for the store in the same transaction as what happened, so none is lost.
func addEvent(ctx context.Context, tx pgx.Tx, store uuid.UUID, kind string, object uuid.UUID) error {
	_, err := tx.Exec(ctx, `INSERT INTO events (store_id, type, object_id) SELECT id, $2, $3 FROM stores WHERE id = $1 AND webhook_url <> ''`, store, kind, object)
	return err
}

// work runs what no request waits for. Several servers on one database share it safely.
func (s *server) work(ctx context.Context) {
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
	var daily time.Time
	started := time.Now()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
		jobs := []func(context.Context) error{s.failLate, s.sendEvents}
		// After this server itself was down, give the phones time to report first.
		if time.Since(started) > 30*time.Minute {
			jobs = append(jobs, s.tellSilent)
		}
		if time.Since(daily) > 24*time.Hour {
			daily = time.Now()
			jobs = append(jobs, s.clean)
		}
		for _, job := range jobs {
			if err := job(ctx); err != nil && ctx.Err() == nil {
				slog.Error("worker", "error", err)
			}
		}
	}
}

// failLate writes down the countdowns that ended and tells their stores.
func (s *server) failLate(ctx context.Context) error {
	_, err := s.pool.Exec(ctx, `WITH late AS (UPDATE payments SET status = 'failed' WHERE id IN
			(SELECT id FROM payments WHERE status = 'pending' AND deadline <= NOW() LIMIT 500 FOR UPDATE SKIP LOCKED) RETURNING id, store_id)
		INSERT INTO events (store_id, type, object_id) SELECT s.id, 'payment.failed', late.id FROM late JOIN stores s ON s.id = late.store_id WHERE s.webhook_url <> ''`)
	return err
}

// tellSilent: a working phone reports every 15 minutes, so 3 hours without a word means messages
// are no longer read. Told once for each silence.
func (s *server) tellSilent(ctx context.Context) error {
	_, err := s.pool.Exec(ctx, `WITH quiet AS (UPDATE devices SET silent_at = NOW() WHERE removed_at IS NULL AND silent_at IS NULL
			AND last_seen_at < NOW() - INTERVAL '3 hours' RETURNING id, store_id)
		INSERT INTO events (store_id, type, object_id) SELECT s.id, 'device.silent', quiet.id FROM quiet JOIN stores s ON s.id = quiet.store_id WHERE s.webhook_url <> ''`)
	return err
}

func (s *server) clean(ctx context.Context) error {
	_, err := s.pool.Exec(ctx, `DELETE FROM pair_codes WHERE expires_at < NOW()`)
	if err == nil {
		_, err = s.pool.Exec(ctx, `DELETE FROM events WHERE next_at IS NULL AND created_at < NOW() - INTERVAL '30 days'`)
	}
	return err
}

type event struct {
	id, store, object uuid.UUID
	kind, url         string
	at                time.Time
}

// sendEvents takes what is due, 20 at a time. Each is put off before it is sent, so a server that
// stops in the middle sends it again: a store may get a message twice, never not at all.
func (s *server) sendEvents(ctx context.Context) error {
	rows, err := s.pool.Query(ctx, `UPDATE events e SET tries = e.tries + 1, next_at = CASE WHEN e.tries >= 11 THEN NULL
			ELSE NOW() + (ARRAY['1 minute', '5 minutes', '30 minutes', '2 hours'])[LEAST(e.tries + 1, 4)]::interval * GREATEST(e.tries - 2, 1) END
		FROM stores s WHERE s.id = e.store_id AND e.id IN (SELECT id FROM events WHERE next_at <= NOW() ORDER BY next_at LIMIT 20 FOR UPDATE SKIP LOCKED)
		RETURNING e.id, e.store_id, e.object_id, e.type, s.webhook_url, e.created_at`)
	if err != nil {
		return err
	}
	due, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (event, error) {
		var e event
		err := row.Scan(&e.id, &e.store, &e.object, &e.kind, &e.url, &e.at)
		return e, err
	})
	if err != nil {
		return err
	}
	var all sync.WaitGroup
	for _, e := range due {
		all.Go(func() {
			if err := s.sendEvent(ctx, e); err != nil {
				slog.Warn("store not told, will try again", "store", e.store, "event", e.kind, "error", err)
				return
			}
			if _, err := s.pool.Exec(ctx, `UPDATE events SET next_at = NULL WHERE id = $1`, e.id); err != nil {
				slog.Error("worker", "error", err)
			}
		})
	}
	all.Wait()
	if len(due) == 20 { // more may be due: a busy hour must not wait for the next tick
		return s.sendEvents(ctx)
	}
	return nil
}

func (s *server) sendEvent(ctx context.Context, e event) error {
	if e.url == "" {
		return nil // the store no longer wants messages
	}
	var data any
	var err error
	if strings.HasPrefix(e.kind, "device.") {
		rows, qerr := s.pool.Query(ctx, `SELECT `+deviceColumns+` FROM devices WHERE id = $1`, e.object)
		if qerr != nil {
			return qerr
		}
		data, err = pgx.CollectExactlyOneRow(rows, scanDevice)
	} else {
		data, err = s.paymentBy(ctx, s.pool, `p.id = $1`, e.object)
	}
	if err != nil {
		return err
	}
	body, err := json.Marshal(map[string]any{"id": e.id, "type": e.kind, "store_id": e.store, "created_at": e.at.UTC(), "data": data})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, e.url, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("CocoPay-Signature", sign(s.webhookSecret(e.store), time.Now(), body))
	res, err := s.client.Do(req)
	if err != nil {
		return err
	}
	defer func() { _ = res.Body.Close() }()
	_, _ = io.CopyN(io.Discard, res.Body, 64<<10)
	if res.StatusCode/100 != 2 {
		return fmt.Errorf("answered %d", res.StatusCode)
	}
	return nil
}

// sign is "t=<unix time>,v1=<hex HMAC-SHA256 of "<time>.<body>">".
func sign(secret string, at time.Time, body []byte) string {
	t := strconv.FormatInt(at.Unix(), 10)
	h := hmac.New(sha256.New, []byte(secret))
	h.Write([]byte(t + "."))
	h.Write(body)
	return "t=" + t + ",v1=" + hex.EncodeToString(h.Sum(nil))
}
