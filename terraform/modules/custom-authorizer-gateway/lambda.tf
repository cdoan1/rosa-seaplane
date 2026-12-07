# =============================================================================
# Custom Authorizer Lambda
#
# Container-image Lambda (package_type = "Image") built from the
# rosa-custom-authorizer module in rosa-seaplane-api. Validates browser
# console JWTs against the OIDC issuer's JWKS and the org allowlist.
#
# The Lambda needs no AWS API permissions beyond logging: it only makes
# outbound HTTPS calls to the issuer's JWKS endpoint.
# =============================================================================

# =============================================================================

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

# CloudWatch Logs: Lambda requires explicit logs:CreateLogGroup/
# CreateLogStream/PutLogEvents on the execution role (same pattern as
# modules/zoa-lambda).
resource "aws_iam_role_policy_attachment" "authorizer_logs" {
  role       = aws_iam_role.authorizer.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_cloudwatch_log_group" "authorizer" {
  name              = "/aws/lambda/${var.regional_id}-browser-api-authorizer"
  retention_in_days = var.lambda_log_retention_in_days

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-authorizer-logs"
  })
}

resource "aws_lambda_function" "authorizer" {
  function_name = "${var.regional_id}-browser-api-authorizer"
  description   = "Browser API Gateway custom authorizer (OIDC JWT + org allowlist)"
  role          = aws_iam_role.authorizer.arn

  # Container image deployment — the source image (quay) is mirrored to
  # ECR by ecr.tf (Lambda can only pull from ECR), then deployed from there.
  # Note: with use_fips_endpoint the repository URL is ecr-fips.*, which
  # Lambda rejects — normalize to the standard ECR endpoint (same repo as
  # the zoa module does).
  package_type = "Image"
  image_uri    = "${replace(aws_ecr_repository.authorizer.repository_url, "ecr-fips", "ecr")}:${var.lambda_image_tag}"

  architectures = [var.lambda_architecture] # image must be published for this arch (Containerfile cross-compiles via GOARCH)

  memory_size = var.lambda_memory_size
  timeout     = var.lambda_timeout

  environment {
    variables = merge({
      OIDC_ISSUER_URL = var.oidc_issuer_url
      ORG_ALLOWLIST   = join(",", var.org_allowlist)
      ORG_CLAIM       = var.org_claim
    }, var.jwks_url != "" ? { JWKS_URL = var.jwks_url } : {})
  }

  depends_on = [aws_cloudwatch_log_group.authorizer, null_resource.mirror_authorizer]

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-authorizer"
  })
}

# Allow API Gateway to invoke the authorizer for any method/stage of this API.
resource "aws_lambda_permission" "authorizer" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.authorizer.function_name
  principal     = "apigateway.amazonaws.com"

  source_arn = "arn:aws:execute-api:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:${aws_api_gateway_rest_api.browser.id}/*/*"
}
