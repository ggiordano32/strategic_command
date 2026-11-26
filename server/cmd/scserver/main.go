// Command scserver is the Strategic Command server: it serves the web
// build, collects playtest telemetry and stores co-op campaigns. See
// docs/SERVER.md. Every flag can also be set by an environment variable
// (SC_ADDR, SC_DATA_DIR, ...); flags win.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"strategiccommand/server/internal/server"
)

func env(k, def string) string {
	if v, ok := os.LookupEnv(k); ok {
		return v
	}
	return def
}

func envBool(k string, def bool) bool {
	if v, ok := os.LookupEnv(k); ok {
		b, err := strconv.ParseBool(v)
		if err == nil {
			return b
		}
	}
	return def
}

func main() {
	addr := flag.String("addr", env("SC_ADDR", ":8060"), "listen address (SC_ADDR)")
	data := flag.String("data", env("SC_DATA_DIR", "./data"), "data directory: database, backups, cache (SC_DATA_DIR)")
	web := flag.String("web", env("SC_WEB_DIR", "./build/web"), "web export directory (SC_WEB_DIR)")
	logs := flag.String("log-dir", env("SC_LOG_DIR", "./playtest_logs"), "telemetry JSONL directory (SC_LOG_DIR)")
	invite := flag.String("invite-key", env("SC_INVITE_KEY", ""), "if set, needed to create campaigns (SC_INVITE_KEY)")
	trusted := flag.String("trusted-proxy", env("SC_TRUSTED_PROXY", server.DefaultTrusted), "proxies whose X-Forwarded-For is believed, CIDRs (SC_TRUSTED_PROXY)")
	backupEvery := flag.Duration("backup-every", mustDur(env("SC_BACKUP_EVERY", "6h")), "periodic SQLite backup interval, 0 = off (SC_BACKUP_EVERY)")
	backupKeep := flag.Int("backup-keep", mustInt(env("SC_BACKUP_KEEP", "12")), "backups to keep (SC_BACKUP_KEEP)")
	compress := flag.Bool("compress", envBool("SC_COMPRESS", true), "precompress the web build (SC_COMPRESS)")
	brMax := flag.Bool("brotli-max", envBool("SC_BROTLI_MAX", true), "also make quality-11 brotli copies in the background (SC_BROTLI_MAX)")
	testMode := flag.Bool("test-mode", envBool("SC_TEST_MODE", false), "enable /api/test/* and any webhook URL: tests only (SC_TEST_MODE)")
	lease := flag.Duration("lease", mustDur(env("SC_LEASE", "120s")), "battle lease duration (SC_LEASE)")
	roomGrace := flag.Duration("room-grace", mustDur(env("SC_ROOM_GRACE", "90s")), "how long an empty live battle room is kept for reconnects (SC_ROOM_GRACE)")
	customTTL := flag.Duration("custom-ttl", mustDur(env("SC_CUSTOM_TTL", "10m")), "how long an empty custom battle lobby is kept (SC_CUSTOM_TTL)")
	logLevel := flag.String("log-level", env("SC_LOG_LEVEL", "info"), "debug, info, warn, error (SC_LOG_LEVEL)")
	origins := flag.String("allowed-origins", env("SC_ALLOWED_ORIGINS", ""), "origins allowed to call the API cross-origin, comma list of scheme://host[:port] or * (SC_ALLOWED_ORIGINS); default: own origin only")
	gameURL := flag.String("game-url", env("SC_GAME_URL", ""), "where the game is played, shown on the root page when no web build is served (SC_GAME_URL)")
	teleDay := flag.String("telemetry-day-bytes", env("SC_TELEMETRY_DAY_BYTES", "209715200"), "telemetry bytes accepted per UTC day in total, 0 = default 200 MB, negative = no limit (SC_TELEMETRY_DAY_BYTES)")
	teleIP := flag.String("telemetry-ip-day-bytes", env("SC_TELEMETRY_IP_DAY_BYTES", "52428800"), "telemetry bytes accepted per UTC day from one address, 0 = default 50 MB, negative = no limit (SC_TELEMETRY_IP_DAY_BYTES)")
	teleKeep := flag.Int("telemetry-keep-days", mustInt(env("SC_TELEMETRY_KEEP_DAYS", "-1")), "days of telemetry files kept; negative = keep all (the default: the logs are the playtest record), 0 = 180 (SC_TELEMETRY_KEEP_DAYS)")
	teleOn := flag.Bool("telemetry", envBool("SC_TELEMETRY", true), "accept playtest telemetry; false: POST /telemetry answers ok and stores nothing (SC_TELEMETRY)")
	enforce := flag.Bool("enforce-rules", envBool("SC_ENFORCE_RULES", true), "refuse uploads computed by rules other than the served build's, 409 stale_build (SC_ENFORCE_RULES)")
	backupNow := flag.Bool("backup-now", false, "write one backup and exit")
	flag.Parse()

	var lvl slog.Level
	lvl.UnmarshalText([]byte(*logLevel))
	log := slog.New(slog.NewJSONHandler(os.Stderr, &slog.HandlerOptions{Level: lvl}))

	tp, err := server.ParsePrefixes(*trusted)
	if err != nil {
		fmt.Fprintln(os.Stderr, "bad -trusted-proxy:", err)
		os.Exit(2)
	}
	cfg := server.Config{Addr: *addr, DataDir: *data, WebDir: *web, LogDir: *logs, InviteKey: *invite,
		TrustedProxy: tp, BackupEvery: *backupEvery, BackupKeep: *backupKeep, TestMode: *testMode,
		CompressWeb: *compress, BrotliMax: *brMax, LeaseDuration: *lease, RoomGrace: *roomGrace,
		CustomTTL: *customTTL, GameURL: *gameURL, AllowedOrigins: server.ParseOrigins(*origins),
		TeleDayBytes: mustInt64(*teleDay), TeleIPDayBytes: mustInt64(*teleIP), TeleKeepDays: *teleKeep, NoTelemetry: !*teleOn, NoEnforceRules: !*enforce}
	srv, err := server.New(cfg, log, nil)
	if err != nil {
		log.Error("startup failed", "err", err)
		os.Exit(1)
	}
	if *backupNow {
		p, err := srv.Backup()
		srv.Close()
		if err != nil {
			log.Error("backup failed", "err", err)
			os.Exit(1)
		}
		fmt.Println(p)
		return
	}
	if *testMode {
		log.Warn("TEST MODE: clock control and any webhook URL are enabled; never use this in production")
	}
	if *web == "" {
		log.Info("no web build served (-web is empty); only the API and the root text page")
	} else if _, err := os.Stat(strings.TrimRight(*web, "/") + "/index.html"); err != nil {
		log.Warn("no web build found; only the API will work", "web", *web)
	}
	srv.Start()
	hs := &http.Server{
		Addr:              *addr,
		Handler:           srv.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       60 * time.Second,
		IdleTimeout:       120 * time.Second,
		MaxHeaderBytes:    32 << 10,
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	errc := make(chan error, 1)
	go func() {
		log.Info("listening", "addr", *addr, "data", *data, "web", *web, "log_dir", *logs,
			"invite_required", *invite != "", "version", server.Version)
		errc <- hs.ListenAndServe()
	}()
	select {
	case err := <-errc:
		if err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Error("server failed", "err", err)
			srv.Close()
			os.Exit(1)
		}
	case <-ctx.Done():
	}
	log.Info("shutting down")
	sctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	srv.Drain() // wake long-polls and close websockets first
	if err := hs.Shutdown(sctx); err != nil {
		log.Warn("shutdown", "err", err)
	}
	srv.Close()
	log.Info("stopped")
}

func mustDur(s string) time.Duration {
	d, err := time.ParseDuration(s)
	if err != nil {
		fmt.Fprintln(os.Stderr, "bad duration:", s)
		os.Exit(2)
	}
	return d
}

func mustInt(s string) int {
	n, err := strconv.Atoi(s)
	if err != nil {
		fmt.Fprintln(os.Stderr, "bad number:", s)
		os.Exit(2)
	}
	return n
}

func mustInt64(s string) int64 {
	n, err := strconv.ParseInt(s, 10, 64)
	if err != nil {
		fmt.Fprintln(os.Stderr, "bad number:", s)
		os.Exit(2)
	}
	return n
}
