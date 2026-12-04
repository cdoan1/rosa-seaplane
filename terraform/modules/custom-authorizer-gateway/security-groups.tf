# =============================================================================
# Security Groups
#
# Two security groups control traffic flow:
# 1. VPC Link SG - Attached to the VPC Link, allows outbound to ALB
# 2. ALB SG - Attached to the ALB, allows inbound from VPC Link and outbound to targets
# =============================================================================

# -----------------------------------------------------------------------------
# VPC Link Security Group
# -----------------------------------------------------------------------------

resource "aws_security_group" "vpc_link" {
  name        = "${var.regional_id}-browser-api-vpc-link"
  description = "Security group for browser API Gateway VPC Link"
  vpc_id      = var.vpc_id

  # Prevent Terraform from trying to detach VPC Link-managed ENIs
  revoke_rules_on_delete = false

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-vpc-link"
  })
}

resource "aws_vpc_security_group_egress_rule" "vpc_link_to_alb" {
  security_group_id            = aws_security_group.vpc_link.id
  description                  = "Allow traffic to browser API ALB"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb.id
  tags                         = local.common_tags
}

# -----------------------------------------------------------------------------
# ALB Security Group
# -----------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  name        = "${var.regional_id}-browser-api-alb"
  description = "Security group for internal browser API ALB"
  vpc_id      = var.vpc_id

  # Prevent Terraform from trying to detach ALB-managed ENIs
  revoke_rules_on_delete = false

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-alb"
  })
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_vpc_link" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Allow traffic from browser API Gateway VPC Link"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.vpc_link.id
  tags                         = local.common_tags
}

# Allow the ALB to send traffic to platform-api pods. The pods are already
# reachable from the api-gateway module's ALB, but this module's ALB uses
# dedicated security groups, so it needs its own node ingress rule.
resource "aws_vpc_security_group_egress_rule" "alb_to_targets" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Allow traffic to platform-api pods"
  ip_protocol                  = "tcp"
  from_port                    = var.target_port
  to_port                      = var.target_port
  referenced_security_group_id = var.node_security_group_id
  tags                         = local.common_tags
}

resource "aws_vpc_security_group_ingress_rule" "nodes_from_alb" {
  security_group_id            = var.node_security_group_id
  description                  = "Allow browser API ALB health checks and traffic to pods"
  ip_protocol                  = "tcp"
  from_port                    = var.target_port
  to_port                      = var.target_port
  referenced_security_group_id = aws_security_group.alb.id
  tags                         = local.common_tags
}
