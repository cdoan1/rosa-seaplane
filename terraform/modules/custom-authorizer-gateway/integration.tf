# =============================================================================
# API Gateway Integrations
#
# HTTP_PROXY integration forwards requests to the internal ALB via VPC Link.
# Authorizer context (installer role ARN, org, user) is injected as headers
# for the platform API backend's authorization decisions.
# =============================================================================

# -----------------------------------------------------------------------------
# Proxy Integration: {proxy+}
# -----------------------------------------------------------------------------

resource "aws_api_gateway_integration" "proxy" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.proxy.id
  http_method             = aws_api_gateway_method.proxy.http_method
  type                    = "HTTP_PROXY"
  integration_http_method = "ANY"
  connection_type         = "VPC_LINK"
  connection_id           = aws_apigatewayv2_vpc_link.main.id
  integration_target      = aws_lb.browser.arn # Required for VPC Link v2 + ALB
  uri                     = "http://${aws_lb.browser.dns_name}/{proxy}"

  request_parameters = {
    "integration.request.path.proxy" = "method.request.path.proxy"

    # Forward authorizer-provided identity to the backend. The authorizer
    # validated the JWT and allowlisted the org; the backend consumes these
    # headers for Cedar-based authorization.
    "integration.request.header.X-Installer-Role-Arn" = "context.authorizer.installer_role_arn"
    "integration.request.header.X-Org-Id"             = "context.authorizer.org_id"
    "integration.request.header.X-User-Id"            = "context.authorizer.user_id"
  }
}

# -----------------------------------------------------------------------------
# Root Integration: /
# -----------------------------------------------------------------------------

resource "aws_api_gateway_integration" "root" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_rest_api.main.root_resource_id
  http_method             = aws_api_gateway_method.root.http_method
  type                    = "HTTP_PROXY"
  integration_http_method = "ANY"
  connection_type         = "VPC_LINK"
  connection_id           = aws_apigatewayv2_vpc_link.main.id
  integration_target      = aws_lb.browser.arn
  uri                     = "http://${aws_lb.browser.dns_name}/"

  request_parameters = {
    "integration.request.header.X-Installer-Role-Arn" = "context.authorizer.installer_role_arn"
    "integration.request.header.X-Org-Id"             = "context.authorizer.org_id"
    "integration.request.header.X-User-Id"            = "context.authorizer.user_id"
  }
}
