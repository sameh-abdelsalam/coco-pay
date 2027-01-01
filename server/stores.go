package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/google/uuid"
)

type storeInput struct {
	Name       string `json:"name"`
	WebhookURL string `json:"webhook_url"`
	Minutes    int    `json:"minutes"` // the countdown of the payment page, 10 when left out
}

type storeView struct {
	ID            uuid.UUID `json:"id"`
	Name          string    `json:"name"`
	WebhookURL    string    `json:"webhook_url"`
	Minutes       int       `json:"minutes"`
	WebhookSecret string    `json:"webhook_secret"`
	Key           string    `json:"key,omitempty"` // shown once, when it is made
}

// webhookSecret signs the messages to one store. It is worked out from the server's secret, so it
// is never stored.
func (s *server) webhookSecret(store uuid.UUID) string {
	h := hmac.New(sha256.New, []byte(s.cfg.secretKey))
	h.Write([]byte("webhook:" + store.String()))
	return hex.EncodeToString(h.Sum(nil))
}

func (s *server) createStore(w http.ResponseWriter, r *http.Request) {
	id := uuid.New()
	v, err := s.saveStore(r, id)
	if err == nil {
		v.Key, err = s.setKey(r, id)
	}
	send(w, v, err)
}

// putStore makes the store or changes it, so a platform can use its own store ids and send it again.
func (s *server) putStore(w http.ResponseWriter, r *http.Request) {
	id, err := pathID(r)
	if err != nil {
		fail(w, err)
		return
	}
	v, err := s.saveStore(r, id)
	send(w, v, err)
}

func (s *server) saveStore(r *http.Request, id uuid.UUID) (storeView, error) {
	var in storeInput
	if err := read(r, &in); err != nil {
		return storeView{}, err
	}
	in.Name = strings.TrimSpace(in.Name)
	if in.Minutes == 0 {
		in.Minutes = 10
	}
	switch {
	case in.Name == "" || len([]rune(in.Name)) > 80:
		return storeView{}, invalid("name must be 1 to 80 characters.")
	case in.Minutes < 1 || in.Minutes > 120:
		return storeView{}, invalid("minutes must be 1 to 120.")
	case in.WebhookURL != "" && !webURL(in.WebhookURL):
		return storeView{}, invalid("webhook_url must be a full http or https address.")
	}
	_, err := s.pool.Exec(r.Context(), `INSERT INTO stores (id, name, webhook_url, minutes) VALUES ($1, $2, $3, $4)
		ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, webhook_url = EXCLUDED.webhook_url, minutes = EXCLUDED.minutes`,
		id, in.Name, in.WebhookURL, in.Minutes)
	return storeView{ID: id, Name: in.Name, WebhookURL: in.WebhookURL, Minutes: in.Minutes, WebhookSecret: s.webhookSecret(id)}, err
}

func webURL(s string) bool {
	u, err := url.Parse(s)
	return err == nil && u.Host != "" && (u.Scheme == "https" || u.Scheme == "http") && len(s) <= 500
}

// newStoreKey gives the store a new key; the old one stops at once.
func (s *server) newStoreKey(w http.ResponseWriter, r *http.Request) {
	id, err := pathID(r)
	var key string
	if err == nil {
		key, err = s.setKey(r, id)
	}
	send(w, map[string]string{"key": key}, err)
}

func (s *server) setKey(r *http.Request, id uuid.UUID) (string, error) {
	key, hash := newKey("sk", id)
	tag, err := s.pool.Exec(r.Context(), `UPDATE stores SET key_hash = $2 WHERE id = $1`, id, hash)
	if err == nil && tag.RowsAffected() == 0 {
		err = errNotFound
	}
	return key, err
}

// deleteStore removes the store with its phones, payments and transfers.
func (s *server) deleteStore(w http.ResponseWriter, r *http.Request) {
	id, err := pathID(r)
	if err == nil {
		_, err = s.pool.Exec(r.Context(), `DELETE FROM stores WHERE id = $1`, id)
	}
	send(w, map[string]bool{"deleted": err == nil}, err)
}

func timePtr(t *time.Time) *time.Time {
	if t == nil {
		return nil
	}
	u := t.UTC()
	return &u
}
