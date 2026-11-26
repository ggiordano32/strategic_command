package server

import (
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// S1: the daily byte budgets (whole endpoint and per address) and retention.
func TestTelemetryBudget(t *testing.T) {
	e := newEnv(t, func(c *Config) { c.TeleDayBytes = 1 << 20; c.TeleIPDayBytes = 1 << 20 })
	post := func(ip string) (int, string) {
		req, _ := http.NewRequest("POST", e.ts.URL+"/telemetry", strings.NewReader(`{"kind":"x","pad":"`+strings.Repeat("a", 200)+`"}`))
		req.Header.Set("X-Forwarded-For", ip)
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		b := make([]byte, 300)
		n, _ := resp.Body.Read(b)
		return resp.StatusCode, string(b[:n])
	}
	if st, _ := post("198.51.100.1"); st != 200 {
		t.Fatalf("first post: %d", st)
	}
	files, _ := filepath.Glob(filepath.Join(e.srv.cfg.LogDir, "*.jsonl"))
	fi, _ := os.Stat(files[0])
	line := fi.Size() // one line; the budgets are set in lines
	e.srv.tele.mu.Lock()
	e.srv.tele.ipBytes, e.srv.tele.dayBytes = 3*line+line/2, 5*line+line/2
	e.srv.tele.mu.Unlock()
	for i := 0; i < 2; i++ {
		if st, _ := post("198.51.100.1"); st != 200 {
			t.Fatalf("post %d: %d", i, st)
		}
	}
	if st, body := post("198.51.100.1"); st != 507 || !strings.Contains(body, `"ok":false`) {
		t.Fatalf("per-ip budget: %d %s", st, body)
	}
	// Another address still has its own budget, until the whole day's is gone.
	got507 := false
	for i := 0; i < 6; i++ {
		if st, _ := post("198.51.100." + string(rune('2'+i))); st == 507 {
			got507 = true
			break
		}
	}
	if !got507 {
		t.Fatal("whole-endpoint budget never reached")
	}
	fi, _ = os.Stat(files[0])
	if fi.Size() > 5*line+line/2 {
		t.Fatalf("log grew past the budget: %d", fi.Size())
	}
	// Next UTC day the budget is back.
	e.clock.Advance(25 * time.Hour)
	if st, _ := post("198.51.100.1"); st != 200 {
		t.Fatalf("after the day rolled: %d", st)
	}
}

func TestTelemetryPrune(t *testing.T) {
	e := newEnv(t, nil)
	dir := e.srv.cfg.LogDir
	os.MkdirAll(dir, 0o755)
	old := e.clock.Now().UTC().AddDate(0, 0, -200).Format("2006-01-02") + ".jsonl"
	new := e.clock.Now().UTC().AddDate(0, 0, -10).Format("2006-01-02") + ".jsonl"
	for _, n := range []string{old, new, "notes.txt"} {
		os.WriteFile(filepath.Join(dir, n), []byte("x\n"), 0o644)
	}
	if n := e.srv.tele.Prune(180); n != 1 {
		t.Fatalf("pruned %d", n)
	}
	for n, want := range map[string]bool{old: false, new: true, "notes.txt": true} {
		if _, err := os.Stat(filepath.Join(dir, n)); (err == nil) != want {
			t.Fatalf("%s exists=%v", n, err == nil)
		}
	}
}

// S3: wrong invite keys lock the address out, the right key too, for a while.
func TestInviteThrottle(t *testing.T) {
	e := newEnv(t, func(c *Config) { c.InviteKey = "sesame-sesame-sesame" })
	for i := 0; i < 10; i++ {
		if st, _ := e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup, "invite": "guess"}); st != 403 {
			t.Fatalf("guess %d: %d", i, st)
		}
	}
	for _, inv := range []string{"guess", "sesame-sesame-sesame"} {
		st, out := e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup, "invite": inv})
		if st != 429 || out["error"] != "rate_limited" {
			t.Fatalf("locked out with %q: %d %v", inv, st, out)
		}
	}
	// The campaign handler shares the lock-out.
	if st, _ := e.call("POST", "/api/campaigns", "", map[string]any{"invite": "sesame-sesame-sesame"}); st != 429 {
		t.Fatalf("campaign handler: %d", st)
	}
	e.clock.Advance(16 * time.Minute)
	e.must2(e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup, "invite": "sesame-sesame-sesame"}))
}

// S7: hash frames need a started room and the map stays bounded.
func TestRoomHashBounded(t *testing.T) {
	e := newEnv(t, nil)
	c := e.newCustom(true)
	a, _ := e.enterCustom(c.code, c.tokA, 0)
	b, _ := e.enterCustom(c.code, c.tokB, 1)
	room := e.srv.customRoom(c.code)
	size := func() int { room.mu.Lock(); defer room.mu.Unlock(); return len(room.hashes) }
	a.send(map[string]any{"t": "hash", "fr": 1, "h": "x"})
	a.send(lobby(true, 1, "s"))
	b.send(lobby(true, 1, "s"))
	a.waitRoster(func(r map[string]any, ps map[int]map[string]any) bool {
		return ps[0]["ready"] == true && ps[1]["ready"] == true
	})
	if size() != 0 {
		t.Fatal("hash accepted before the start")
	}
	a.send(map[string]any{"t": "start"})
	b.next("start")
	for i := 0; i > -1000; i-- {
		a.send(map[string]any{"t": "hash", "fr": i, "h": "x"})
	}
	a.send(map[string]any{"t": "hash", "fr": 5, "h": "y"})
	b.next("hash")
	for i := 0; i < 50; i++ {
		b.next("hash")
	}
	if n := size(); n > roomHashKeep {
		t.Fatalf("hash map has %d entries", n)
	}
}

// S8: a session over the limit is refused, not stored unreadable.
func TestSessionTooLarge(t *testing.T) {
	e := newEnv(t, nil)
	c := e.newCampaign(0, false)
	p := "/api/c/" + c.id + "/session"
	big := strings.Repeat("a", maxSessionRaw+10)
	if st, out := e.call("POST", p, c.tokA, map[string]any{"data": big}); st != 413 {
		t.Fatalf("over the limit: %d %v", st, out)
	}
	small := strings.Repeat("a", 1000)
	e.must2(e.call("POST", p, c.tokA, map[string]any{"data": small}))
	got := e.must2(e.call("GET", p, c.tokA, nil))
	if got["data"] != small {
		t.Fatal("small session not read back")
	}
}

// S9: custom rooms have their own creation limit.
func TestCustomLimitSeparate(t *testing.T) {
	e := newEnv(t, nil)
	e.srv.createLimit = NewLimiter(e.clock, 6, time.Hour, 6)
	for i := 0; i < 6; i++ {
		e.must2(e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup}))
	}
	// The campaigns' budget is untouched by custom rooms.
	if !e.srv.createLimit.Has("203.0.113.7") {
		t.Fatal("custom rooms used the campaign limit")
	}
	for i := 6; i < 30; i++ {
		e.must2(e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup}))
	}
	if st, _ := e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup}); st != 429 {
		t.Fatalf("31st room: %d", st)
	}
}

func TestTelemetryOff(t *testing.T) {
	e := newEnv(t, func(c *Config) { c.NoTelemetry = true })
	resp, err := http.Post(e.ts.URL+"/telemetry", "application/json", strings.NewReader(`{"kind":"a"}`))
	if err != nil || resp.StatusCode != 200 {
		t.Fatalf("telemetry off: %v %v", err, resp)
	}
	if files, _ := filepath.Glob(filepath.Join(e.srv.cfg.LogDir, "*.jsonl")); len(files) != 0 {
		t.Fatalf("wrote %v", files)
	}
}
