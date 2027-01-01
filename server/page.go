package main

import (
	"context"
	"embed"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

//go:embed web
var web embed.FS

func servePage(file string) http.HandlerFunc {
	page, err := web.ReadFile(file)
	if err != nil {
		panic(err)
	}
	return func(w http.ResponseWriter, _ *http.Request) {
		h := w.Header()
		h.Set("Content-Type", "text/html; charset=utf-8")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("X-Robots-Tag", "noindex")
		// The page is one file that talks only to this server: nothing else may load in it or frame it.
		h.Set("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; font-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
		_, _ = w.Write(page)
	}
}

func serveFont(w http.ResponseWriter, r *http.Request) {
	font, err := web.ReadFile("web/fonts/" + r.PathValue("file"))
	if err != nil {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "font/woff2")
	w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
	_, _ = w.Write(font)
}

// payView is all the customer's page knows.
type payView struct {
	Store     string    `json:"store"`
	Label     string    `json:"label"`
	Amount    int64     `json:"amount"`
	Accounts  []account `json:"accounts"`
	Contact   contact   `json:"contact"`
	ReturnURL string    `json:"return_url"`
	Status    string    `json:"status"`
	Opened    bool      `json:"opened"`
	// How long is left, in seconds: the customer's clock may be wrong.
	SecondsLeft int    `json:"seconds_left"`
	LastClaim   string `json:"last_claim"`
	TriesLeft   int    `json:"tries_left"`
}

func (s *server) view(ctx context.Context, q querier, p payment) (payView, error) {
	v := payView{Label: p.Label, Amount: p.Amount, Accounts: p.Accounts, Contact: p.Contact, ReturnURL: p.ReturnURL, Status: p.Status,
		Opened: p.Deadline != nil, TriesLeft: maxClaims - len(p.Claims)}
	if p.Deadline != nil {
		v.SecondsLeft = max(0, int(time.Until(*p.Deadline).Seconds()))
	}
	if len(p.Claims) > 0 {
		v.LastClaim = p.Claims[len(p.Claims)-1]
	}
	err := q.QueryRow(ctx, `SELECT name FROM stores WHERE id = $1`, p.StoreID).Scan(&v.Store)
	return v, err
}

// shortcut: the page asks every 3 seconds while it is open (one indexed read); use LISTEN and a
// stream when thousands of customers pay at the same moment.
func (s *server) payInfo(w http.ResponseWriter, r *http.Request) {
	p, err := s.paymentBy(r.Context(), s.pool, `p.token = $1`, r.PathValue("token"))
	var v payView
	if err == nil {
		v, err = s.view(r.Context(), s.pool, p)
	}
	send(w, v, err)
}

// onPage runs fn on the locked payment of the link.
func (s *server) onPage(w http.ResponseWriter, r *http.Request, fn func(tx pgx.Tx, p *payment) error) {
	var store uuid.UUID
	var v payView
	err := s.pool.QueryRow(r.Context(), `SELECT store_id FROM payments WHERE token = $1`, r.PathValue("token")).Scan(&store)
	if err == nil {
		err = s.inStore(r.Context(), store, func(tx pgx.Tx) error {
			p, err := s.paymentBy(r.Context(), tx, `p.token = $1`, r.PathValue("token"))
			if err != nil {
				return err
			}
			if err := fn(tx, &p); err != nil {
				return err
			}
			v, err = s.view(r.Context(), tx, p)
			return err
		})
	}
	send(w, v, err)
}

// payOpen starts the countdown. The page calls it from its script, so a link preview does not.
func (s *server) payOpen(w http.ResponseWriter, r *http.Request) {
	s.onPage(w, r, func(tx pgx.Tx, p *payment) error { return s.open(r.Context(), tx, p) })
}

func (s *server) payClaim(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Last4 string `json:"last4"`
	}
	if err := read(r, &in); err != nil {
		fail(w, err)
		return
	}
	s.onPage(w, r, func(tx pgx.Tx, p *payment) error { return s.claim(r.Context(), tx, p, in.Last4) })
}

// payRetry starts a new countdown after one ended. The numbers written before still count.
func (s *server) payRetry(w http.ResponseWriter, r *http.Request) {
	s.onPage(w, r, func(tx pgx.Tx, p *payment) error {
		if p.Status != "failed" {
			return nil
		}
		if len(p.Claims) >= maxClaims {
			return apiError{http.StatusConflict, "no_tries", "No tries are left for this payment."}
		}
		return s.startCountdown(r.Context(), tx, p)
	})
}
