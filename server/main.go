// CoCo Pay server: payment requests, the customer's payment page, and matching them with the
// transfers the app reads on the merchant's phone. One binary and a PostgreSQL database.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type config struct {
	databaseURL string
	adminKey    string // creates stores, and may act for any of them (X-Store)
	secretKey   string // signs the messages to the stores
	publicURL   string // where customers and phones reach this server, no slash at the end
	addr        string
	trustProxy  bool // the visitor's address is in X-Real-IP, set by our own proxy
}

func loadConfig() (config, error) {
	c := config{
		databaseURL: os.Getenv("DATABASE_URL"),
		adminKey:    os.Getenv("ADMIN_KEY"),
		secretKey:   os.Getenv("SECRET_KEY"),
		publicURL:   strings.TrimRight(os.Getenv("PUBLIC_URL"), "/"),
		addr:        os.Getenv("ADDR"),
		trustProxy:  os.Getenv("TRUST_PROXY") == "on",
	}
	if c.addr == "" {
		c.addr = ":8080"
	}
	u, err := url.Parse(c.publicURL)
	switch {
	case c.databaseURL == "":
		return c, errors.New("DATABASE_URL is missing")
	case len(c.adminKey) < 32 || len(c.secretKey) < 32:
		return c, errors.New("ADMIN_KEY and SECRET_KEY must be 32 characters or more (openssl rand -hex 32)")
	case err != nil || u.Host == "" || (u.Scheme != "https" && u.Scheme != "http"):
		return c, errors.New("PUBLIC_URL must be a full address, like https://pay.example.com")
	}
	return c, nil
}

// openPool: a store's requests wait for each other on its row, each holding a connection, so the
// library's own few (one a processor) would let one busy store stop the others.
func openPool(ctx context.Context, url string) (*pgxpool.Pool, error) {
	cfg, err := pgxpool.ParseConfig(url)
	if err != nil {
		return nil, err
	}
	if !strings.Contains(url, "pool_max_conns") {
		cfg.MaxConns = 20
	}
	return pgxpool.NewWithConfig(ctx, cfg)
}

func main() {
	slog.SetDefault(slog.New(slog.NewJSONHandler(os.Stderr, nil)))
	cfg, err := loadConfig()
	if err != nil {
		slog.Error("settings", "error", err)
		os.Exit(1)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	pool, err := openPool(ctx, cfg.databaseURL)
	if err == nil {
		err = migrate(ctx, pool)
	}
	if err != nil {
		slog.Error("database", "error", err)
		os.Exit(1)
	}
	defer pool.Close()

	s := newServer(cfg, pool)
	go s.work(ctx)
	srv := &http.Server{Addr: cfg.addr, Handler: s.routes(), ReadHeaderTimeout: 10 * time.Second, ReadTimeout: 30 * time.Second, WriteTimeout: 30 * time.Second, IdleTimeout: 2 * time.Minute}
	ln, err := net.Listen("tcp", cfg.addr)
	if err == nil {
		slog.Info("coco-pay is running", "addr", cfg.addr, "url", cfg.publicURL)
		err = serve(ctx, srv, ln)
	}
	if err != nil {
		slog.Error("server", "error", err)
		os.Exit(1)
	}
}

// serve answers until ctx ends, then takes no new request and waits for the ones it has: an update
// must not cut a customer's confirmation in the middle.
func serve(ctx context.Context, srv *http.Server, ln net.Listener) error {
	finished := make(chan error, 1)
	go func() {
		<-ctx.Done()
		end, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		finished <- srv.Shutdown(end)
	}()
	if err := srv.Serve(ln); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return <-finished
}
