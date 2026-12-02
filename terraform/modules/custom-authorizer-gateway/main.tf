# =============================================================================
# Browser API Gateway REST API (Custom Lambda Authorizer)
#
# Creates a REST API for browser/console traffic authenticated by a custom
# REQUEST-type Lambda authorizer (see lambda/custom-authorizer/):
#
#   1. The browser sends the RH SSO JWT in the Authorization header and the
#      installer role ARN in the X-Installer-Role-Arn header.
#   2. The authorizer validates the JWT against the issuer's JWKS, requires
#      the org to be allowlisted, and forwards installer_role_arn / org_id /
#      user_id in the authorizer context.
#   3. The {proxy+} catch-all forwards requests to the internal ALB via VPC
#      Link, injecting the identity as X-Installer-Role-Arn / X-Org-Id /
#      X-User-Id headers for the platform API backend.
#
# PoC scope (ROSAENG-77025/77029): no DynamoDB account-linking checks.
# =============================================================================

# -----------------------------------------------------------------------------
# Data Sources
# -----------------------------------------------------------------------------

locals {
  common_tags = {
    function  = "platform-api"
    module    = "custom-authorizer-gateway"
    ManagedBy = "terraform"
  }
}

# -----------------------------------------------------------------------------
# REST API
# -----------------------------------------------------------------------------

resource "aws_api_gateway_rest_api" "main" {
  name        = "${var.regional_id}-browser-api"
  description = var.api_description

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api"
  })
}

# -----------------------------------------------------------------------------
# Proxy Resource: {proxy+}
#
# Catches all paths and forwards them to the backend.
# The backend service handles its own routing.
# -----------------------------------------------------------------------------

resource "aws_api_gateway_resource" "proxy" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "{proxy+}"
}

# -----------------------------------------------------------------------------
# Method: ANY on {proxy+}
#
# Accepts all HTTP methods authenticated by the custom Lambda authorizer.
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method" "proxy" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = aws_api_gateway_resource.proxy.id
  http_method   = "ANY"
  authorization = "REQUEST"
  authorizer_id = aws_api_gateway_authorizer.main.id

  request_parameters = {
    "method.request.path.proxy" = true
  }
}

# -----------------------------------------------------------------------------
# Root Resource Method: ANY on /
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method" "root" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = aws_api_gateway_rest_api.main.root_resource_id
  http_method   = "ANY"
  authorization = "REQUEST"
  authorizer_id = aws_api_gateway_authorizer.main.id
}

# -----------------------------------------------------------------------------
# Deployment and Stage
# -----------------------------------------------------------------------------

resource "aws_api_gateway_deployment" "main" {
  rest_api_id = aws_api_gateway_rest_api.main.id

  # Ensure deployment happens after all resources are created
  depends_on = [
    aws_api_gateway_integration.proxy,
    aws_api_gateway_integration.root,
  ]

  # Force new deployment when configuration changes
  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.proxy.id,
      aws_api_gateway_method.proxy.id,
      aws_api_gateway_method.root.id,
      aws_api_gateway_integration.proxy.id,
      aws_api_gateway_integration.root.id,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "main" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  deployment_id = aws_api_gateway_deployment.main.id
  stage_name    = var.stage_name

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-${var.stage_name}"
  })
}

# -----------------------------------------------------------------------------
# Method Settings — metrics and throttling
#
# No execution logging or data tracing by default: the authorizer context and
# request headers carry customer identity (PII consideration).
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method_settings" "main" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  stage_name  = aws_api_gateway_stage.main.stage_name
  method_path = "*/*"

  settings {
    metrics_enabled        = var.metrics_enabled
    logging_level          = "OFF"
    data_trace_enabled     = false
    throttling_burst_limit = var.throttling_burst_limit
    throttling_rate_limit  = var.throttling_rate_limit
  }
}
