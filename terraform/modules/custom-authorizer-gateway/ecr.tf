# =============================================================================
# ECR Repository for the Custom Authorizer Image
#
# AWS Lambda can only pull container images from ECR (or public.ecr.aws) —
# a quay.io image_uri is rejected at function creation. The authorizer image
# is published to quay by rosa-seaplane-api CI and mirrored here via skopeo
# (registry-to-registry, no daemon), following the zoa module pattern.
#
# Same-account pull: the Lambda runs in the RC account that owns this repo,
# so no cross-account repository policy is needed (unlike zoa's MC Lambdas).
# =============================================================================

# =============================================================================

resource "aws_ecr_repository" "authorizer" {
  name                 = "${var.regional_id}-browser-api-authorizer"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = var.environment == "ephemeral"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = merge(local.common_tags, {
    Name = "${var.regional_id}-browser-api-authorizer"
  })
}

# Keep the last 20 mirrored images.
resource "aws_ecr_lifecycle_policy" "authorizer" {
  repository = aws_ecr_repository.authorizer.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 20 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 20
      }
      action = { type = "expire" }
    }]
  })
}

# --- Mirror image from source registry → ECR (skip if tag already exists) ---

resource "null_resource" "mirror_authorizer" {
  triggers = {
    image_tag   = var.lambda_image_tag
    source_repo = var.lambda_source_image
    repo        = aws_ecr_repository.authorizer.repository_url
    arch        = var.lambda_architecture # re-mirror when the deployed architecture changes
  }

  provisioner "local-exec" {
    command = <<-EOT
      set -eo pipefail

      REPO="${aws_ecr_repository.authorizer.name}"
      TAG="${var.lambda_image_tag}"
      SRC="docker://${var.lambda_source_image}:$TAG"
      DST="docker://${aws_ecr_repository.authorizer.repository_url}:$TAG"
      REGION="${data.aws_region.current.id}"

      if aws ecr describe-images --repository-name "$REPO" \
          --image-ids imageTag="$TAG" --region "$REGION" 2>/dev/null | grep -q imageDigest; then
        echo "[authorizer] $REPO:$TAG already in ECR, skipping mirror"
        exit 0
      fi

      if ! command -v skopeo &>/dev/null; then
        echo "[authorizer] ERROR: skopeo not found in the platform image." >&2
        exit 1
      fi

      echo "[authorizer] Mirroring $SRC → $DST"
      # Single-arch copy (zoa module pattern): Lambda rejects OCI image
      # indexes (media type not supported), and the source repos publish
      # OCI manifest lists. Copying one arch selects a single child manifest,
      # which Lambda accepts. --override-arch/--override-os pin the child to
      # the deployed Lambda architecture instead of the mirror host's.
      skopeo copy --retry-times 3 \
        --override-os linux --override-arch "${var.lambda_architecture}" \
        "$SRC" "$DST" \
        --dest-creds "AWS:$(aws ecr get-login-password --region "$REGION")"

      echo "[authorizer] Verifying image exists in ECR after mirror..."
      aws ecr describe-images --repository-name "$REPO" --image-ids imageTag="$TAG" --region "$REGION" > /dev/null
      echo "[authorizer] $REPO:$TAG mirrored and verified"
    EOT
  }

  depends_on = [aws_ecr_repository.authorizer]
}
