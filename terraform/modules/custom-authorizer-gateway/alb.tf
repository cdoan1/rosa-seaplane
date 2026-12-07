# =============================================================================
# Internal Application Load Balancer (browser)
#
# Dedicated internal ALB in front of the platform-api pods, with its own
# target group (a target group can only be attached to one ALB). The pods
# register to this target group via a second TargetGroupBinding in the
# seaplane-api chart, in addition to the api-gateway module's binding.
#
# Flow: Browser API Gateway -> VPC Link -> ALB -> browser target group -> Pods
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

# Dedicated browser target group. A target group can be attached to only one
# ALB (TargetGroupAssociationLimit), so the browser ALB cannot reuse the
# api-gateway module's target group. Pods register to both target groups
# via separate LBC TargetGroupBindings (see the seaplane-api chart).
resource "aws_lb_target_group" "browser" {
  name        = "${var.regional_id}-brw-api"
  port        = var.target_port
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip" # Required for TargetGroupBinding

  health_check {
    enabled             = true
    path                = var.health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = var.health_check_timeout
    interval            = var.health_check_interval
    matcher             = "200"
  }

  tags = merge(local.common_tags, {
    Name                   = "${var.regional_id}-browser-api"
    "eks:eks-cluster-name" = var.cluster_name
  })
}

resource "aws_lb_listener" "browser" {
  load_balancer_arn = aws_lb.browser.arn
  port              = 80
  protocol          = "HTTP"
  tags              = local.common_tags

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.browser.arn
  }
}
