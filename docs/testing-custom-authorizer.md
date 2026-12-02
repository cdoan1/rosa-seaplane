# Testing the Browser API Custom Authorizer

How to deploy and test the browser API Gateway with its custom Lambda
authorizer ([ROSAENG-77025](https://redhat.atlassian.net/browse/ROSAENG-77025))
in an ephemeral environment.

See [development-environment.md](development-environment.md) for general
ephemeral environment usage — this page only covers the authorizer-specific
steps.

## Overview

```mermaid
flowchart TD
    B[Browser / curl] -- "Authorization: Bearer JWT\nX-Installer-Role-Arn" --> AGW[Browser API Gateway<br/>custom authorizer]
    AGW --> L[Lambda authorizer<br/>JWKS validation + org allowlist]
    AGW -- "X-Installer-Role-Arn / X-Org-Id / X-User-Id" --> P[platform-api pods]
    L -.-> |JWKS fetch| SSO[OIDC issuer<br/>RH SSO or Keycloak]
```

The gateway is gated behind the `regional_cluster.enable_browser_api_gateway`
config flag (default `false` in all environments). Enabling it requires:

- `browser_api_oidc_issuer_url` — the OIDC issuer whose JWKS validates the JWT
- `browser_api_org_allowlist` — org IDs allowed through (must be non-empty)

The authorizer Lambda package must already exist in the module's S3 artifacts
bucket when Terraform creates the Lambda, so the first deployment is a two-stage
process: provision with the flag off, upload the package, then enable and
resync.

## 1. Configure the ephemeral override

Create a local (gitignored) `.ephemeral-env/` directory — see
[Customizing Your Environment](development-environment.md#customizing-your-environment)
for the full structure. Enable the gateway in `.ephemeral-env/defaults.yaml`:

```yaml
regional_cluster:
  enable_browser_api_gateway: true
  browser_api_oidc_issuer_url: "https://<your-issuer>"
  browser_api_org_allowlist: ["<org-id-in-the-token>"]

management_cluster_defaults: {} # keep required MC keys from the docs example
```

```yaml
# .ephemeral-env/us-east-1.yaml
provision_mcs:
  mc01: {}
```

Keep `enable_browser_api_gateway` commented out (or `false`) for the initial
provisioning — see step 3.

## 2. Provision the environment

> ⚠️ _The environment is built from the remote ref, not your local working
> tree — push your branch first._

```bash
make ephemeral-provision REPO=cdoan1/rosa-seaplane BRANCH=ROSAENG-77028
```

## 3. Build and upload the authorizer package

The module creates a versioned artifacts bucket named
`<regional_id>-browser-authorizer-<rc_account_id>`. Build the package and
upload it (use the RC account credentials, e.g. the `rrp-ephemeral-rc` AWS
profile):

```bash
make authorizer-build

aws s3 cp lambda/custom-authorizer/dist/custom-authorizer.zip \
  s3://<regional_id>-browser-authorizer-<rc_account_id>/custom-authorizer.zip
```

Find the exact bucket name with
`aws s3 ls | grep browser-authorizer` or from the module's
`authorizer_artifact_bucket` output.

## 4. Enable the gateway and resync

Uncomment `enable_browser_api_gateway: true` (and the issuer/allowlist) in
`.ephemeral-env/defaults.yaml`, then resync the environment:

```bash
make ephemeral-resync ID=<env-id>
```

Resync re-renders the config with your override and re-applies Terraform,
creating the API Gateway, authorizer Lambda, and ALB. The Lambda package now
exists in S3, so creation succeeds.

## 5. Get a test token

The authorizer is issuer-agnostic, so either works:

- **RH SSO (dev realm)**: any realm you can mint tokens from, with the org
  claim mapped to the `org_id` claim name (configurable via
  `regional_cluster` → module variable `org_claim`).
- **Keycloak**: run a realm somewhere internet-reachable (the Lambda fetches
  the issuer's JWKS — a `localhost` Keycloak is not reachable from the Lambda;
  use `sam local invoke` for purely local handler testing instead). Create a
  realm, client, and user; map a user/client attribute to the `org_id` claim;
  set the allowlist to that value. Mint a token via the realm's
  `protocol/openid-connect/token` endpoint.

## 6. Test

Get the invoke URL from the API Gateway console (`<regional_id>-browser-api`,
stage `prod`) or the module output, then:

```bash
URL="https://<api-id>.execute-api.us-east-1.amazonaws.com/prod"

# Valid token + allowlisted org + ARN → 200
curl -i "$URL/api/v0/live" \
  -H "Authorization: Bearer $TOKEN" \
  -H "X-Installer-Role-Arn: arn:aws:iam::<hcp_account_id>:role/seaplane-installer"
```

Expected results:

| Case                                  | Result       |
| ------------------------------------- | ------------ |
| Valid token, allowlisted org, ARN set | `200`        |
| Token from a non-allowlisted org      | `403` (deny) |
| Missing `X-Installer-Role-Arn` header | `403` (deny) |
| Missing / expired / tampered token    | `401`        |
| `alg=none` or unsigned token          | `401`        |

Authorizer logs: `/aws/lambda/<regional_id>-browser-api-authorizer` in the RC
account's CloudWatch.

## Notes and limitations

- **REQUEST authorizers cannot read the request body** — the installer role
  ARN must be sent as the `X-Installer-Role-Arn` header (query param
  `installer_role_arn` is a fallback), not in the JSON payload.
- **Backend consumption is not implemented yet** — platform-api receives the
  `X-Installer-Role-Arn` / `X-Org-Id` / `X-User-Id` headers but does not act
  on them until the discovery API / pre-flight work lands. A `200` from
  `/api/v0/live` proves the full path (gateway → authorizer → ALB → backend)
  works.
- **No DynamoDB account-linking** in the PoC — the allowlist is static config.
- **No custom domain by default** — testing uses the default `execute-api`
  URL. Set `enable_api_custom_domain` to also get
  `console-api.<deployment>.<domain>`.
