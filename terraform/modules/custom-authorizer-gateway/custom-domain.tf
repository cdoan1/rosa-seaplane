# =============================================================================
# Custom Domain (Optional)
#
# When api_domain_name is set (e.g. console-api.<deployment>.<domain>),
# creates:
# - ACM certificate with DNS validation
# - Route53 validation records
# - API Gateway custom domain name (REGIONAL)
# - Base path mapping to the stage
# - Route53 alias record
# =============================================================================

resource "aws_acm_certificate" "browser" {
  count = var.api_domain_name != null ? 1 : 0

  domain_name       = var.api_domain_name
  validation_method = "DNS"

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-cert"
  })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  count = var.api_domain_name != null ? 1 : 0

  zone_id         = var.regional_hosted_zone_id
  name            = tolist(aws_acm_certificate.browser[0].domain_validation_options)[0].resource_record_name
  type            = tolist(aws_acm_certificate.browser[0].domain_validation_options)[0].resource_record_type
  ttl             = 300
  records         = [tolist(aws_acm_certificate.browser[0].domain_validation_options)[0].resource_record_value]
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "browser" {
  count = var.api_domain_name != null ? 1 : 0

  certificate_arn         = aws_acm_certificate.browser[0].arn
  validation_record_fqdns = [aws_route53_record.cert_validation[0].fqdn]
}

resource "aws_api_gateway_domain_name" "browser" {
  count = var.api_domain_name != null ? 1 : 0

  domain_name              = var.api_domain_name
  regional_certificate_arn = aws_acm_certificate_validation.browser[0].certificate_arn

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-domain"
  })
}

resource "aws_api_gateway_base_path_mapping" "browser" {
  count = var.api_domain_name != null ? 1 : 0

  api_id      = aws_api_gateway_rest_api.browser.id
  stage_name  = aws_api_gateway_stage.browser.stage_name
  domain_name = aws_api_gateway_domain_name.browser[0].domain_name
}

resource "aws_route53_record" "browser" {
  count = var.api_domain_name != null ? 1 : 0

  zone_id = var.regional_hosted_zone_id
  name    = var.api_domain_name
  type    = "A"

  alias {
    name                   = aws_api_gateway_domain_name.browser[0].regional_domain_name
    zone_id                = aws_api_gateway_domain_name.browser[0].regional_zone_id
    evaluate_target_health = true
  }
}
