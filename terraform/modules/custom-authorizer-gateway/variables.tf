# =============================================================================
# Required Variables
# =============================================================================

variable "vpc_id" {
  description = "VPC ID where the ALB and VPC Link will be created"
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for ALB and VPC Link placement"
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "At least 2 private subnets are required for ALB high availability."
  }
}

variable "regional_id" {
  description = "Regional cluster identifier for resource naming"
  type        = string
}

variable "node_security_group_id" {
  description = "EKS node/pod security group ID - ALB needs to send traffic to pods via this SG"
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name - used to tag target groups with eks:eks-cluster-name"
  type        = string
}

# =============================================================================
# Lambda Authorizer Artifact
# =============================================================================

variable "lambda_s3_bucket" {
  description = "S3 bucket containing the custom-authorizer Lambda deployment package (built via `make authorizer-build` and uploaded by the pipeline)"
  type        = string
}

variable "lambda_s3_key" {
  description = "S3 object key of the custom-authorizer Lambda deployment package"
  type        = string
}

variable "lambda_s3_object_version" {
  description = "S3 object version of the deployment package (optional; pins an exact version)"
  type        = string
  default     = null
}

# =============================================================================
# Lambda Authorizer Configuration
#
# All values are passed as Lambda environment variables so the same artifact
# works against RH SSO in production or a Keycloak realm for dev/testing.
# =============================================================================

variable "oidc_issuer_url" {
  description = "OIDC issuer URL for JWT validation (e.g. an RH SSO realm or a Keycloak realm)"
  type        = string

  validation {
    condition     = can(regex("^https?://", var.oidc_issuer_url))
    error_message = "oidc_issuer_url must be a valid http(s) URL."
  }
}

variable "org_allowlist" {
  description = "List of allowlisted organization IDs. Requests with tokens from other orgs are denied (403)."
  type        = list(string)

  validation {
    condition     = length(var.org_allowlist) > 0
    error_message = "At least one organization ID must be allowlisted."
  }
}

variable "org_claim" {
  description = "JWT claim carrying the organization ID"
  type        = string
  default     = "org_id"
}

variable "jwks_refresh_seconds" {
  description = "In-process JWKS refresh interval for the authorizer Lambda (seconds)"
  type        = number
  default     = 300

  validation {
    condition     = var.jwks_refresh_seconds > 0
    error_message = "jwks_refresh_seconds must be positive."
  }
}

variable "installer_arn_header" {
  description = "Request header carrying the installer role ARN"
  type        = string
  default     = "X-Installer-Role-Arn"
}

variable "installer_arn_query_param" {
  description = "Query parameter fallback for the installer role ARN"
  type        = string
  default     = "installer_role_arn"
}

variable "authorizer_ttl_seconds" {
  description = "API Gateway authorizer result cache TTL in seconds. Short for the PoC so allowlist changes take effect quickly. 0 disables caching."
  type        = number
  default     = 60

  validation {
    condition     = var.authorizer_ttl_seconds >= 0 && var.authorizer_ttl_seconds <= 3600
    error_message = "authorizer_ttl_seconds must be between 0 and 3600."
  }
}

# =============================================================================
# Backend (ALB) Configuration
# =============================================================================

variable "target_port" {
  description = "Port on which the backend service receives traffic"
  type        = number
  default     = 8000

  validation {
    condition     = var.target_port >= 1 && var.target_port <= 65535
    error_message = "Target port must be between 1 and 65535."
  }
}

variable "health_check_path" {
  description = "Path for ALB health checks on the backend service"
  type        = string
  default     = "/api/v0/live"
}

variable "health_check_interval" {
  description = "Interval in seconds between health checks"
  type        = number
  default     = 30

  validation {
    condition     = var.health_check_interval >= 5 && var.health_check_interval <= 300
    error_message = "Health check interval must be between 5 and 300 seconds."
  }
}

variable "health_check_timeout" {
  description = "Timeout in seconds for health check response"
  type        = number
  default     = 5

  validation {
    condition     = var.health_check_timeout >= 2 && var.health_check_timeout <= 120
    error_message = "Health check timeout must be between 2 and 120 seconds."
  }
}

# =============================================================================
# API Gateway Configuration
# =============================================================================

variable "stage_name" {
  description = "API Gateway stage name"
  type        = string
  default     = "prod"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]+$", var.stage_name))
    error_message = "Stage name can only contain alphanumeric characters, hyphens, and underscores."
  }
}

variable "api_description" {
  description = "Description for the API Gateway REST API"
  type        = string
  default     = "ROSA Seaplane Browser API (custom authorizer)"
}

variable "metrics_enabled" {
  description = "Enable detailed CloudWatch metrics for all API methods"
  type        = bool
  default     = true
}

variable "throttling_burst_limit" {
  description = "Maximum concurrent requests allowed (burst). -1 inherits stage/account default."
  type        = number
  default     = 500
}

variable "throttling_rate_limit" {
  description = "Steady-state requests per second allowed. -1 inherits stage/account default."
  type        = number
  default     = 100
}

# =============================================================================
# Custom Domain Configuration (Optional)
# =============================================================================

variable "api_domain_name" {
  description = "Custom domain name for the browser API Gateway (e.g. console-api.us-east-1.int0.rosa.devshift.net). When null, the default execute-api URL is used."
  type        = string
  default     = null

  validation {
    condition     = var.api_domain_name == null || can(regex("^[a-z0-9][a-z0-9.-]+[a-z0-9]$", var.api_domain_name))
    error_message = "api_domain_name must be a valid domain name."
  }
}

variable "regional_hosted_zone_id" {
  description = "Route53 hosted zone ID for the regional delegation zone. Used for ACM DNS validation and the API alias record. When null, ACM cert is created but DNS records must be managed externally."
  type        = string
  default     = null
}
