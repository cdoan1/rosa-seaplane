# =============================================================================
# API Gateway Integrations
#
# HTTP_PROXY integration forwards requests to the internal ALB via VPC Link.
# Identity headers are NOT taken from the client request: they are injected
# from the authorizer's policy context, so a browser client cannot spoof
# X-Installer-Role-Arn / X-Org-Id / X-User-Id. Only parameters listed here
# are forwarded by API Gateway.
# =============================================================================

# -----------------------------------------------------------------------------
# Proxy Integration: {proxy+}
# -----------------------------------------------------------------------------

resource "aws_api_gateway_integration" "proxy" {
  rest_api_id             = aws_api_gateway_rest_api.browser.id
  resource_id             = aws_api_gateway_resource.proxy.id
  http_method             = aws_api_gateway_method.proxy.http_method
  type                    = "HTTP_PROXY"
  integration_http_method = "ANY"
  connection_type         = "VPC_LINK"
  connection_id           = aws_apigatewayv2_vpc_link.browser.id
  integration_target      = aws_lb.browser.arn # Required for VPC Link v2 + ALB
  uri                     = "http://${aws_lb.browser.dns_name}/{proxy}"

  request_parameters = {
    "integration.request.path.proxy" = "method.request.path.proxy"

    # Identity headers from the authorizer context (not client-controlled)
    "integration.request.header.X-Installer-Role-Arn" = "context.authorizer.installerRoleArn"
    "integration.request.header.X-Org-Id"             = "context.authorizer.orgId"
    "integration.request.header.X-User-Id"            = "context.authorizer.userId"
  }
}

# -----------------------------------------------------------------------------
# Root Integration: /
# -----------------------------------------------------------------------------

resource "aws_api_gateway_integration" "root" {
  rest_api_id             = aws_api_gateway_rest_api.browser.id
  resource_id             = aws_api_gateway_rest_api.browser.root_resource_id
  http_method             = aws_api_gateway_method.root.http_method
  type                    = "HTTP_PROXY"
  integration_http_method = "ANY"
  connection_type         = "VPC_LINK"
  connection_id           = aws_apigatewayv2_vpc_link.browser.id
  integration_target      = aws_lb.browser.arn # Required for VPC Link v2 + ALB
  uri                     = "http://${aws_lb.browser.dns_name}/"

  request_parameters = {
    "integration.request.header.X-Installer-Role-Arn" = "context.authorizer.installerRoleArn"
    "integration.request.header.X-Org-Id"             = "context.authorizer.orgId"
    "integration.request.header.X-User-Id"            = "context.authorizer.userId"
  }
}
