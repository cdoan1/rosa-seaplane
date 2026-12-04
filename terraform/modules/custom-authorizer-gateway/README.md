# custom-authorizer-gateway

Browser API Gateway for the Regional Cluster: a REST API fronted by a
REQUEST-type Lambda custom authorizer for browser-based console clients
that cannot sign SigV4 requests.

## Architecture

```
Console (browser)
  │  Authorization: Bearer <OIDC JWT>   X-Installer-Role-Arn: <role arn>
  ▼
REST API (custom authorizer) ── deny 401/403 ──► caller
  │ allow: authorizer context { installerRoleArn, orgId, userId }
  ▼
VPC Link v2 ──► internal ALB ──► platform-api target group (existing) ──► platform-api pods
```

The authorizer Lambda is the `rosa-custom-authorizer` container image
(`package_type = `Image``) built from
[rosa-seaplane-api](https://github.com/openshift-online/rosa-seaplane-api)
(`custom-authorizer/`). It validates the JWT against the OIDC issuer's
JWKS (signature, expiry, issuer, `alg=none` rejection) and enforces the
org allowlist.

## Image mirroring

AWS Lambda can only pull container images from ECR, so the module creates
an ECR repository and mirrors the source image (quay) into it with skopeo
(same pattern as `terraform/modules/zoa/ecr.tf`). The Lambda consumes the
ECR URI; `lambda_source_image` + `lambda_image_tag` select what gets
mirrored. Mirroring is skipped when the tag already exists in ECR
(immutable tags).

## Status codes

| Condition                          | Result                                                           |
| ---------------------------------- | ---------------------------------------------------------------- |
| Missing `Authorization` header     | 401 (gateway — it is the authorizer identity source)             |
| Invalid/expired/tampered token     | 403 (authorizer Deny)                                            |
| Org not allowlisted / missing role | 403 (authorizer Deny)                                            |
| Valid token + org + role           | forwarded; `X-Installer-Role-Arn` / `X-Org-Id` / `X-User-Id` set |

The identity headers are injected from the **authorizer context**, not
forwarded from the client, so a browser cannot spoof them.

## Backend sharing

The ALB listener forwards to the platform-api target group created by the
sibling api-gateway module, so platform-api pods register once via a
single TargetGroupBinding and both gateways (SigV4 regional + browser)
serve the same backend.

## Usage

See `terraform/config/regional-cluster/main.tf` — the module is enabled via
`enable_browser_api_gateway`, which requires `browser_api_oidc_issuer_url`
and `browser_api_org_allowlist` to be set.

## Testing

See `docs/testing-custom-authorizer.md`.
