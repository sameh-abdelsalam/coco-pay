package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// No characters that read alike, so a code can be read aloud.
const codeLetters = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"

// createPairCode gives a code that links one phone, once, within 10 minutes. link is what the QR
// holds: the app reads it, and a camera opens it as a page with a button that opens the app.
func (s *server) createPairCode(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	code := make([]byte, 10)
	for i := range code {
		for {
			b := make([]byte, 1)
			_, _ = rand.Read(b)
			if int(b[0]) < 256-256%len(codeLetters) {
				code[i] = codeLetters[int(b[0])%len(codeLetters)]
				break
			}
		}
	}
	var expires time.Time
	err := s.pool.QueryRow(r.Context(), `INSERT INTO pair_codes (code_hash, store_id, expires_at) SELECT $1, id, NOW() + INTERVAL '10 minutes' FROM stores WHERE id = $2 RETURNING expires_at`,
		hashOf(string(code)), store).Scan(&expires)
	send(w, map[string]any{"code": string(code), "link": s.cfg.publicURL + "/pair#" + string(code), "expires_at": expires.UTC()}, err)
}

var errBadCode = apiError{http.StatusNotFound, "bad_code", "The code is wrong, used, or older than 10 minutes."}

func cleanCode(s string) []byte { return hashOf(strings.ToUpper(strings.TrimSpace(s))) }

// checkPairCode says whose code it is, so the app can ask before it links.
func (s *server) checkPairCode(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Code string `json:"code"`
	}
	err := read(r, &in)
	var name string
	if err == nil {
		err = s.pool.QueryRow(r.Context(), `SELECT s.name FROM pair_codes c JOIN stores s ON s.id = c.store_id WHERE c.code_hash = $1 AND c.expires_at > NOW()`,
			cleanCode(in.Code)).Scan(&name)
		if err == pgx.ErrNoRows {
			err = errBadCode
		}
	}
	send(w, map[string]string{"store": name}, err)
}

const maxPhones = 20

func (s *server) pair(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Code string `json:"code"`
		Name string `json:"name"`
	}
	if err := read(r, &in); err != nil {
		fail(w, err)
		return
	}
	in.Name = strings.TrimSpace(in.Name)
	if in.Name == "" || len([]rune(in.Name)) > 80 {
		fail(w, invalid("name is the phone's name, 1 to 80 characters."))
		return
	}
	id := uuid.New()
	key, hash := newKey("dk", id)
	var store uuid.UUID
	var storeName string
	err := pgx.BeginFunc(r.Context(), s.pool, func(tx pgx.Tx) error {
		err := tx.QueryRow(r.Context(), `DELETE FROM pair_codes WHERE code_hash = $1 AND expires_at > NOW() RETURNING store_id`, cleanCode(in.Code)).Scan(&store)
		if err == pgx.ErrNoRows {
			return errBadCode
		}
		if err != nil {
			return err
		}
		var live int
		if err := tx.QueryRow(r.Context(), `SELECT s.name, (SELECT COUNT(*) FROM devices WHERE store_id = s.id AND removed_at IS NULL) FROM stores s WHERE s.id = $1`,
			store).Scan(&storeName, &live); err != nil {
			return err
		}
		if live >= maxPhones {
			return apiError{http.StatusConflict, "too_many_phones", "The store has 20 linked phones. Remove an old one first."}
		}
		if _, err := tx.Exec(r.Context(), `INSERT INTO devices (id, store_id, name, key_hash) VALUES ($1, $2, $3, $4)`, id, store, in.Name, hash); err != nil {
			return err
		}
		return addEvent(r.Context(), tx, store, "device.changed", id)
	})
	send(w, map[string]any{"id": id, "key": key, "store": storeName}, err)
}

type deviceView struct {
	ID         uuid.UUID       `json:"id"`
	StoreID    uuid.UUID       `json:"store_id"`
	Name       string          `json:"name"`
	Health     json.RawMessage `json:"health"`
	CreatedAt  time.Time       `json:"created_at"`
	LastSeenAt time.Time       `json:"last_seen_at"`
	Removed    bool            `json:"removed"`
}

const deviceColumns = `id, store_id, name, health, created_at, last_seen_at, removed_at IS NOT NULL`

func scanDevice(row pgx.CollectableRow) (deviceView, error) {
	var d deviceView
	err := row.Scan(&d.ID, &d.StoreID, &d.Name, &d.Health, &d.CreatedAt, &d.LastSeenAt, &d.Removed)
	d.CreatedAt, d.LastSeenAt = d.CreatedAt.UTC(), d.LastSeenAt.UTC()
	return d, err
}

func (s *server) listDevices(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	rows, err := s.pool.Query(r.Context(), `SELECT `+deviceColumns+` FROM devices WHERE store_id = $1 AND removed_at IS NULL ORDER BY created_at DESC`, store)
	var list []deviceView
	if err == nil {
		list, err = pgx.CollectRows(rows, scanDevice)
	}
	send(w, map[string]any{"data": list}, err)
}

func (s *server) removeDevice(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	id, err := pathID(r)
	if err == nil {
		err = s.removePhone(r.Context(), phone{id: id, store: store})
	}
	send(w, map[string]bool{"removed": err == nil}, err)
}

func (s *server) unpair(w http.ResponseWriter, r *http.Request, d phone) {
	err := s.removePhone(r.Context(), d)
	send(w, map[string]bool{"removed": err == nil}, err)
}

func (s *server) removePhone(ctx context.Context, d phone) error {
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `UPDATE devices SET removed_at = NOW() WHERE store_id = $1 AND id = $2 AND removed_at IS NULL`, d.store, d.id)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return errNotFound
		}
		return addEvent(ctx, tx, d.store, "device.changed", d.id)
	})
}

// putHealth is the phone's report, at every change of its setup and every 15 minutes: it also keeps the phone from being silent.
func (s *server) putHealth(w http.ResponseWriter, r *http.Request, d phone) {
	var in struct {
		AppVersion string `json:"app_version"`
		SMS        bool   `json:"sms"`     // may read messages
		Senders    int    `json:"senders"` // how many senders it reads
		Waiting    int    `json:"waiting"` // read, not sent yet
		Unclear    int    `json:"unclear"` // money came in, the amount or the number is not clear
	}
	err := read(r, &in)
	if err == nil && len(in.AppVersion) > 40 {
		err = invalid("app_version is too long.")
	}
	if err == nil {
		raw, _ := json.Marshal(in)
		err = pgx.BeginFunc(r.Context(), s.pool, func(tx pgx.Tx) error {
			tag, err := tx.Exec(r.Context(), `UPDATE devices SET health = $2 WHERE id = $1 AND health <> $2`, d.id, raw)
			if err != nil || tag.RowsAffected() == 0 {
				return err
			}
			return addEvent(r.Context(), tx, d.store, "device.changed", d.id)
		})
	}
	send(w, map[string]bool{"saved": err == nil}, err)
}

type transfer struct {
	ID         string     `json:"id"`
	Amount     int64      `json:"amount"`
	Last4      []string   `json:"last4"`
	FromLast4  string     `json:"from_last4"` // of the mobile the money came from, empty when the message has none
	Sender     string     `json:"sender"`
	ReceivedAt time.Time  `json:"received_at"`
	Duplicate  bool       `json:"duplicate"`  // a second message about one transfer: pays nothing by itself
	PaymentID  *uuid.UUID `json:"payment_id"` // what it paid, null when nothing
	Reference  string     `json:"reference"`  // that payment's reference and label
	Label      string     `json:"label"`
}

const transferColumns = `t.id, t.amount, t.last4, t.from_last4, t.sender, t.received_at, t.duplicate, t.payment_id, COALESCE(p.reference, ''), COALESCE(p.label, '')`

func scanTransfer(row pgx.Row) (transfer, error) {
	var t transfer
	err := row.Scan(&t.ID, &t.Amount, &t.Last4, &t.FromLast4, &t.Sender, &t.ReceivedAt, &t.Duplicate, &t.PaymentID, &t.Reference, &t.Label)
	t.ReceivedAt = t.ReceivedAt.UTC()
	return t, err
}

func (s *server) transfers(w http.ResponseWriter, r *http.Request, where string, id uuid.UUID) {
	rows, err := s.pool.Query(r.Context(), `SELECT `+transferColumns+` FROM transfers t LEFT JOIN payments p ON p.id = t.payment_id WHERE `+where+` ORDER BY t.received_at DESC LIMIT 200`, id)
	var list []transfer
	if err == nil {
		list, err = pgx.CollectRows(rows, func(row pgx.CollectableRow) (transfer, error) { return scanTransfer(row) })
	}
	send(w, map[string]any{"data": list}, err)
}

func (s *server) listTransfers(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	s.transfers(w, r, `t.store_id = $1`, store)
}

func (s *server) deviceTransfers(w http.ResponseWriter, r *http.Request, d phone) {
	s.transfers(w, r, `t.device_id = $1`, d.id)
}

// addTransfer takes what the phone read from one message. The same message again (sent twice, a
// second phone, the app installed again) is the same transfer and changes nothing.
func (s *server) addTransfer(w http.ResponseWriter, r *http.Request, d phone) {
	var in struct {
		ID         string    `json:"id"`
		Amount     int64     `json:"amount"`
		Last4      []string  `json:"last4"`
		FromLast4  string    `json:"from_last4"`
		Sender     string    `json:"sender"`
		ReceivedAt time.Time `json:"received_at"`
	}
	err := read(r, &in)
	if err == nil {
		switch {
		case len(in.ID) < 16 || len(in.ID) > 64:
			err = invalid("id must be 16 to 64 characters, made from the message itself.")
		case in.Amount < 1 || in.Amount > 100_000_000_00:
			err = invalid("amount must be a whole number of piasters, 1 or more.")
		case len(in.Last4) == 0 || len(in.Last4) > 3:
			err = invalid("last4 must hold 1 to 3 numbers.")
		case in.FromLast4 != "" && (len(in.FromLast4) != 4 || digits(in.FromLast4) != in.FromLast4):
			err = invalid("from_last4 is 4 digits, or left out.")
		case strings.TrimSpace(in.Sender) == "" || len([]rune(in.Sender)) > 60:
			err = invalid("sender must be 1 to 60 characters.")
		case in.ReceivedAt.IsZero():
			err = invalid("received_at is missing.")
		}
		for _, n := range in.Last4 {
			if len(n) != 4 || digits(n) != n {
				err = invalid("each of last4 is 4 digits.")
			}
		}
	}
	if err != nil {
		fail(w, err)
		return
	}
	// A phone whose clock runs ahead must not make a message newer than now.
	if now := time.Now(); in.ReceivedAt.After(now) {
		in.ReceivedAt = now
	}
	var t transfer
	err = s.inStore(r.Context(), d.store, func(tx pgx.Tx) error {
		// The wallet and the bank may both write about one transfer. Without this, one transfer would
		// pay two orders of the same amount. The mobile says nothing here: one customer may pay twice.
		if _, err := tx.Exec(r.Context(), `INSERT INTO transfers (store_id, id, device_id, amount, last4, sender, received_at, from_last4, duplicate)
			SELECT $1, $2, $3, $4, $5::text[], $6, $7::timestamptz, $8, EXISTS (SELECT 1 FROM transfers WHERE store_id = $1 AND amount = $4 AND last4 && $5::text[]
				AND NOT duplicate AND received_at BETWEEN $7::timestamptz - INTERVAL '1 day' AND $7::timestamptz + INTERVAL '1 day')
			ON CONFLICT (store_id, id) DO NOTHING`,
			d.store, in.ID, d.id, in.Amount, in.Last4, in.Sender, in.ReceivedAt, in.FromLast4); err != nil {
			return err
		}
		if _, err := s.matchTransfer(r.Context(), tx, d.store, in.ID); err != nil {
			return err
		}
		var err error
		t, err = scanTransfer(tx.QueryRow(r.Context(), `SELECT `+transferColumns+` FROM transfers t LEFT JOIN payments p ON p.id = t.payment_id WHERE t.store_id = $1 AND t.id = $2`, d.store, in.ID))
		return err
	})
	send(w, t, err)
}
