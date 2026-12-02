# Custom Authorizer Lambda

"Dummy" API Gateway REQUEST-type custom authorizer for the browser
authentication flow (ROSAENG-77025 / ROSAENG-77028).

It implements the PoC decision from the 2026-12-02 installer-role design
discussion: validate the Red Hat SSO JWT, deny unless the token's organization
is allowlisted, and forward the installer role ARN submitted with the request —
**without** DynamoDB account-linking checks.

## Behavior

1. Extracts the bearer JWT from the `Authorization` header.
2. Validates it against the OIDC issuer's JWKS with strict rules:
   signature (RS256/ES256/PS256 only — `none` and HS\* are never accepted),
   `exp` (required), `nbf`, and `iss`.
3. Reads the org ID from the configured claim (default `org_id`) and denies
   unless it is in the allowlist.
4. Reads the installer role ARN from the `X-Installer-Role-Arn` header (or
   `installer_role_arn` query parameter as a fallback) and echoes it into the
   authorizer context as `installer_role_arn`, `org_id`, and `user_id`, which
   the API Gateway integration forwards to the backend as
   `$context.authorizer.*`.
5. Returns an allow/deny IAM policy scoped to `execute-api:Invoke` on the
   method ARN. The authorizer **fails closed**: a missing/invalid token is a
   401, any other validation failure is a deny (403).

> **Note**: API Gateway REQUEST authorizers do not receive the request body, so
> the browser submits the ARN as a header rather than in the JSON payload.

## Configuration (environment variables)

| Variable               | Default                | Description                                         |
| ---------------------- | ---------------------- | --------------------------------------------------- |
| `OIDC_ISSUER_URL`      | _(required)_           | OIDC issuer, e.g. an RH SSO realm or Keycloak realm |
| `ORG_ALLOWLIST`        | _(required)_           | Comma-separated allowlisted org IDs                 |
| `ORG_CLAIM`            | `org_id`               | JWT claim carrying the org ID                       |
| `JWKS_REFRESH_SECONDS` | `300`                  | In-process JWKS refresh interval                    |
| `INSTALLER_ARN_HEADER` | `X-Installer-Role-Arn` | Header carrying the installer role ARN              |
| `INSTALLER_ARN_QUERY`  | `installer_role_arn`   | Query-param fallback for the ARN                    |

The issuer URL and org claim are env-driven so the same code works against RH
SSO in production and a **Keycloak** realm for local/dev testing (see
[ROSAENG-77028](https://redhat.atlassian.net/browse/ROSAENG-77028)).

## Build & test

```bash
make authorizer-test   # unit tests
make authorizer-build  # dist/custom-authorizer.zip (provided.al2023, arm64)
```

The Lambda runtime is `provided.al2023` with the binary named `bootstrap`.

## Local testing with Keycloak

1. Run Keycloak and create a realm, client, and user.
2. Map a user/client attribute to the org claim (e.g. `org_id`) and set
   `ORG_ALLOWLIST` to that value.
3. Point `OIDC_ISSUER_URL` at the realm (e.g.
   `http://localhost:8080/realms/seaplane-dev`) and invoke the handler
   locally (`sam local invoke` or direct Go invocation) — a locally-run
   Keycloak is not reachable from a deployed Lambda.

Keep `iss` and signature validation strict; never disable verification.
