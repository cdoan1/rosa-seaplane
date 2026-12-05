# =============================================================================
# API Gateway REST API (browser)
#
# REST API with a REQUEST-type Lambda custom authorizer and a {proxy+}
# catch-all resource that forwards requests to the platform-api backend
# through a VPC Link and a dedicated internal ALB.
# =============================================================================

# -----------------------------------------------------------------------------
# Data Sources
# -----------------------------------------------------------------------------

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  common_tags = {
    function  = "browser-api-gateway"
    module    = "custom-authorizer-gateway"
    ManagedBy = "terraform"
  }
}

# -----------------------------------------------------------------------------
# REST API
# -----------------------------------------------------------------------------

resource "aws_api_gateway_rest_api" "browser" {
  name        = "${var.regional_id}-browser-api"
  description = var.api_description

  # Binary media types — API GW passes these payloads through as-is
  # without text encoding (kept consistent with the regional API gateway).
  binary_media_types = ["application/x-protobuf"]

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api"
  })
}

# -----------------------------------------------------------------------------
# Proxy Resource: {proxy+}
# -----------------------------------------------------------------------------

resource "aws_api_gateway_resource" "proxy" {
  rest_api_id = aws_api_gateway_rest_api.browser.id
  parent_id   = aws_api_gateway_rest_api.browser.root_resource_id
  path_part   = "{proxy+}"
}

# -----------------------------------------------------------------------------
# Method: ANY on {proxy+}
#
# Authorization is delegated to the REQUEST-type Lambda authorizer. The
# Authorization header is the authorizer's identity source: API Gateway
# returns 401 (without invoking the Lambda) when it is missing, and the
# authorizer returns a Deny policy (403) for invalid tokens or orgs.
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method" "proxy" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  resource_id   = aws_api_gateway_resource.proxy.id
  http_method   = "ANY"
  authorization = "CUSTOM"
  authorizer_id = aws_api_gateway_authorizer.browser.id

  request_parameters = {
    "method.request.path.proxy" = true
  }
}

# -----------------------------------------------------------------------------
# Root Resource Method: ANY on /
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method" "root" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  resource_id   = aws_api_gateway_rest_api.browser.root_resource_id
  http_method   = "ANY"
  authorization = "CUSTOM"
  authorizer_id = aws_api_gateway_authorizer.browser.id
}

# -----------------------------------------------------------------------------
# REQUEST-type Custom Authorizer
#
# identity_source = Authorization header only: a missing header yields 401
# from the gateway itself; the installer role header is deliberately NOT an
# identity source so a missing role surfaces as an authorizer Deny (403).
# -----------------------------------------------------------------------------

resource "aws_api_gateway_authorizer" "browser" {
  name                             = "${var.regional_id}-browser-api-authorizer"
  rest_api_id                      = aws_api_gateway_rest_api.browser.id
  type                             = "REQUEST"
  authorizer_uri                   = aws_lambda_function.authorizer.invoke_arn
  identity_source                  = "method.request.header.Authorization"
  authorizer_result_ttl_in_seconds = var.authorizer_result_ttl_in_seconds

  depends_on = [aws_lambda_permission.authorizer]
}

# -----------------------------------------------------------------------------
# Deployment and Stage
# -----------------------------------------------------------------------------

resource "aws_api_gateway_deployment" "browser" {
  rest_api_id = aws_api_gateway_rest_api.browser.id

  depends_on = [
    aws_api_gateway_integration.proxy,
    aws_api_gateway_integration.root,
    aws_api_gateway_integration_response.options_proxy,
    aws_api_gateway_integration_response.options_root,
  ]

  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.proxy.id,
      aws_api_gateway_method.proxy.id,
      aws_api_gateway_method.root.id,
      aws_api_gateway_authorizer.browser.id,
      aws_api_gateway_integration.proxy.id,
      aws_api_gateway_integration.root.id,
      aws_api_gateway_method.options_proxy.id,
      aws_api_gateway_method.options_root.id,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

# CloudWatch Log Group for API Gateway access logs.
#
# NOTE: access logging requires the account-level
# aws_api_gateway_account.cloudwatch_role_arn setting, which the
# api-gateway module (always deployed) already configures for this
# account/region.
resource "aws_cloudwatch_log_group" "access" {
  name              = "/aws/api-gateway/${var.regional_id}-browser/${var.stage_name}/access"
  retention_in_days = var.access_log_retention_in_days

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-access-logs"
  })
}

resource "aws_api_gateway_stage" "browser" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  deployment_id = aws_api_gateway_deployment.browser.id
  stage_name    = var.stage_name

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.access.arn
    format = jsonencode({
      requestId          = "$context.requestId"
      ip                 = "$context.identity.sourceIp"
      requestTime        = "$context.requestTime"
      httpMethod         = "$context.httpMethod"
      resourcePath       = "$context.resourcePath"
      status             = "$context.status"
      protocol           = "$context.protocol"
      responseLength     = "$context.responseLength"
      errorMessage       = "$context.error.message"
      errorType          = "$context.error.responseType"
      integrationLatency = "$context.integrationLatency"
      responseLatency    = "$context.responseLatency"
      authorizerError    = "$context.authorizer.error"
    })
  }

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-${var.stage_name}"
  })

  depends_on = [aws_cloudwatch_log_group.access]
}

# -----------------------------------------------------------------------------
# Method Settings — metrics, execution logging, throttling
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method_settings" "browser" {
  rest_api_id = aws_api_gateway_rest_api.browser.id
  stage_name  = aws_api_gateway_stage.browser.stage_name
  method_path = "*/*"

  settings {
    metrics_enabled        = var.metrics_enabled
    logging_level          = var.logging_level
    data_trace_enabled     = var.data_trace_enabled
    throttling_burst_limit = var.throttling_burst_limit
    throttling_rate_limit  = var.throttling_rate_limit
  }
}

# -----------------------------------------------------------------------------
# System Use Notification (FedRAMP AC-08) — mirror the regional API gateway
# -----------------------------------------------------------------------------

locals {
  system_use_notification = "WARNING: This system is for authorized use only. Users (authorized or unauthorized) have no explicit or implicit expectation of privacy. Any or all uses of this system and all files on this system may be intercepted, monitored, recorded, copied, audited, inspected, and disclosed to authorized site, company, and law enforcement personnel, as well as authorized officials of other agencies. By using this system, the user consents to such interception, monitoring, recording, copying, auditing, inspection, and disclosure to authorized site or company personnel. Unauthorized or improper use of this system may result in civil and criminal penalties and administrative or disciplinary action, as appropriate."
}

resource "aws_api_gateway_gateway_response" "unauthorized" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  response_type = "UNAUTHORIZED"
  status_code   = "401"

  response_parameters = {
    "gatewayresponse.header.Warning"                     = "'${local.system_use_notification}'"
    "gatewayresponse.header.X-System-Use-Notification"   = "'${local.system_use_notification}'"
    "gatewayresponse.header.Access-Control-Allow-Origin" = "'${var.allowed_origin}'"
  }

  response_templates = {
    "application/json" = jsonencode({
      message               = "Unauthorized"
      systemUseNotification = local.system_use_notification
    })
  }
}

resource "aws_api_gateway_gateway_response" "access_denied" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  response_type = "ACCESS_DENIED"
  status_code   = "403"

  response_parameters = {
    "gatewayresponse.header.Warning"                     = "'${local.system_use_notification}'"
    "gatewayresponse.header.X-System-Use-Notification"   = "'${local.system_use_notification}'"
    "gatewayresponse.header.Access-Control-Allow-Origin" = "'${var.allowed_origin}'"
  }

  response_templates = {
    "application/json" = jsonencode({
      message               = "Access Denied"
      systemUseNotification = local.system_use_notification
    })
  }
}
