package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log/slog"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type server struct {
	cfg    config
	pool   *pgxpool.Pool
	limits limiter
	client *http.Client
}

func newServer(cfg config, pool *pgxpool.Pool) *server {
	return &server{cfg: cfg, pool: pool, limits: limiter{seen: map[string]*window{}}, client: &http.Client{
		Timeout:       10 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
}

func (s *server) routes() http.Handler {
	m := http.NewServeMux()
	m.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		if err := s.pool.Ping(r.Context()); err != nil {
			fail(w, apiError{http.StatusServiceUnavailable, "database_down", "The database does not answer."})
			return
		}
		reply(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	// The server's owner.
	m.HandleFunc("POST /v1/stores", s.admin(s.createStore))
	m.HandleFunc("PUT /v1/stores/{id}", s.admin(s.putStore))
	m.HandleFunc("POST /v1/stores/{id}/key", s.admin(s.newStoreKey))
	m.HandleFunc("DELETE /v1/stores/{id}", s.admin(s.deleteStore))
	// A store.
	m.HandleFunc("POST /v1/pair-codes", s.store(s.createPairCode))
	m.HandleFunc("GET /v1/devices", s.store(s.listDevices))
	m.HandleFunc("DELETE /v1/devices/{id}", s.store(s.removeDevice))
	m.HandleFunc("POST /v1/payments", s.store(s.createPayment))
	m.HandleFunc("GET /v1/payments/{id}", s.store(s.getPayment))
	m.HandleFunc("POST /v1/payments/{id}/claim", s.store(s.claimPayment))
	m.HandleFunc("POST /v1/payments/{id}/confirm", s.store(s.confirmPayment))
	m.HandleFunc("POST /v1/payments/{id}/cancel", s.store(s.cancelPayment))
	m.HandleFunc("GET /v1/transfers", s.store(s.listTransfers))
	// The app.
	m.HandleFunc("POST /v1/device/pair/check", s.limited("pair", 10, s.checkPairCode))
	m.HandleFunc("POST /v1/device/pair", s.limited("pair", 10, s.pair))
	m.HandleFunc("POST /v1/device/transfers", s.device(s.addTransfer))
	m.HandleFunc("GET /v1/device/transfers", s.device(s.deviceTransfers))
	m.HandleFunc("PUT /v1/device/health", s.device(s.putHealth))
	m.HandleFunc("DELETE /v1/device", s.device(s.unpair))
	// The customer.
	m.HandleFunc("GET /v1/pay/{token}", s.limited("pay", 120, s.payInfo))
	m.HandleFunc("POST /v1/pay/{token}/open", s.limited("pay", 120, s.payOpen))
	m.HandleFunc("POST /v1/pay/{token}/claim", s.limited("claim", 10, s.payClaim))
	m.HandleFunc("POST /v1/pay/{token}/retry", s.limited("claim", 10, s.payRetry))
	m.HandleFunc("GET /p/{token}", servePage("web/pay.html"))
	m.HandleFunc("GET /pair", servePage("web/pair.html"))
	m.HandleFunc("GET /fonts/{file}", serveFont)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() {
			if p := recover(); p != nil {
				slog.Error("request", "path", r.Pattern, "panic", p)
				fail(w, errInternal)
			}
		}()
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Cache-Control", "no-store")
		r.Body = http.MaxBytesReader(w, r.Body, 64<<10)
		m.ServeHTTP(w, r)
	})
}

// apiError is an answer the caller can act on: the code is stable, the message is for people.
type apiError struct {
	status  int
	code    string
	message string
}

func (e apiError) Error() string { return e.message }

var (
	errInternal     = apiError{http.StatusInternalServerError, "internal", "Something went wrong on the server."}
	errUnauthorized = apiError{http.StatusUnauthorized, "unauthorized", "The key is wrong or no longer works."}
	errNotFound     = apiError{http.StatusNotFound, "not_found", "Not found."}
)

func invalid(message string) apiError {
	return apiError{http.StatusUnprocessableEntity, "invalid", message}
}

func reply(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func fail(w http.ResponseWriter, err error) {
	var e apiError
	switch {
	case errors.As(err, &e):
	case errors.Is(err, pgx.ErrNoRows):
		e = errNotFound
	default:
		if !errors.Is(err, context.Canceled) {
			slog.Error("request", "error", err)
		}
		e = errInternal
	}
	reply(w, e.status, map[string]any{"error": map[string]string{"code": e.code, "message": e.message}})
}

// send answers with v, or with what went wrong.
func send(w http.ResponseWriter, v any, err error) {
	if err != nil {
		fail(w, err)
		return
	}
	reply(w, http.StatusOK, v)
}

func read(r *http.Request, v any) error {
	if err := json.NewDecoder(r.Body).Decode(v); err != nil {
		return apiError{http.StatusBadRequest, "bad_json", "The body is not valid: " + err.Error()}
	}
	return nil
}

func pathID(r *http.Request) (uuid.UUID, error) {
	id, err := uuid.Parse(r.PathValue("id"))
	if err != nil {
		return id, errNotFound
	}
	return id, nil
}

func hashOf(secret string) []byte {
	h := sha256.Sum256([]byte(secret))
	return h[:]
}

// newKey makes a key that says whose it is, so it is found without searching: sk_<id>_<secret>.
// Only its hash is kept.
func newKey(prefix string, id uuid.UUID) (key string, hash []byte) {
	b := make([]byte, 32)
	_, _ = rand.Read(b) // never fails (Go 1.24)
	key = prefix + "_" + id.String() + "_" + base64.RawURLEncoding.EncodeToString(b)
	return key, hashOf(key)
}

// bearer reads the key of a request and the id inside it.
func bearer(r *http.Request, prefix string) (key string, id uuid.UUID, ok bool) {
	key = strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	rest, found := strings.CutPrefix(key, prefix+"_")
	if !found || len(rest) < 37 {
		return key, uuid.Nil, false
	}
	id, err := uuid.Parse(rest[:36])
	return key, id, err == nil
}

func (s *server) isAdmin(r *http.Request) bool {
	key := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	return subtle.ConstantTimeCompare(hashOf(key), hashOf(s.cfg.adminKey)) == 1
}

func (s *server) admin(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !s.isAdmin(r) {
			fail(w, errUnauthorized)
			return
		}
		next(w, r)
	}
}

type owned func(w http.ResponseWriter, r *http.Request, id uuid.UUID)

// store lets in a store's own key, or the admin key with the store's id in X-Store.
func (s *server) store(next owned) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if s.isAdmin(r) {
			id, err := uuid.Parse(r.Header.Get("X-Store"))
			if err != nil {
				fail(w, apiError{http.StatusBadRequest, "no_store", "Send the store's id in X-Store."})
				return
			}
			next(w, r, id)
			return
		}
		key, id, ok := bearer(r, "sk")
		var hash []byte
		if ok {
			if err := s.pool.QueryRow(r.Context(), `SELECT key_hash FROM stores WHERE id = $1`, id).Scan(&hash); err != nil && !errors.Is(err, pgx.ErrNoRows) {
				fail(w, err)
				return
			}
		}
		if hash == nil || subtle.ConstantTimeCompare(hash, hashOf(key)) != 1 {
			fail(w, errUnauthorized)
			return
		}
		next(w, r, id)
	}
}

type phone struct{ id, store uuid.UUID }

// device lets in a linked phone, and marks it as seen (once a minute at most).
func (s *server) device(next func(w http.ResponseWriter, r *http.Request, d phone)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		key, id, ok := bearer(r, "dk")
		if !ok {
			fail(w, errUnauthorized)
			return
		}
		d := phone{id: id}
		var hash []byte
		err := s.pool.QueryRow(r.Context(), `SELECT store_id, key_hash FROM devices WHERE id = $1 AND removed_at IS NULL`, id).Scan(&d.store, &hash)
		if errors.Is(err, pgx.ErrNoRows) || (err == nil && subtle.ConstantTimeCompare(hash, hashOf(key)) != 1) {
			err = errUnauthorized
		}
		if err == nil {
			_, err = s.pool.Exec(r.Context(), `UPDATE devices SET last_seen_at = NOW(), silent_at = NULL
				WHERE id = $1 AND (silent_at IS NOT NULL OR last_seen_at < NOW() - INTERVAL '1 minute')`, id)
		}
		if err != nil {
			fail(w, err)
			return
		}
		next(w, r, d)
	}
}

// limiter counts requests in windows of a minute.
// shortcut: counted in this process only, move it to the database when several copies run.
type limiter struct {
	mu    sync.Mutex
	seen  map[string]*window
	swept time.Time
}

type window struct {
	n     int
	until time.Time
}

func (l *limiter) allow(key string, limit int) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	if now.Sub(l.swept) > time.Minute {
		for k, w := range l.seen {
			if now.After(w.until) {
				delete(l.seen, k)
			}
		}
		l.swept = now
	}
	w := l.seen[key]
	if w == nil || now.After(w.until) {
		w = &window{until: now.Add(time.Minute)}
		l.seen[key] = w
	}
	w.n++
	return w.n <= limit
}

// limited is for the routes anyone can reach. Many phones share one address on mobile networks, so
// the page's limits count the address with the payment.
func (s *server) limited(name string, limit int, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		ip, _, _ := net.SplitHostPort(r.RemoteAddr)
		if s.cfg.trustProxy && r.Header.Get("X-Real-IP") != "" {
			ip = r.Header.Get("X-Real-IP")
		}
		if !s.limits.allow(name+" "+ip+" "+r.PathValue("token"), limit) || !s.limits.allow(name+" "+ip, limit*20) {
			fail(w, apiError{http.StatusTooManyRequests, "slow_down", "Too many requests. Try again in a minute."})
			return
		}
		next(w, r)
	}
}
