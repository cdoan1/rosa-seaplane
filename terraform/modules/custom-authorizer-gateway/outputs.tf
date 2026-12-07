# =============================================================================
# Outputs
# =============================================================================

output "invoke_url" {
  description = "Browser API Gateway invoke URL (default execute-api URL unless a custom domain is configured)"
  value       = var.api_domain_name != null ? "https://${var.api_domain_name}" : aws_api_gateway_stage.browser.invoke_url
}

output "api_gateway_id" {
  description = "Browser API Gateway REST API ID"
  value       = aws_api_gateway_rest_api.browser.id
}

output "stage_name" {
  description = "Browser API Gateway stage name"
  value       = aws_api_gateway_stage.browser.stage_name
}

output "authorizer_function_name" {
  description = "Custom authorizer Lambda function name"
  value       = aws_lambda_function.authorizer.function_name
}

output "authorizer_ecr_repository_url" {
  description = "ECR repository URL the authorizer image is mirrored to"
  value       = aws_ecr_repository.authorizer.repository_url
}

# -----------------------------------------------------------------------------
# Custom Domain (only populated when api_domain_name is set)
# -----------------------------------------------------------------------------

output "api_domain_name" {
  description = "Custom domain name for the browser API (e.g. console-api.us-east-1.int0.rosa.devshift.net)"
  value       = var.api_domain_name != null ? aws_api_gateway_domain_name.browser[0].domain_name : null
}

output "api_domain_regional_domain_name" {
  description = "API Gateway regional domain name — target for DNS alias/CNAME"
  value       = var.api_domain_name != null ? aws_api_gateway_domain_name.browser[0].regional_domain_name : null
}

output "api_domain_regional_zone_id" {
  description = "API Gateway regional hosted zone ID for Route53 alias records"
  value       = var.api_domain_name != null ? aws_api_gateway_domain_name.browser[0].regional_zone_id : null
}

# -----------------------------------------------------------------------------
# ALB / VPC Link
# -----------------------------------------------------------------------------

output "alb_dns_name" {
  description = "Internal browser API ALB DNS name"
  value       = aws_lb.browser.dns_name
}

output "target_group_arn" {
  description = "Browser ALB target group ARN — needs a TargetGroupBinding in Kubernetes so platform-api pods register to it"
  value       = aws_lb_target_group.browser.arn
}

output "vpc_link_id" {
  description = "VPC Link ID"
  value       = aws_apigatewayv2_vpc_link.browser.id
}
