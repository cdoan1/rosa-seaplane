package main

import (
	"context"
	"fmt"
	"log"
	"strings"

	"github.com/aws/aws-lambda-go/lambda"
)

func main() {
	cfg, err := loadConfig()
	if err != nil {
		// Fail fast at cold start: a misconfigured authorizer must never
		// run permissively.
		log.Fatalf("custom-authorizer: invalid configuration: %v", err)
	}

	// newAuthorizer fetches the JWKS eagerly so a bad issuer URL fails the
	// cold start instead of every request.
	authz, err := newAuthorizer(context.Background(), cfg)
	if err != nil {
		log.Fatalf("custom-authorizer: %v", err)
	}

	lambda.Start(func(ctx context.Context, req *authorizerRequest) (*authorizerResponse, error) {
		return handle(ctx, authz, req)
	})
}

// handle is the request entry point, separated from main for testability.
func handle(ctx context.Context, a *authorizer, req *authorizerRequest) (*authorizerResponse, error) {
	authHeader := getHeader(req.Headers, "Authorization")
	arnHeader := getHeader(req.Headers, a.cfg.arnHeader)
	arnQuery := ""
	if a.cfg.arnQueryParam != "" {
		arnQuery = req.QueryStringParameters[a.cfg.arnQueryParam]
	}

	id, err := a.authorize(ctx, authHeader, arnHeader, arnQuery)
	if err != nil {
		if err == errUnauthorized {
			// Surfaces as HTTP 401 to the caller.
			return nil, fmt.Errorf("Unauthorized")
		}
		// Any other validation failure is a deny (HTTP 403). Fail closed.
		log.Printf("custom-authorizer: denying request (methodArn=%s): %v", req.MethodArn, err)
		return deny(req.MethodArn), nil
	}

	if id.installerRoleARN == "" {
		log.Printf("custom-authorizer: denying request (methodArn=%s): no installer role ARN in request", req.MethodArn)
		return deny(req.MethodArn), nil
	}

	log.Printf("custom-authorizer: allowing org=%s user=%s methodArn=%s", id.orgID, id.userID, req.MethodArn)
	return allow(req.MethodArn, id), nil
}

// getHeader performs a case-insensitive header lookup (API Gateway
// lowercases header names, but stay robust for local/sam-local testing).
func getHeader(headers map[string]string, name string) string {
	for k, v := range headers {
		if strings.EqualFold(k, name) {
			return v
		}
	}
	return ""
}
