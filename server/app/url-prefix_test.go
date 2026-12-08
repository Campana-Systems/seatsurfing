package app

import (
	"net/http/httptest"
	"testing"
)

func TestStripURLPrefix(t *testing.T) {
	cases := []struct {
		in, out string
		ok      bool
	}{
		{"/seatsurfing/ui/login/", "/ui/login/", true},
		{"/seatsurfing/auth/refresh", "/auth/refresh", true},
		{"/seatsurfing", "/", true},
		{"/seatsurfing/", "/", true},
		{"/ui/login/", "/ui/login/", false},
		{"/seatsurfingx/ui/", "/seatsurfingx/ui/", false},
	}
	for _, c := range cases {
		r := httptest.NewRequest("GET", c.in, nil)
		ok := stripURLPrefix(r, "/seatsurfing")
		if ok != c.ok || (ok && r.URL.Path != c.out) {
			t.Errorf("%s: got (%v, %s), want (%v, %s)", c.in, ok, r.URL.Path, c.ok, c.out)
		}
	}
}

func TestStripURLPrefixRawPath(t *testing.T) {
	r := httptest.NewRequest("GET", "/seatsurfing/user/a%2Fb", nil)
	if !stripURLPrefix(r, "/seatsurfing") || r.URL.RawPath != "/user/a%2Fb" || r.URL.Path != "/user/a/b" {
		t.Errorf("got Path=%s RawPath=%s", r.URL.Path, r.URL.RawPath)
	}
}
