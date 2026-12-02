// Package main implements the "dummy" browser API Gateway custom authorizer
// for the ROSA Seaplane PoC (ROSAENG-77025 / ROSAENG-77028).
//
// It is a REQUEST-type Lambda authorizer:
//
//  1. Extracts the bearer JWT from the Authorization header.
//  2. Validates it against the OIDC issuer's JWKS (strict signature, exp/nbf,
//     and iss claims — validation is never disabled).
//  3. Denies unless the token's org claim is in the allowlist (env-configured;
//     no DynamoDB account-linking in the PoC).
//  4. Reads the installer role ARN from the X-Installer-Role-Arn header and
//     echoes it, along with org/user identity, into the authorizer context so
//     the API Gateway integration forwards it to the backend
//     ($context.authorizer.*).
//
// The authorizer fails closed: any error results in a deny (API Gateway maps
// a Deny to 403; a missing/unparseable token is surfaced as 401).
package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/MicahParks/keyfunc/v3"
	"github.com/golang-jwt/jwt/v5"
)

// Env-var configuration. All tunables are env-driven (zoa-lambda convention)
// so the authorizer can be pointed at RH SSO in production or a Keycloak
// realm for local/dev testing without code changes.
const (
	envIssuerURL       = "OIDC_ISSUER_URL"      // e.g. https://sso.redhat.com/.../rosa or a Keycloak realm
	envOrgClaim        = "ORG_CLAIM"            // claim carrying the org ID (default "org_id")
	envOrgAllowlist    = "ORG_ALLOWLIST"        // comma-separated list of allowed org IDs
	envJWKSRefreshSecs = "JWKS_REFRESH_SECONDS" // in-process JWKS refresh interval (default 300)
	envARNHeader       = "INSTALLER_ARN_HEADER" // header carrying the installer role ARN (default X-Installer-Role-Arn)
	envARNQueryParam   = "INSTALLER_ARN_QUERY"  // optional query param fallback (default installer_role_arn)

	defaultOrgClaim      = "org_id"
	defaultJWKSRefresh   = 300 * time.Second
	defaultARNHeader     = "X-Installer-Role-Arn"
	defaultARNQueryParam = "installer_role_arn"
)

// context keys forwarded to the backend integration.
const (
	ctxInstallerRoleARN = "installer_role_arn"
	ctxOrgID            = "org_id"
	ctxUserID           = "user_id"
)

// config holds the resolved authorizer configuration.
type config struct {
	issuerURL     string
	orgClaim      string
	orgAllowlist  map[string]struct{}
	jwksRefresh   time.Duration
	arnHeader     string
	arnQueryParam string
}

// loadConfig builds the config from environment variables. It returns an
// error if required values (issuer URL, allowlist) are missing — the
// authorizer refuses to start permissively.
func loadConfig() (*config, error) {
	issuerURL := strings.TrimSpace(os.Getenv(envIssuerURL))
	if issuerURL == "" {
		return nil, fmt.Errorf("%s must be set", envIssuerURL)
	}

	allowlistRaw := strings.TrimSpace(os.Getenv(envOrgAllowlist))
	if allowlistRaw == "" {
		return nil, fmt.Errorf("%s must be set (comma-separated org IDs)", envOrgAllowlist)
	}
	allowlist := make(map[string]struct{})
	for _, org := range strings.Split(allowlistRaw, ",") {
		if org = strings.TrimSpace(org); org != "" {
			allowlist[org] = struct{}{}
		}
	}
	if len(allowlist) == 0 {
		return nil, fmt.Errorf("%s contained no valid org IDs", envOrgAllowlist)
	}

	orgClaim := strings.TrimSpace(os.Getenv(envOrgClaim))
	if orgClaim == "" {
		orgClaim = defaultOrgClaim
	}

	refresh := defaultJWKSRefresh
	if v := strings.TrimSpace(os.Getenv(envJWKSRefreshSecs)); v != "" {
		d, err := time.ParseDuration(v + "s")
		if err != nil || d <= 0 {
			return nil, fmt.Errorf("invalid %s: %q", envJWKSRefreshSecs, v)
		}
		refresh = d
	}

	arnHeader := strings.TrimSpace(os.Getenv(envARNHeader))
	if arnHeader == "" {
		arnHeader = defaultARNHeader
	}
	arnQueryParam := strings.TrimSpace(os.Getenv(envARNQueryParam))
	if arnQueryParam == "" {
		arnQueryParam = defaultARNQueryParam
	}

	return &config{
		issuerURL:     issuerURL,
		orgClaim:      orgClaim,
		orgAllowlist:  allowlist,
		jwksRefresh:   refresh,
		arnHeader:     arnHeader,
		arnQueryParam: arnQueryParam,
	}, nil
}

// authorizer ties the config and the JWKS key set together.
type authorizer struct {
	cfg  *config
	jwks keyfunc.Keyfunc
}

// newAuthorizer creates the authorizer, eagerly fetching the JWKS so a broken
// issuer URL fails fast at cold start rather than on the first request.
func newAuthorizer(ctx context.Context, cfg *config) (*authorizer, error) {
	jwksURL := strings.TrimSuffix(cfg.issuerURL, "/") + "/.well-known/jwks.json"
	k, err := keyfunc.NewDefaultOverrideCtx(ctx, []string{jwksURL}, keyfunc.Override{
		RefreshInterval: cfg.jwksRefresh,
		HTTPTimeout:     10 * time.Second,
	})
	if err != nil {
		return nil, fmt.Errorf("failed to create JWKS keyfunc for %s: %w", jwksURL, err)
	}
	return &authorizer{cfg: cfg, jwks: k}, nil
}

// errUnauthorized signals a 401 (missing/invalid credentials) rather than a
// 403 (authenticated but denied).
var errUnauthorized = errors.New("unauthorized")

// authorize validates the token and request and returns the identity to
// forward in the authorizer context.
type identity struct {
	installerRoleARN string
	orgID            string
	userID           string
}

func (a *authorizer) authorize(ctx context.Context, authHeader, arnHeader, arnQuery string) (*identity, error) {
	token, err := a.validateToken(authHeader)
	if err != nil {
		return nil, err
	}

	claims := token.Claims.(jwt.MapClaims)

	orgID, _ := claims[a.cfg.orgClaim].(string)
	if orgID == "" {
		return nil, fmt.Errorf("token missing %q claim", a.cfg.orgClaim)
	}
	if _, ok := a.cfg.orgAllowlist[orgID]; !ok {
		return nil, fmt.Errorf("org %q is not allowlisted", orgID)
	}

	userID, _ := claims["sub"].(string)

	arn := strings.TrimSpace(arnHeader)
	if arn == "" {
		arn = strings.TrimSpace(arnQuery)
	}

	return &identity{installerRoleARN: arn, orgID: orgID, userID: userID}, nil
}

// validateToken parses and strictly validates the bearer JWT. Signature
// verification via JWKS, exp/nbf, and iss are always enforced.
func (a *authorizer) validateToken(authHeader string) (*jwt.Token, error) {
	raw := strings.TrimSpace(strings.TrimPrefix(authHeader, "Bearer "))
	if !strings.HasPrefix(authHeader, "Bearer ") || raw == "" {
		return nil, errUnauthorized
	}

	token, err := jwt.Parse(raw, a.jwks.Keyfunc,
		jwt.WithValidMethods([]string{"RS256", "ES256", "PS256"}), // never allow "none" or HS*
		jwt.WithIssuer(a.cfg.issuerURL),
		jwt.WithExpirationRequired(),
		jwt.WithLeeway(30*time.Second),
	)
	if err != nil {
		if errors.Is(err, jwt.ErrTokenExpired) {
			return nil, errUnauthorized
		}
		return nil, fmt.Errorf("token validation failed: %w", err)
	}
	if !token.Valid {
		return nil, errUnauthorized
	}
	return token, nil
}
