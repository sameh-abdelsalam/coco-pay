package main

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// maxClaims is how many different numbers a customer may write for one payment. Four digits can be
// guessed, so trying again after the countdown does not give new ones.
const maxClaims = 3

type account struct {
	Type  string `json:"type"` // wallet, instapay or bank
	Value string `json:"value"`
	Name  string `json:"name,omitempty"` // who the money goes to, or the bank's name
}

type contact struct {
	Phone    string `json:"phone,omitempty"`
	WhatsApp string `json:"whatsapp,omitempty"` // international, digits only: 201000000000
}

type paymentInput struct {
	Reference string    `json:"reference"` // the order in the store's own system, one payment each
	Label     string    `json:"label"`     // what the customer sees, the reference when left out
	Amount    int64     `json:"amount"`    // piasters
	Accounts  []account `json:"accounts"`
	Contact   contact   `json:"contact"`
	ReturnURL string    `json:"return_url"`
	ValidFor  int       `json:"valid_for"` // seconds until the link closes, a day when left out
	// Since is when the order was made, when that was before this request: money that came before it
	// is for something else. Now when left out.
	Since time.Time `json:"since"`
}

type payment struct {
	ID        uuid.UUID  `json:"id"`
	StoreID   uuid.UUID  `json:"store_id"`
	Reference string     `json:"reference"`
	Label     string     `json:"label"`
	Amount    int64      `json:"amount"`
	Accounts  []account  `json:"accounts"`
	Contact   contact    `json:"contact"`
	ReturnURL string     `json:"return_url"`
	Status    string     `json:"status"` // pending, paid, failed, cancelled or expired
	Claims    []string   `json:"claims"`
	PayURL    string     `json:"pay_url"`
	Deadline  *time.Time `json:"deadline"`
	ExpiresAt time.Time  `json:"expires_at"`
	PaidAt    *time.Time `json:"paid_at"`
	PaidBy    string     `json:"paid_by"`  // auto, or who confirmed it by hand
	Transfer  *transfer  `json:"transfer"` // what paid it
	CreatedAt time.Time  `json:"created_at"`
	token     string
}

// A countdown that ended is a failed payment even before the worker writes it down.
const paymentColumns = `p.id, p.store_id, p.reference, p.label, p.amount, p.accounts, p.contact, p.return_url,
	CASE WHEN p.status IN ('pending', 'failed') AND p.expires_at <= NOW() THEN 'expired'
	     WHEN p.status = 'pending' AND p.deadline <= NOW() THEN 'failed' ELSE p.status END,
	p.claims, p.deadline, p.expires_at, p.paid_at, p.paid_by, p.created_at, p.token`

type querier interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

// paymentBy reads one payment; where uses $1, $2...
func (s *server) paymentBy(ctx context.Context, q querier, where string, args ...any) (payment, error) {
	var p payment
	var accounts, contact []byte
	err := q.QueryRow(ctx, `SELECT `+paymentColumns+` FROM payments p WHERE `+where, args...).Scan(&p.ID, &p.StoreID, &p.Reference, &p.Label, &p.Amount,
		&accounts, &contact, &p.ReturnURL, &p.Status, &p.Claims, &p.Deadline, &p.ExpiresAt, &p.PaidAt, &p.PaidBy, &p.CreatedAt, &p.token)
	if err != nil {
		return p, err
	}
	if err := errors.Join(json.Unmarshal(accounts, &p.Accounts), json.Unmarshal(contact, &p.Contact)); err != nil {
		return p, err
	}
	p.PayURL = s.cfg.publicURL + "/p/" + p.token
	p.Deadline, p.PaidAt, p.ExpiresAt, p.CreatedAt = timePtr(p.Deadline), timePtr(p.PaidAt), p.ExpiresAt.UTC(), p.CreatedAt.UTC()
	if p.Status == "paid" {
		t, err := scanTransfer(q.QueryRow(ctx, `SELECT `+transferColumns+` FROM transfers t LEFT JOIN payments p ON p.id = t.payment_id WHERE t.payment_id = $1`, p.ID))
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return p, err
		}
		if err == nil {
			p.Transfer = &t
		}
	}
	return p, nil
}

func (in *paymentInput) check() error {
	in.Reference, in.Label = strings.TrimSpace(in.Reference), strings.TrimSpace(in.Label)
	if in.Label == "" {
		in.Label = in.Reference
	}
	if in.ValidFor == 0 {
		in.ValidFor = 24 * 60 * 60
	}
	switch {
	case in.Reference == "" || len(in.Reference) > 100:
		return invalid("reference must be 1 to 100 characters.")
	case len([]rune(in.Label)) > 100:
		return invalid("label must be 100 characters or less.")
	case in.Amount < 1 || in.Amount > 100_000_000_00:
		return invalid("amount must be a whole number of piasters, 1 or more.")
	case len(in.Accounts) == 0 || len(in.Accounts) > 10:
		return invalid("accounts must hold 1 to 10 accounts.")
	case in.ReturnURL != "" && !webURL(in.ReturnURL):
		return invalid("return_url must be a full http or https address.")
	case in.ValidFor < 60 || in.ValidFor > 90*24*60*60:
		return invalid("valid_for must be 60 seconds to 90 days.")
	case !phoneLike(in.Contact.Phone) || !phoneLike(in.Contact.WhatsApp):
		return invalid("contact numbers hold digits only, with + at the start if needed.")
	}
	for i := range in.Accounts {
		a := &in.Accounts[i]
		a.Value = strings.TrimSpace(a.Value)
		if a.Type != "wallet" && a.Type != "instapay" && a.Type != "bank" {
			return invalid("an account's type is wallet, instapay or bank.")
		}
		if a.Value == "" || len([]rune(a.Value)) > 100 || len([]rune(a.Name)) > 100 {
			return invalid("an account's value must be 1 to 100 characters.")
		}
	}
	return nil
}

func phoneLike(s string) bool {
	s = strings.TrimPrefix(s, "+")
	return len(s) <= 15 && strings.Trim(s, "0123456789") == ""
}

// createPayment makes the payment of an order. The same reference again changes the one that is
// there (the order's amount changed), and leaves a paid one as it is.
func (s *server) createPayment(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	var in paymentInput
	err := read(r, &in)
	if err == nil {
		err = in.check()
	}
	if err != nil {
		fail(w, err)
		return
	}
	accounts, _ := json.Marshal(in.Accounts)
	contact, _ := json.Marshal(in.Contact)
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	since := time.Now()
	if !in.Since.IsZero() && in.Since.Before(since) {
		since = in.Since
	}
	var p payment
	err = s.inStore(r.Context(), store, func(tx pgx.Tx) error {
		_, err := tx.Exec(r.Context(), `INSERT INTO payments (id, store_id, token, reference, label, amount, accounts, contact, return_url, expires_at, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, NOW() + make_interval(secs => $10), $11)
			ON CONFLICT (store_id, reference) DO UPDATE SET label = EXCLUDED.label, amount = EXCLUDED.amount, accounts = EXCLUDED.accounts,
				contact = EXCLUDED.contact, return_url = EXCLUDED.return_url, expires_at = EXCLUDED.expires_at,
				status = CASE WHEN payments.status = 'cancelled' THEN 'pending' ELSE payments.status END,
				deadline = CASE WHEN payments.status = 'cancelled' THEN NULL ELSE payments.deadline END
			WHERE payments.status <> 'paid'`,
			uuid.New(), store, base64.RawURLEncoding.EncodeToString(b), in.Reference, in.Label, in.Amount, accounts, contact, in.ReturnURL, in.ValidFor, since)
		if err != nil {
			return err
		}
		if p, err = s.paymentBy(r.Context(), tx, `p.store_id = $1 AND p.reference = $2`, store, in.Reference); err != nil {
			return err
		}
		return s.settle(r.Context(), tx, &p)
	})
	send(w, p, err)
}

func (s *server) getPayment(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	id, err := pathID(r)
	var p payment
	if err == nil {
		p, err = s.paymentBy(r.Context(), s.pool, `p.store_id = $1 AND p.id = $2`, store, id)
	}
	send(w, p, err)
}

// change runs fn on a locked payment of the store and answers with it.
func (s *server) change(w http.ResponseWriter, r *http.Request, store uuid.UUID, fn func(tx pgx.Tx, p *payment) error) {
	id, err := pathID(r)
	var p payment
	if err == nil {
		err = s.inStore(r.Context(), store, func(tx pgx.Tx) error {
			var err error
			if p, err = s.paymentBy(r.Context(), tx, `p.store_id = $1 AND p.id = $2`, store, id); err != nil {
				return err
			}
			return fn(tx, &p)
		})
	}
	send(w, p, err)
}

func (s *server) claimPayment(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	var in struct {
		Last4 string `json:"last4"`
	}
	if err := read(r, &in); err != nil {
		fail(w, err)
		return
	}
	s.change(w, r, store, func(tx pgx.Tx, p *payment) error { return s.claim(r.Context(), tx, p, in.Last4) })
}

// confirmPayment is the merchant's own word that the money arrived. With transfer, that transfer is
// used up and pays nothing else.
func (s *server) confirmPayment(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	var in struct {
		By       string `json:"by"`
		Transfer string `json:"transfer"`
	}
	err := read(r, &in)
	if err == nil && (strings.TrimSpace(in.By) == "" || len([]rune(in.By)) > 80) {
		err = invalid("by is who confirmed it, 1 to 80 characters.")
	}
	if err != nil {
		fail(w, err)
		return
	}
	s.change(w, r, store, func(tx pgx.Tx, p *payment) error {
		if p.Status == "paid" {
			return nil
		}
		return s.pay(r.Context(), tx, p, in.Transfer, strings.TrimSpace(in.By))
	})
}

func (s *server) cancelPayment(w http.ResponseWriter, r *http.Request, store uuid.UUID) {
	s.change(w, r, store, func(tx pgx.Tx, p *payment) error {
		if p.Status == "paid" {
			return apiError{http.StatusConflict, "paid", "The payment is paid already."}
		}
		p.Status = "cancelled"
		_, err := tx.Exec(r.Context(), `UPDATE payments SET status = 'cancelled' WHERE id = $1`, p.ID)
		return err
	})
}

// open starts the countdown, the first time only.
func (s *server) open(ctx context.Context, tx pgx.Tx, p *payment) error {
	if p.Status != "pending" || p.Deadline != nil {
		return nil
	}
	return s.startCountdown(ctx, tx, p)
}

func (s *server) startCountdown(ctx context.Context, tx pgx.Tx, p *payment) error {
	p.Status = "pending"
	return tx.QueryRow(ctx, `UPDATE payments SET status = 'pending', deadline = NOW() + make_interval(mins => (SELECT minutes FROM stores WHERE id = store_id))
		WHERE id = $1 RETURNING deadline`, p.ID).Scan(&p.Deadline)
}

// claim takes the last 4 digits the customer wrote, of the transaction number or of the mobile the
// money came from: the customer may not know which of the two the store's message holds. The message
// may come later, so a number that matches nothing yet waits for it; only a different number is a new try.
func (s *server) claim(ctx context.Context, tx pgx.Tx, p *payment, last4 string) error {
	last4 = digits(last4)
	if len(last4) < 4 {
		return invalid("last4 is the last 4 digits of the transaction number, or of the mobile the money came from.")
	}
	last4 = last4[len(last4)-4:]
	switch {
	case p.Status == "paid":
		return nil
	case p.Status == "failed":
		return apiError{http.StatusConflict, "time_over", "The time is over. Try again first."}
	case p.Status != "pending":
		return apiError{http.StatusConflict, "closed", "This payment is closed."}
	}
	if err := s.open(ctx, tx, p); err != nil {
		return err
	}
	if !slices.Contains(p.Claims, last4) {
		if len(p.Claims) >= maxClaims {
			return apiError{http.StatusConflict, "no_tries", "No tries are left for this payment."}
		}
		// Many unpaid orders of one amount, each with its own guesses, could catch someone else's
		// transfer: 100 of them in an hour can still take only one in 16.
		var waiting int
		if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM payments WHERE store_id = $1 AND amount = $2 AND status IN ('pending', 'failed')
			AND claims <> '{}' AND created_at > NOW() - INTERVAL '1 hour' AND id <> $3`, p.StoreID, p.Amount, p.ID).Scan(&waiting); err != nil {
			return err
		}
		if waiting >= 100 {
			return apiError{http.StatusTooManyRequests, "store_busy", "Too many unconfirmed payments of this amount. Contact the store."}
		}
		p.Claims = append(p.Claims, last4)
		if _, err := tx.Exec(ctx, `UPDATE payments SET claims = $2 WHERE id = $1`, p.ID, p.Claims); err != nil {
			return err
		}
	}
	return s.settle(ctx, tx, p)
}

// digits keeps the digits of s, Arabic ones turned into English.
func digits(s string) string {
	return strings.Map(func(r rune) rune {
		switch {
		case r >= '0' && r <= '9':
			return r
		case r >= '٠' && r <= '٩':
			return r - '٠' + '0'
		case r >= '۰' && r <= '۹':
			return r - '۰' + '0'
		}
		return -1
	}, s)
}

// fits says when a transfer may pay a payment by itself: the exact amount, one of the numbers the
// customer wrote (the transaction's or the sender's mobile), a message that came after the payment was
// asked for (10 minutes allow for a phone's clock; money from before is for something else), and not the second message about one transfer.
const fits = `p.store_id = t.store_id AND p.amount = t.amount AND (p.claims && t.last4 OR t.from_last4 = ANY(p.claims)) AND p.status IN ('pending', 'failed')
	AND p.expires_at > NOW() AND t.payment_id IS NULL AND NOT t.duplicate AND t.received_at >= p.created_at - INTERVAL '10 minutes'`

// settle pays the payment if a transfer that is here already fits it.
func (s *server) settle(ctx context.Context, tx pgx.Tx, p *payment) error {
	if p.Status == "paid" || len(p.Claims) == 0 {
		return nil
	}
	rows, err := tx.Query(ctx, `SELECT t.id FROM payments p JOIN transfers t ON `+fits+` WHERE p.id = $1 ORDER BY t.received_at`, p.ID)
	if err != nil {
		return err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return err
	}
	for _, id := range ids {
		paid, err := s.matchTransfer(ctx, tx, p.StoreID, id)
		if err != nil {
			return err
		}
		if paid == p.ID {
			*p, err = s.paymentBy(ctx, tx, `p.id = $1`, p.ID)
			return err
		}
	}
	return nil
}

// matchTransfer pays the one payment the transfer fits. Two that both fit are left for the store:
// nobody can tell whose money it is.
func (s *server) matchTransfer(ctx context.Context, tx pgx.Tx, store uuid.UUID, id string) (uuid.UUID, error) {
	// The money of a payment the merchant confirmed by hand before its message came: it is used up
	// there, or it would pay a second one. A mobile is the same in every transfer of one customer, so by
	// it only a message from before that confirmation counts, never the customer's next order.
	if _, err := tx.Exec(ctx, `UPDATE transfers SET payment_id = (SELECT p.id FROM payments p WHERE p.store_id = transfers.store_id AND p.status = 'paid'
			AND p.amount = transfers.amount AND (p.claims && transfers.last4 OR (transfers.from_last4 = ANY(p.claims) AND transfers.received_at <= p.paid_at + INTERVAL '10 minutes')) AND transfers.received_at >= p.created_at - INTERVAL '10 minutes'
			AND NOT EXISTS (SELECT 1 FROM transfers u WHERE u.payment_id = p.id) ORDER BY p.created_at LIMIT 1)
		WHERE store_id = $1 AND id = $2 AND payment_id IS NULL AND NOT duplicate`, store, id); err != nil {
		return uuid.Nil, err
	}
	rows, err := tx.Query(ctx, `SELECT p.id FROM transfers t JOIN payments p ON `+fits+` WHERE t.store_id = $1 AND t.id = $2 LIMIT 2`, store, id)
	if err != nil {
		return uuid.Nil, err
	}
	found, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil || len(found) != 1 {
		return uuid.Nil, err
	}
	return found[0], s.pay(ctx, tx, &payment{ID: found[0], StoreID: store}, id, "auto")
}

// pay is the only place a payment becomes paid. The caller holds the store's row.
func (s *server) pay(ctx context.Context, tx pgx.Tx, p *payment, transferID, by string) error {
	if transferID != "" {
		tag, err := tx.Exec(ctx, `UPDATE transfers SET payment_id = $3 WHERE store_id = $1 AND id = $2 AND payment_id IS NULL`, p.StoreID, transferID, p.ID)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return apiError{http.StatusConflict, "transfer_used", "That transfer is not here, or paid another payment."}
		}
	}
	if _, err := tx.Exec(ctx, `UPDATE payments SET status = 'paid', paid_at = NOW(), paid_by = $2 WHERE id = $1`, p.ID, by); err != nil {
		return err
	}
	if err := addEvent(ctx, tx, p.StoreID, "payment.paid", p.ID); err != nil {
		return err
	}
	var err error
	*p, err = s.paymentBy(ctx, tx, `p.id = $1`, p.ID)
	return err
}
