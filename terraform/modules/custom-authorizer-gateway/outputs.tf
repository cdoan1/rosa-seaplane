# =============================================================================
# Outputs
# =============================================================================

# -----------------------------------------------------------------------------
# API Gateway
# -----------------------------------------------------------------------------

output "api_gateway_id" {
  description = "Browser API Gateway REST API ID"
  value       = aws_api_gateway_rest_api.main.id
}

output "api_gateway_arn" {
  description = "Browser API Gateway REST API ARN"
  value       = aws_api_gateway_rest_api.main.arn
}

output "invoke_url" {
  description = "Browser API Gateway invoke URL (use this for testing)"
  value       = aws_api_gateway_stage.main.invoke_url
}

output "stage_name" {
  description = "Browser API Gateway stage name"
  value       = aws_api_gateway_stage.main.stage_name
}

# -----------------------------------------------------------------------------
# Lambda Authorizer
# -----------------------------------------------------------------------------

output "authorizer_lambda_arn" {
  description = "Custom authorizer Lambda function ARN"
  value       = aws_lambda_function.authorizer.arn
}

output "authorizer_lambda_name" {
  description = "Custom authorizer Lambda function name"
  value       = aws_lambda_function.authorizer.function_name
}

output "authorizer_artifact_bucket" {
  description = "S3 bucket holding the authorizer deployment package — upload lambda/custom-authorizer/dist/custom-authorizer.zip here"
  value       = aws_s3_bucket.authorizer_artifacts.id
}

# -----------------------------------------------------------------------------
# VPC Link
# -----------------------------------------------------------------------------

output "vpc_link_id" {
  description = "VPC Link ID"
  value       = aws_apigatewayv2_vpc_link.main.id
}

output "vpc_link_arn" {
  description = "VPC Link ARN"
  value       = aws_apigatewayv2_vpc_link.main.arn
}

# -----------------------------------------------------------------------------
# ALB
# -----------------------------------------------------------------------------

output "alb_arn" {
  description = "Internal browser API ALB ARN"
  value       = aws_lb.browser.arn
}

output "alb_dns_name" {
  description = "Internal browser API ALB DNS name"
  value       = aws_lb.browser.dns_name
}

output "target_group_arn" {
  description = "Target group ARN for TargetGroupBinding"
  value       = aws_lb_target_group.browser.arn
}

# -----------------------------------------------------------------------------
# Security Groups
# -----------------------------------------------------------------------------

output "alb_security_group_id" {
  description = "ALB security group ID"
  value       = aws_security_group.alb.id
}

output "vpc_link_security_group_id" {
  description = "VPC Link security group ID"
  value       = aws_security_group.vpc_link.id
}

# -----------------------------------------------------------------------------
# Helper Commands
# -----------------------------------------------------------------------------

output "test_command" {
  description = "curl command to test the browser API"
  value       = <<-EOT
    curl -H "Authorization: Bearer $TOKEN" \
      -H "X-Installer-Role-Arn: arn:aws:iam::ACCOUNT:role/seaplane-installer" \
      ${aws_api_gateway_stage.main.invoke_url}/api/v0/live
  EOT
}

# -----------------------------------------------------------------------------
# Custom Domain (only populated when api_domain_name is set)
# -----------------------------------------------------------------------------

output "api_domain_name" {
  description = "Custom domain name for the browser API (e.g. console-api.us-east-1.int0.rosa.devshift.net)"
  value       = var.api_domain_name
}

output "api_domain_regional_domain_name" {
  description = "API Gateway regional domain name — target for DNS alias/CNAME"
  value       = var.api_domain_name != null ? aws_api_gateway_domain_name.api[0].regional_domain_name : null
}

output "api_domain_regional_zone_id" {
  description = "API Gateway regional hosted zone ID for Route53 alias records"
  value       = var.api_domain_name != null ? aws_api_gateway_domain_name.api[0].regional_zone_id : null
}
