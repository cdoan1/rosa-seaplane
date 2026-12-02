package main

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"encoding/base64"
	"math/big"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

const testMethodArn = "arn:aws:execute-api:us-east-1:123456789012:abcdef/test/GET/"

// testIssuer spins up an httptest server serving a JWKS for the given key,
// mimicking an OIDC issuer (RH SSO or Keycloak).
type testIssuer struct {
	server *httptest.Server
	key    *rsa.PrivateKey
}

func newTestIssuer(t *testing.T) *testIssuer {
	t.Helper()
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatalf("generate key: %v", err)
	}
	iss := &testIssuer{key: key}
	mux := http.NewServeMux()
	mux.HandleFunc("/.well-known/jwks.json", func(w http.ResponseWriter, r *http.Request) {
		pub := key.PublicKey
		n := base64.RawURLEncoding.EncodeToString(pub.N.Bytes())
		e := base64.RawURLEncoding.EncodeToString(big.NewInt(int64(pub.E)).Bytes())
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"keys":[{"kty":"RSA","kid":"test-key","alg":"RS256","use":"sig","n":"` + n + `","e":"` + e + `"}]}`))
	})
	iss.server = httptest.NewServer(mux)
	t.Cleanup(iss.server.Close)
	return iss
}

func (iss *testIssuer) token(t *testing.T, claims jwt.MapClaims, opts ...func(*jwt.Token)) string {
	t.Helper()
	tok := jwt.NewWithClaims(jwt.SigningMethodRS256, claims)
	tok.Header["kid"] = "test-key"
	for _, o := range opts {
		o(tok)
	}
	s, err := tok.SignedString(iss.key)
	if err != nil {
		t.Fatalf("sign token: %v", err)
	}
	return s
}

func newTestAuthorizer(t *testing.T, iss *testIssuer, allowlist string) *authorizer {
	t.Helper()
	t.Setenv(envIssuerURL, iss.server.URL)
	t.Setenv(envOrgAllowlist, allowlist)
	cfg, err := loadConfig()
	if err != nil {
		t.Fatalf("loadConfig: %v", err)
	}
	a, err := newAuthorizer(context.Background(), cfg)
	if err != nil {
		t.Fatalf("newAuthorizer: %v", err)
	}
	return a
}

func TestAuthorizeAllow(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1,org-2")

	tok := iss.token(t, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123", "org_id": "org-1",
		"exp": time.Now().Add(time.Hour).Unix(),
	})

	id, err := a.authorize(context.Background(), "Bearer "+tok, "arn:aws:iam::123456789012:role/Installer", "")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if id.orgID != "org-1" || id.userID != "user-123" {
		t.Errorf("unexpected identity: %+v", id)
	}
	if id.installerRoleARN != "arn:aws:iam::123456789012:role/Installer" {
		t.Errorf("unexpected ARN: %q", id.installerRoleARN)
	}
}

func TestAuthorizeOrgNotAllowlisted(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	tok := iss.token(t, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123", "org_id": "org-other",
		"exp": time.Now().Add(time.Hour).Unix(),
	})

	if _, err := a.authorize(context.Background(), "Bearer "+tok, "arn", ""); err == nil {
		t.Fatal("expected deny for non-allowlisted org")
	}
}

func TestAuthorizeMissingOrgClaim(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	tok := iss.token(t, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123",
		"exp": time.Now().Add(time.Hour).Unix(),
	})

	if _, err := a.authorize(context.Background(), "Bearer "+tok, "arn", ""); err == nil {
		t.Fatal("expected error for missing org claim")
	}
}

func TestAuthorizeExpiredToken(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	tok := iss.token(t, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123", "org_id": "org-1",
		"exp": time.Now().Add(-time.Hour).Unix(),
	})

	if _, err := a.authorize(context.Background(), "Bearer "+tok, "arn", ""); err != errUnauthorized {
		t.Fatalf("expected errUnauthorized, got %v", err)
	}
}

func TestAuthorizeMissingToken(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	for _, h := range []string{"", "Bearer ", "Basic abc"} {
		if _, err := a.authorize(context.Background(), h, "arn", ""); err != errUnauthorized {
			t.Fatalf("expected errUnauthorized for header %q, got %v", h, err)
		}
	}
}

func TestAuthorizeWrongIssuer(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	// Signed by the same key but issued by a different issuer.
	tok := iss.token(t, jwt.MapClaims{
		"iss": "https://evil.example.com", "sub": "user-123", "org_id": "org-1",
		"exp": time.Now().Add(time.Hour).Unix(),
	})

	_, err := a.authorize(context.Background(), "Bearer "+tok, "arn", "")
	if err == nil || err == errUnauthorized {
		t.Fatalf("expected validation error for wrong issuer, got %v", err)
	}
}

func TestAuthorizeBadSignature(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	// Signed by a different key than the one in the JWKS.
	other, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	tok := jwt.NewWithClaims(jwt.SigningMethodRS256, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123", "org_id": "org-1",
		"exp": time.Now().Add(time.Hour).Unix(),
	})
	tok.Header["kid"] = "test-key"
	s, err := tok.SignedString(other)
	if err != nil {
		t.Fatal(err)
	}

	_, err = a.authorize(context.Background(), "Bearer "+s, "arn", "")
	if err == nil || err == errUnauthorized {
		t.Fatalf("expected validation error for bad signature, got %v", err)
	}
}

func TestHandleDenyWithoutARN(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	tok := iss.token(t, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123", "org_id": "org-1",
		"exp": time.Now().Add(time.Hour).Unix(),
	})

	resp, err := handle(context.Background(), a, &authorizerRequest{
		MethodArn: testMethodArn,
		Headers:   map[string]string{"Authorization": "Bearer " + tok},
	})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if resp.PolicyDocument.Statement[0].Effect != effectDeny {
		t.Errorf("expected deny when ARN is missing, got %s", resp.PolicyDocument.Statement[0].Effect)
	}
}

func TestHandleAllowForwardsContext(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	tok := iss.token(t, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123", "org_id": "org-1",
		"exp": time.Now().Add(time.Hour).Unix(),
	})
	arn := "arn:aws:iam::123456789012:role/seaplane-installer"

	// Header names arrive lowercased from API Gateway.
	resp, err := handle(context.Background(), a, &authorizerRequest{
		MethodArn: testMethodArn,
		Headers:   map[string]string{"authorization": "Bearer " + tok, "x-installer-role-arn": arn},
	})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if resp.PolicyDocument.Statement[0].Effect != effectAllow {
		t.Fatalf("expected allow, got %s", resp.PolicyDocument.Statement[0].Effect)
	}
	if resp.PolicyDocument.Statement[0].Resource != testMethodArn {
		t.Errorf("policy not scoped to method ARN: %s", resp.PolicyDocument.Statement[0].Resource)
	}
	if resp.Context[ctxInstallerRoleARN] != arn || resp.Context[ctxOrgID] != "org-1" || resp.Context[ctxUserID] != "user-123" {
		t.Errorf("unexpected context: %+v", resp.Context)
	}
}

func TestHandleQueryFallback(t *testing.T) {
	iss := newTestIssuer(t)
	a := newTestAuthorizer(t, iss, "org-1")

	tok := iss.token(t, jwt.MapClaims{
		"iss": iss.server.URL, "sub": "user-123", "org_id": "org-1",
		"exp": time.Now().Add(time.Hour).Unix(),
	})

	resp, err := handle(context.Background(), a, &authorizerRequest{
		MethodArn:             testMethodArn,
		Headers:               map[string]string{"Authorization": "Bearer " + tok},
		QueryStringParameters: map[string]string{"installer_role_arn": "arn:aws:iam::1:role/r"},
	})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if resp.PolicyDocument.Statement[0].Effect != effectAllow {
		t.Fatal("expected allow via query param fallback")
	}
}

func TestLoadConfigDefaultsAndErrors(t *testing.T) {
	t.Setenv(envIssuerURL, "https://sso.example.com/realm")
	t.Setenv(envOrgAllowlist, "org-1, org-2 ,")

	cfg, err := loadConfig()
	if err != nil {
		t.Fatalf("loadConfig: %v", err)
	}
	if cfg.orgClaim != defaultOrgClaim {
		t.Errorf("expected default org claim %q, got %q", defaultOrgClaim, cfg.orgClaim)
	}
	if cfg.arnHeader != defaultARNHeader || cfg.arnQueryParam != defaultARNQueryParam {
		t.Errorf("unexpected ARN header/query defaults: %q/%q", cfg.arnHeader, cfg.arnQueryParam)
	}
	if _, ok := cfg.orgAllowlist["org-2"]; !ok {
		t.Errorf("allowlist should trim whitespace, got %v", cfg.orgAllowlist)
	}

	t.Setenv(envIssuerURL, "")
	if _, err := loadConfig(); err == nil {
		t.Error("expected error when issuer URL is missing")
	}

	t.Setenv(envIssuerURL, "https://sso.example.com/realm")
	t.Setenv(envOrgAllowlist, "")
	if _, err := loadConfig(); err == nil {
		t.Error("expected error when allowlist is empty")
	}
}
