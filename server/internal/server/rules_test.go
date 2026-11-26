package server

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func (e *env) writeStamp(txt string) {
	e.t.Helper()
	p := filepath.Join(e.srv.cfg.WebDir, "build_stamp.txt")
	if err := os.WriteFile(p, []byte(txt), 0o644); err != nil {
		e.t.Fatal(err)
	}
	// a distinct time even on a coarse file system clock
	future := time.Now().Add(time.Duration(len(txt)) * time.Second)
	os.Chtimes(p, future, future)
}

func (e *env) campBody(rules any) map[string]any {
	text := tstate{Humans: []int{0, 1}}.text()
	b := map[string]any{"name": "Test", "format_version": 1, "seat": 0, "state_gz": gz64(text), "hash": StateHash(text),
		"labels": map[string]any{"factions": []string{"Rome", "Carthage"}, "regions": []string{"Latium", "Etruria", "Campania"}}}
	if rules != nil {
		b["rules"] = rules
	}
	return b
}

func (e *env) wantStale(status int, out map[string]any) {
	e.t.Helper()
	if status != 409 || out["error"] != "stale_build" {
		e.t.Fatalf("want 409 stale_build, got %d %v", status, out)
	}
	if s, _ := out["stamp"].(string); s == "" {
		e.t.Fatalf("no stamp in %v", out)
	}
	if m, _ := out["message"].(string); m == "" {
		e.t.Fatalf("no message in %v", out)
	}
}

func (e *env) versionOf(c camp) int {
	e.t.Helper()
	st, out := e.call("GET", "/api/c/"+c.id+"/state", c.tokA, nil)
	e.must(st, out, 200)
	return int(out["version"].(float64))
}

func TestRulesEqualAccepted(t *testing.T) {
	e := newEnv(t, nil)
	c := e.newCampaign(0, false) // "r1" equals the stamp's rules:r1
	st, out := e.round(c, 1, 1, "r1")
	e.must(st, out, 200)
	// the prefixed form is accepted too
	st, out = e.round(c, 2, 2, "rules:r1")
	e.must(st, out, 200)
}

func TestRulesDifferentRefused(t *testing.T) {
	e := newEnv(t, nil)
	c := e.newCampaign(0, false)
	st, out := e.round(c, 1, 1, "old")
	e.wantStale(st, out)
	if out["served_rules"] != "r1" {
		t.Fatalf("%v", out)
	}
	if v := e.versionOf(c); v != 1 {
		t.Fatalf("a refused upload stored a version: %d", v)
	}
	// the same upload with the right rules still works (base 1 was not consumed)
	st, out = e.round(c, 1, 1, "r1")
	e.must(st, out, 200)
	// a battle upload is refused the same way
	st, out = e.upload(c, c.tokA, 2, "battle", tstate{Turn: 1, Humans: []int{0, 1}}, map[string]any{"rules": "old", "battle_id": 1, "outcome": map[string]any{}})
	e.wantStale(st, out)
}

func TestRulesNothingToCompareAccepted(t *testing.T) {
	e := newEnv(t, nil)
	c := e.newCampaign(0, false)
	// no rules in the request (a native / development client)
	st, out := e.round(c, 1, 1, nil)
	e.must(st, out, 200)
	// a stamp without the field
	e.writeStamp("20261005T000000Z src:abc sim:def\n")
	st, out = e.round(c, 2, 2, "anything")
	e.must(st, out, 200)
	// no stamp file at all
	os.Remove(filepath.Join(e.srv.cfg.WebDir, "build_stamp.txt"))
	st, out = e.round(c, 3, 3, "anything")
	e.must(st, out, 200)
}

func TestRulesSwitchOff(t *testing.T) {
	e := newEnv(t, func(c *Config) { c.NoEnforceRules = true })
	c := e.newCampaign(0, false)
	st, out := e.round(c, 1, 1, "old")
	e.must(st, out, 200)
}

func TestRulesStampSwappedWhileRunning(t *testing.T) {
	e := newEnv(t, nil)
	c := e.newCampaign(0, false)
	st, out := e.round(c, 1, 1, "r1")
	e.must(st, out, 200)
	// a release publishes a new build: the same client is now stale
	e.writeStamp("20261126T000000Z src:abc sim:def rules:r2 ob:1\n")
	st, out = e.round(c, 2, 2, "r1")
	e.wantStale(st, out)
	st, out = e.round(c, 2, 2, "r2")
	e.must(st, out, 200)
	// a campaign made under the old rules goes on: only the uploader's build counts
	if v := e.versionOf(c); v != 3 {
		t.Fatalf("version %d", v)
	}
}

func TestRulesHandlers(t *testing.T) {
	e := newEnv(t, nil)
	// create campaign
	st, out := e.call("POST", "/api/campaigns", "", e.campBody("old"))
	e.wantStale(st, out)
	st, out = e.call("POST", "/api/campaigns", "", e.campBody("r1"))
	e.must(st, out, 200)
	st, out = e.call("POST", "/api/campaigns", "", e.campBody(nil))
	e.must(st, out, 200)
	// custom room
	st, out = e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup, "rules": "old", "build": "b", "name": "T"})
	e.wantStale(st, out)
	st, out = e.call("POST", "/api/custom", "", map[string]any{"setup": testSetup, "rules": "r1", "build": "b", "name": "T"})
	e.must(st, out, 200)
	// read-only and order requests are never refused: summary, state, info
	c := e.newCampaign(0, false)
	e.must2(e.call("GET", "/api/c/"+c.id+"/state", c.tokA, nil))
	e.must2(e.call("GET", "/api/info", "", nil))
	// story upload goes through putState too
	st, out = e.upload(c, c.tokA, 1, "story", tstate{Turn: 0, Humans: []int{0, 1}}, map[string]any{"rules": "old", "story_pid": 1, "story_k": 0})
	e.wantStale(st, out)
}

// round has both seats submit for the state's turn (turn-1 -> turn) at base
// version v, then uploads the resolved turn with the given rules.
func (e *env) round(c camp, v, turn int, rules any) (int, map[string]any) {
	e.t.Helper()
	e.submit(c, c.tokA, v, turn-1, 0)
	e.submit(c, c.tokB, v, turn-1, 1)
	ri := e.must2(e.call("GET", "/api/c/"+c.id+"/resolve-input", c.tokA, nil))
	extra := map[string]any{"subs_rev": ri["subs_rev"]}
	if rules != nil {
		extra["rules"] = rules
	}
	return e.upload(c, c.tokA, v, "turn", tstate{Turn: turn, Humans: []int{0, 1}}, extra)
}
