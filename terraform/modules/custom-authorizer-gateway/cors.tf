# =============================================================================
# CORS (browser console cross-origin access)
#
# The console app is served from a different origin than the API
# (e.g. *.devshift.org console vs execute-api / custom API domain), so
# browsers enforce preflight (OPTIONS) and require Access-Control-* response
# headers. OPTIONS is answered by the gateway itself (MOCK integration,
# no authorizer) and never reaches the backend.
#
# NOTE: 4xx/5xx gateway responses (401 missing token, 403 authorizer deny,
# 429 throttle) do not pass through integration responses; their CORS
# headers are added via the DEFAULT_4XX / DEFAULT_5XX gateway responses in
# main.tf. Without those, browser clients cannot read error statuses.
# =============================================================================

# -----------------------------------------------------------------------------
# OPTIONS on {proxy+}
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method" "options_proxy" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  resource_id   = aws_api_gateway_resource.proxy.id
  http_method   = "OPTIONS"
  authorization = "NONE" # preflight carries no credentials
}

resource "aws_api_gateway_integration" "options_proxy" {
  rest_api_id             = aws_api_gateway_rest_api.browser.id
  resource_id             = aws_api_gateway_resource.proxy.id
  http_method             = aws_api_gateway_method.options_proxy.http_method
  type                    = "MOCK"
  integration_http_method = "OPTIONS"

  request_templates = {
    "application/json" = jsonencode({ statusCode = 200 })
  }
}

resource "aws_api_gateway_method_response" "options_proxy" {
  rest_api_id = aws_api_gateway_rest_api.browser.id
  resource_id = aws_api_gateway_resource.proxy.id
  http_method = aws_api_gateway_method.options_proxy.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
    "method.response.header.Access-Control-Max-Age"       = true
  }
}

resource "aws_api_gateway_integration_response" "options_proxy" {
  rest_api_id = aws_api_gateway_rest_api.browser.id
  resource_id = aws_api_gateway_resource.proxy.id
  http_method = aws_api_gateway_method.options_proxy.http_method
  status_code = aws_api_gateway_method_response.options_proxy.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Authorization,Content-Type,X-Amz-Date,X-Amz-Security-Token'"
    "method.response.header.Access-Control-Allow-Methods" = "'DELETE,GET,HEAD,OPTIONS,PATCH,POST,PUT'"
    "method.response.header.Access-Control-Allow-Origin"  = "'${var.allowed_origin}'"
    "method.response.header.Access-Control-Max-Age"       = "'3600'"
  }
}

# -----------------------------------------------------------------------------
# OPTIONS on /
# -----------------------------------------------------------------------------

resource "aws_api_gateway_method" "options_root" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  resource_id   = aws_api_gateway_rest_api.browser.root_resource_id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "options_root" {
  rest_api_id             = aws_api_gateway_rest_api.browser.id
  resource_id             = aws_api_gateway_rest_api.browser.root_resource_id
  http_method             = aws_api_gateway_method.options_root.http_method
  type                    = "MOCK"
  integration_http_method = "OPTIONS"

  request_templates = {
    "application/json" = jsonencode({ statusCode = 200 })
  }
}

resource "aws_api_gateway_method_response" "options_root" {
  rest_api_id = aws_api_gateway_rest_api.browser.id
  resource_id = aws_api_gateway_rest_api.browser.root_resource_id
  http_method = aws_api_gateway_method.options_root.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
    "method.response.header.Access-Control-Max-Age"       = true
  }
}

resource "aws_api_gateway_integration_response" "options_root" {
  rest_api_id = aws_api_gateway_rest_api.browser.id
  resource_id = aws_api_gateway_rest_api.browser.root_resource_id
  http_method = aws_api_gateway_method.options_root.http_method
  status_code = aws_api_gateway_method_response.options_root.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Authorization,Content-Type,X-Amz-Date,X-Amz-Security-Token'"
    "method.response.header.Access-Control-Allow-Methods" = "'DELETE,GET,HEAD,OPTIONS,PATCH,POST,PUT'"
    "method.response.header.Access-Control-Allow-Origin"  = "'${var.allowed_origin}'"
    "method.response.header.Access-Control-Max-Age"       = "'3600'"
  }
}

# -----------------------------------------------------------------------------
# Gateway Responses (4xx/5xx) with CORS headers
#
# Errors generated by the gateway itself (401 missing token, 403 authorizer
# deny, 429 throttle, 5xx) bypass integration responses, so browser clients
# cannot read their status/body without Access-Control-Allow-Origin here.
# UNAUTHORIZED and ACCESS_DENIED are covered in main.tf.
# -----------------------------------------------------------------------------

resource "aws_api_gateway_gateway_response" "default_4xx" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  response_type = "DEFAULT_4XX"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Origin" = "'${var.allowed_origin}'"
  }
}

resource "aws_api_gateway_gateway_response" "default_5xx" {
  rest_api_id   = aws_api_gateway_rest_api.browser.id
  response_type = "DEFAULT_5XX"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Origin" = "'${var.allowed_origin}'"
  }
}
