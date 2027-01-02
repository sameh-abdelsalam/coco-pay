package main

import (
	"context"
	"io"
	"net"
	"net/http"
	"testing"
	"time"
)

// A request that is being answered when the server is told to stop still gets its answer.
func TestStopFinishesRequests(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	srv := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		stop()
		time.Sleep(300 * time.Millisecond)
		_, _ = io.WriteString(w, "paid")
	})}
	stopped := make(chan time.Time, 1)
	go func() {
		if err := serve(ctx, srv, ln); err != nil {
			t.Error(err)
		}
		stopped <- time.Now()
	}()
	res, err := http.Get("http://" + ln.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = res.Body.Close() }()
	body, err := io.ReadAll(res.Body)
	answered := time.Now()
	if err != nil || string(body) != "paid" {
		t.Fatalf("got %q, %v", body, err)
	}
	// Without the wait, serve returns at once, about 300 ms before the answer.
	if at := <-stopped; at.Before(answered.Add(-100 * time.Millisecond)) {
		t.Fatal("the server stopped before the request was answered")
	}
}
