locals {
  # Default immutable subject prefix for the private app repository, as reported by
  # GET /repos/JessamyH/jh-task-tracker-app/actions/oidc/customization/sub.
  app_oidc_subject = "repo:JessamyH@173381663/jh-task-tracker-app@1475012375"
}

resource "aws_iam_role" "frontend_deploy" {
  name        = "${var.project_name}-${var.environment}-frontend-deploy"
  description = "GitHub Actions frontend deploy from jh-task-tracker-app main"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = aws_iam_openid_connect_provider.github.arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "${local.app_oidc_subject}:ref:refs/heads/main"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "frontend_deploy" {
  name = "frontend-deploy"
  role = aws_iam_role.frontend_deploy.id

  # Object uploads and cache invalidation only: no Terraform state, bucket or
  # distribution configuration, or IAM access.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListFrontendBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.frontend.arn
      },
      {
        Sid      = "SyncFrontendObjects"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.frontend.arn}/*"
      },
      {
        Sid    = "InvalidateFrontendCache"
        Effect = "Allow"
        Action = [
          "cloudfront:CreateInvalidation",
          "cloudfront:GetInvalidation",
        ]
        Resource = aws_cloudfront_distribution.frontend.arn
      },
    ]
  })
}
