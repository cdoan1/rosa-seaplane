# Testing the Custom Authorizer / Browser API Gateway

The browser API Gateway is a single-stage provision: set the config, run
the pipeline (or ephemeral provisioning), and test against the deployed
gateway. There is no separate build stage in this repo — the authorizer
Lambda image is built and pushed by CI from
[rosa-seaplane-api](https://github.com/openshift-online/rosa-seaplane-api)
(`custom-authorizer/` module).

## Prerequisites

- The `rosa-custom-authorizer` image must exist in a registry the
  provisioner can reach with skopeo (default
  `quay.io/openshift-online/rosa-custom-authorizer`). For pre-merge or
  ephemeral testing, push a branch image by hand from rosa-seaplane-api:

  ```bash
  # in a clone of rosa-seaplane-api, on your feature branch
  make image-push-authorizer IMAGE_TAG=<tag>
  ```

  The module mirrors the image into an ECR repository in the RC account
  (`<regional_id>-browser-api-authorizer`) — AWS Lambda can only pull
  container images from ECR, so the source registry must be reachable by
  the CodeBuild platform image (which provides skopeo), not by Lambda.

- An OIDC issuer that mints browser JWTs and serves JWKS:
  - dev/test: a Keycloak realm
  - prod: the RH SSO realm

## Enable the gateway

In the environment config (e.g. an ephemeral override):

```yaml
regional_cluster:
  enable_browser_api_gateway: true
  browser_api_oidc_issuer_url: "https://keycloak.example.test/realms/seaplane"
  browser_api_org_allowlist: ["<org-id>"]

  # only needed when testing a branch image
  browser_api_lambda_source_image: "quay.io/cdoan0/rosa-custom-authorizer"
  browser_api_lambda_image_tag: "dev-hcp"
```

`render.py` fails if `enable_browser_api_gateway` is set without
`browser_api_oidc_issuer_url` and `browser_api_org_allowlist`.

Provisioning creates, in one stage:

- the authorizer Lambda (container image, `package_type = "Image"`)
- the REST API with the REQUEST-type authorizer and `prod` stage
- a dedicated internal ALB + VPC Link forwarding to the platform-api
  target group (the same one the regional SigV4 gateway uses)

The invoke URL is in the terraform output `browser_api_invoke_url`
(`console-api.<deployment>.<domain>` when
`regional_cluster.enable_api_custom_domain` is also set).

## Smoke tests

Get the invoke URL (from the pipeline output or `terraform output`), then:

```bash
URL="https://<execute-api-or-custom-domain>/api/v0/live"

# 401: missing Authorization header (gateway rejects on identity source)
curl -s -o /dev/null -w '%{http_code}\n' "$URL"

# 403: invalid token (authorizer Deny)
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer not-a-jwt" \
  -H "X-Installer-Role-Arn: arn:aws:iam::123456789012:role/installer" "$URL"

# 403: valid token, org not allowlisted / missing installer role
TOKEN=$(...get an OIDC token from the issuer...)
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $TOKEN" "$URL"
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $TOKEN" \
  -H "X-Installer-Role-Arn: arn:aws:iam::123456789012:role/installer" "$URL"  # wrong org

# 200: valid token + allowlisted org + installer role
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $TOKEN" \
  -H "X-Installer-Role-Arn: arn:aws:iam::123456789012:role/installer" "$URL"
```

Verify the backend received the authorizer-derived identity headers
(check platform-api logs, or an endpoint that echoes request headers).

## Authorizer logs

The Lambda logs to CloudWatch at
`/aws/lambda/<regional_id>-browser-api-authorizer` (allow/deny lines with
org ID and user). API Gateway access logs are at
`/aws/api-gateway/<regional_id>-browser/prod/access`.
