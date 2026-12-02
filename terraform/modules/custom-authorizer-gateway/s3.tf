# =============================================================================
# Authorizer Artifact Bucket
#
# Holds the custom-authorizer Lambda deployment package (zip). The package is
# built via `make authorizer-build` and uploaded by the pipeline / manually in
# dev (`aws s3 cp lambda/custom-authorizer/dist/custom-authorizer.zip
# s3://<bucket>/custom-authorizer.zip`).
# =============================================================================

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "authorizer_artifacts" {
  bucket = "${var.regional_id}-browser-authorizer-${data.aws_caller_identity.current.account_id}"

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-authorizer-artifacts"
  })
}

resource "aws_s3_bucket_versioning" "authorizer_artifacts" {
  bucket = aws_s3_bucket.authorizer_artifacts.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "authorizer_artifacts" {
  bucket = aws_s3_bucket.authorizer_artifacts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "authorizer_artifacts" {
  bucket = aws_s3_bucket.authorizer_artifacts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
