# =============================================================================
# Custom Authorizer Gateway Module Variables
# =============================================================================
# Deploys the browser API Gateway: a REST API fronted by a REQUEST-type
# Lambda custom authorizer (rosa-custom-authorizer image, package_type =
# Image) that validates OIDC JWTs against an org allowlist, then forwards
# requests through a VPC Link and a dedicated internal ALB to the
# platform-api pods.
# =============================================================================

# --- Required variables ---

variable "regional_id" {
  description = "Regional cluster identifier for resource naming"
  type        = string
}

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

variable "node_security_group_id" {
  description = "EKS node/pod security group ID - ALB needs to send traffic to pods via this SG"
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name - used to tag target groups with eks:eks-cluster-name"
  type        = string
}

variable "health_check_path" {
  description = "Path for ALB health checks on the platform-api backend (must match the api-gateway module's target group so both gateways health-check identically)"
  type        = string
  default     = "/api/v0/live"
}

variable "health_check_interval" {
  description = "Interval in seconds between health checks"
  type        = number
  default     = 30
}

variable "health_check_timeout" {
  description = "Timeout in seconds for health check response"
  type        = number
  default     = 5
}

variable "lambda_source_image" {
  description = "Source registry repository (no tag) for the custom authorizer Lambda image, e.g. quay.io/openshift-online/rosa-custom-authorizer. Mirrored to ECR via skopeo — Lambda can only pull from ECR."
  type        = string
}

variable "lambda_image_tag" {
  description = "Image tag of the custom authorizer to mirror from the source registry and deploy."
  type        = string

  validation {
    condition     = var.lambda_image_tag != ""
    error_message = "lambda_image_tag must be set when the browser API Gateway is enabled."
  }
}

variable "environment" {
  description = "Environment name (e.g. 'ephemeral', 'integration', 'stage'). Ephemeral repos allow force delete for teardown."
  type        = string
  default     = "stage"
}

variable "oidc_issuer_url" {
  description = "Expected OIDC issuer (iss) of browser console JWTs (e.g. RH SSO realm URL). Must serve JWKS at /.well-known/jwks.json unless jwks_url is set."
  type        = string
}

variable "org_allowlist" {
  description = "Org IDs allowed through the browser gateway. Checked against the token's org claim (org_claim)."
  type        = list(string)

  validation {
    condition     = length(var.org_allowlist) > 0
    error_message = "At least one org ID must be allowlisted."
  }
}

# --- Authorizer configuration ---

variable "org_claim" {
  description = "Token claim holding the org ID"
  type        = string
  default     = "org_id"
}

variable "jwks_url" {
  description = "Override JWKS endpoint. Defaults to <oidc_issuer_url>/.well-known/jwks.json"
  type        = string
  default     = ""
}

variable "authorizer_result_ttl_in_seconds" {
  description = "TTL for cached authorizer decisions. 0 disables caching (every request re-validates the token)."
  type        = number
  default     = 300

  validation {
    condition     = var.authorizer_result_ttl_in_seconds >= 0 && var.authorizer_result_ttl_in_seconds <= 3600
    error_message = "authorizer_result_ttl_in_seconds must be between 0 and 3600."
  }
}

variable "lambda_memory_size" {
  description = "Memory (MB) allocated to the authorizer Lambda"
  type        = number
  default     = 256
}

variable "lambda_timeout" {
  description = "Timeout (seconds) for the authorizer Lambda. JWKS fetches are cached, so the steady-state path is fast."
  type        = number
  default     = 10
}

variable "lambda_log_retention_in_days" {
  description = "CloudWatch log retention for the authorizer Lambda's log group (/aws/lambda/<function>)"
  type        = number
  default     = 90
}

# --- ALB / backend configuration ---

variable "target_port" {
  description = "Port on which platform-api pods receive traffic (used for the browser target group and security group rules)"
  type        = number
  default     = 8000
}

# --- API Gateway configuration ---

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
  default     = "ROSA Seaplane browser API gateway (custom authorizer)"
}

variable "lambda_architecture" {
  description = "Lambda instruction-set architecture: \"arm64\" (Graviton, ~20% cheaper) or \"x86_64\". The authorizer image must be published for the chosen arch — the Containerfile cross-compiles (make image-authorizer GOARCH=arm64)."
  type        = string
  default     = "x86_64"

  validation {
    condition     = contains(["x86_64", "arm64"], var.lambda_architecture)
    error_message = "lambda_architecture must be x86_64 or arm64."
  }
}

variable "allowed_origin" {
  description = "Origin allowed by CORS (the console app's origin, e.g. https://console.example.com). Returned in Access-Control-Allow-Origin for OPTIONS preflight and 4xx/5xx gateway responses. Use '*' only if the API is fully unauthenticated — it is invalid alongside credentialed requests, so an explicit origin is required here."
  type        = string
  default     = "*"

  validation {
    condition     = can(regex("^(\\*|https?://[a-zA-Z0-9.-]+(:[0-9]+)?)$", var.allowed_origin))
    error_message = "allowed_origin must be '*' or an http(s) origin (scheme + host, no path)."
  }
}

variable "access_log_retention_in_days" {
  description = "CloudWatch retention for API Gateway access logs"
  type        = number
  default     = 365
}

# --- Custom domain (optional) ---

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

# --- Method settings variables ---

variable "metrics_enabled" {
  description = "Enable detailed CloudWatch metrics for all API methods"
  type        = bool
  default     = true
}

variable "logging_level" {
  description = "CloudWatch execution logging level for API methods (OFF, ERROR, INFO). INFO level logs full request/response headers which may include caller identity (PII consideration for customer-facing APIs)."
  type        = string
  default     = "ERROR"

  validation {
    condition     = contains(["OFF", "ERROR", "INFO"], var.logging_level)
    error_message = "logging_level must be one of: OFF, ERROR, INFO."
  }
}

variable "data_trace_enabled" {
  description = "Enable full request/response data tracing in CloudWatch logs (avoid in production — logs may contain sensitive data)"
  type        = bool
  default     = false
}

variable "throttling_burst_limit" {
  description = "Maximum concurrent requests allowed (burst). -1 inherits stage/account default."
  type        = number
  default     = 200
}

variable "throttling_rate_limit" {
  description = "Steady-state requests per second allowed. -1 inherits stage/account default."
  type        = number
  default     = 50
}
