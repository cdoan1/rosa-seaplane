# Custom Authorizer Gateway

Browser/console-facing API Gateway for the ROSA Seaplane platform API,
authenticated by a custom REQUEST-type Lambda authorizer instead of AWS_IAM
(SigV4). This is the PoC implementation of the browser authentication flow
decision from the 2026-12-02 installer-role design discussion
([ROSAENG-77025](https://redhat.atlassian.net/browse/ROSAENG-77025) /
[ROSAENG-77029](https://redhat.atlassian.net/browse/ROSAENG-77029)).

## Architecture

```mermaid
flowchart TD
    B[Browser / Console] -- "Authorization: Bearer JWT\nX-Installer-Role-Arn" --> AGW[API Gateway REST API<br/>custom authorizer]
    AGW -- REQUEST authorizer --> L[Lambda authorizer<br/>lambda/custom-authorizer]
    L -- "validate JWT (JWKS)<br/>org allowlist" --> AGW
    AGW -- "VPC Link + identity headers" --> ALB[Internal ALB]
    ALB --> TG[Target Group] --> P[platform-api pods]
    L -.-> |JWKS fetch| SSO[OIDC issuer<br/>RH SSO / Keycloak]
```

- The browser sends the RH SSO JWT in the `Authorization` header and the
  installer role ARN in the `X-Installer-Role-Arn` header (REQUEST authorizers
  cannot read the request body, so the ARN cannot travel in the JSON payload).
- The authorizer validates the JWT against the issuer's JWKS (strict: RS256/
  ES256/PS256 only, `exp` required, `iss` match) and denies unless the token's
  org is allowlisted. **No DynamoDB account-linking in the PoC.**
- The integration forwards `X-Installer-Role-Arn`, `X-Org-Id`, and `X-User-Id`
  headers (from `$context.authorizer.*`) to the platform API backend, which
  handles Cedar-based authorization.
- The authorizer Lambda runs outside the VPC (outbound internet only, for
  JWKS); the ALB/VPC Link mirror the `api-gateway` module pattern.

## Module wiring

Called from `terraform/config/regional-cluster/main.tf`, gated behind the
`enable_browser_api_gateway` flag. Required inputs:

- `vpc_id`, `private_subnet_ids`, `node_security_group_id`, `cluster_name`,
  `regional_id` — same as the `api-gateway` module.
- `lambda_s3_bucket` / `lambda_s3_key` (optionally `lambda_s3_object_version`)
  — the authorizer deployment package, built via `make authorizer-build` and
  uploaded by the pipeline.
- `oidc_issuer_url` — OIDC issuer for JWT validation (RH SSO realm in
  production, Keycloak realm for dev/testing).
- `org_allowlist` — list of allowlisted org IDs.

See `variables.tf` for the full set (org claim name, JWKS refresh interval,
authorizer result TTL, ARN header/query names, throttling, custom domain).

## Testing

```bash
curl -H "Authorization: Bearer $TOKEN" \
  -H "X-Installer-Role-Arn: arn:aws:iam::ACCOUNT:role/seaplane-installer" \
  "$INVOKE_URL/api/v0/live"
```

- Valid token + allowlisted org → `200`; identity headers reach the backend.
- Token from a non-allowlisted org → `403` (deny).
- Missing/invalid/expired token → `401`.
