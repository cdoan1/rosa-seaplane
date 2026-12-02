# =============================================================================
# Lambda Custom Authorizer
#
# Deploys the custom-authorizer Lambda (built from lambda/custom-authorizer/)
# and registers it as the API Gateway REQUEST authorizer.
#
# The deployment package is expected in S3 (uploaded by the pipeline after
# `make authorizer-build`); the module never builds it.
# =============================================================================

# -----------------------------------------------------------------------------
# Execution Role
# -----------------------------------------------------------------------------

resource "aws_iam_role" "authorizer" {
  name = "${var.regional_id}-browser-api-authorizer"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-authorizer"
  })
}

# CloudWatch Logs only — the authorizer is stateless (no DynamoDB in the PoC)
# and only needs outbound HTTPS to the OIDC issuer's JWKS endpoint.
resource "aws_iam_role_policy" "authorizer_logs" {
  name = "cloudwatch-logs"
  role = aws_iam_role.authorizer.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
      ]
      Resource = "${aws_cloudwatch_log_group.authorizer.arn}:*"
    }]
  })
}

resource "aws_cloudwatch_log_group" "authorizer" {
  name              = "/aws/lambda/${var.regional_id}-browser-api-authorizer"
  retention_in_days = 90

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-authorizer"
  })
}

# -----------------------------------------------------------------------------
# Lambda Function
#
# provided.al2023 with a Go binary named "bootstrap" (see build.sh).
# The Lambda is NOT attached to the VPC: it only needs outbound internet
# access to fetch the issuer's JWKS, and staying out of the VPC avoids NAT
# costs and cold-start overhead.
# -----------------------------------------------------------------------------

resource "aws_lambda_function" "authorizer" {
  function_name = "${var.regional_id}-browser-api-authorizer"
  role          = aws_iam_role.authorizer.arn
  runtime       = "provided.al2023"
  handler       = "bootstrap"
  architectures = ["arm64"]

  s3_bucket         = aws_s3_bucket.authorizer_artifacts.id
  s3_key            = var.lambda_s3_key
  s3_object_version = var.lambda_s3_object_version

  timeout     = 10
  memory_size = 176

  environment {
    variables = {
      OIDC_ISSUER_URL      = var.oidc_issuer_url
      ORG_ALLOWLIST        = join(",", var.org_allowlist)
      ORG_CLAIM            = var.org_claim
      JWKS_REFRESH_SECONDS = tostring(var.jwks_refresh_seconds)
      INSTALLER_ARN_HEADER = var.installer_arn_header
      INSTALLER_ARN_QUERY  = var.installer_arn_query_param
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-authorizer"
  })

  depends_on = [
    aws_iam_role_policy.authorizer_logs,
    aws_cloudwatch_log_group.authorizer,
  ]
}

# -----------------------------------------------------------------------------
# API Gateway Authorizer (REQUEST type)
#
# Identity source: the Authorization header. The X-Installer-Role-Arn header
# is read by the authorizer from the event but is not an identity source.
# A short result TTL (default 60s) keeps allowlist changes effective quickly;
# caching applies per identity source value (per token), not per user.
# -----------------------------------------------------------------------------

resource "aws_api_gateway_authorizer" "main" {
  name                             = "${var.regional_id}-browser-api-authorizer"
  rest_api_id                      = aws_api_gateway_rest_api.main.id
  type                             = "REQUEST"
  authorizer_uri                   = aws_lambda_function.authorizer.invoke_arn
  authorizer_result_ttl_in_seconds = var.authorizer_ttl_seconds
  identity_source                  = "method.request.header.Authorization"
}

# -----------------------------------------------------------------------------
# Invoke Permission
# -----------------------------------------------------------------------------

resource "aws_lambda_permission" "apigateway" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.authorizer.function_name
  principal     = "apigateway.amazonaws.com"

  # Restrict to this REST API's authorizer route (source_arn scoping)
  source_arn = "${aws_api_gateway_rest_api.main.execution_arn}/authorizers/${aws_api_gateway_authorizer.main.id}"
}
