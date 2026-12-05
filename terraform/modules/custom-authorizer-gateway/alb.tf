# =============================================================================
# Internal Application Load Balancer (browser)
#
# Dedicated internal ALB in front of the platform-api pods. The listener
# forwards to the platform-api target group created by the api-gateway
# module, so pods register once via a single TargetGroupBinding and both
# gateways can share the same backend.
#
# Flow: Browser API Gateway -> VPC Link -> ALB -> platform-api target group -> Pods
#
# The listener is deliberately HTTP (port 80): TLS terminates at the API
# Gateway regional endpoint (the trust boundary), and traffic stays inside
# the VPC on private subnets — same pattern as the api-gateway module's ALB.
# =============================================================================

resource "aws_lb" "browser" {
  name               = "${var.regional_id}-browser"
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.private_subnet_ids

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api"
  })
}

resource "aws_lb_listener" "browser" {
  load_balancer_arn = aws_lb.browser.arn
  port              = 80
  protocol          = "HTTP"
  tags              = local.common_tags

  default_action {
    type             = "forward"
    target_group_arn = var.platform_target_group_arn
  }
}
