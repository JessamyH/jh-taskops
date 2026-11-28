# Terraform configuration

Resource variables have defaults in `variables.tf`; no local variable file is required.
Keep AWS credentials in your AWS profile.
The S3 state location, encryption, and locking settings are configured in `backend.tf`.

Run from this directory:

```sh
terraform init
terraform validate
terraform plan
```

## Import the existing frontend bucket

The S3 configuration matches the existing bucket, including its CloudFront access policy.
Provider default tags are omitted to preserve the existing untagged bucket.
The bucket has `prevent_destroy` enabled to guard against accidental deletion through Terraform.

Import each resource before planning; importing writes state without changing the bucket:

```sh
terraform import aws_s3_bucket.frontend jh-taskops-frontend
terraform import aws_s3_bucket_versioning.frontend jh-taskops-frontend
terraform import aws_s3_bucket_server_side_encryption_configuration.frontend jh-taskops-frontend
terraform import aws_s3_bucket_public_access_block.frontend jh-taskops-frontend
terraform import aws_s3_bucket_policy.frontend jh-taskops-frontend
```

Review any differences and reconcile configuration with the existing resources before applying.

## Import the existing CloudFront resources

The distribution preserves its existing OAC, cache policy, certificate settings, Name tag,
and WAF Web ACL association. The Web ACL itself is not managed by this configuration.
The bucket policy references the distribution ARN, so import both CloudFront resources
before running the complete plan. Do not repeat imports for resources already in state.

```sh
terraform import aws_cloudfront_origin_access_control.frontend ERDU0X4XFF3Q4
terraform import aws_cloudfront_distribution.frontend EXCBTOO7K393B
terraform plan
```

The adoption target is `No changes` for all seven resource addresses. No apply is needed
when the imported resources match the configuration.

## Bootstrap GitHub OIDC

`github-oidc.tf` defines the GitHub Actions identity provider for this AWS account.
Use your local AWS profile for the initial deployment:

```sh
terraform plan -out=oidc.tfplan
terraform apply oidc.tfplan
```

Before applying this step, verify the plan only creates
`aws_iam_openid_connect_provider.github`, with no changes to existing resources.
The provider alone grants no deployment permissions.

## Bootstrap the Terraform Plan role

After the OIDC provider has been created, use the local AWS profile to plan the role:

```sh
terraform plan -out=plan-role.tfplan
terraform apply plan-role.tfplan
```

Review the saved plan before applying: it should add only the Plan role and its inline
policy (2 resources), without changing existing resources.

`github-plan-role.tf` permits PR jobs and main-branch jobs from this repository, without
a GitHub environment. The subject uses the default immutable owner/repository IDs for
this repository's creation date; custom OIDC subject templates would require updating it.
The role can read the managed resources and state, and write/delete only the state lock
object. It cannot update state or deploy resources. State read access includes all state
contents; future PR workflows must gate untrusted fork PRs before granting AWS access.

The role ARN is `arn:aws:iam::956519721376:role/jh-taskops-prod-terraform-plan`.
Permissions cover resources defined here, including reading both Terraform roles.

## Bootstrap the Terraform Apply role

After creating the Plan role, run these commands using the local administrative profile:

```sh
terraform plan -out=apply-role.tfplan
terraform apply apply-role.tfplan
```

Review before applying: expect 2 additions (Apply role and inline policy) and 1 change
(Plan policy gains read access to the Apply role). Website resources should not change.
The earlier bootstrap counts describe each incremental step, not a fresh deployment.

`github-apply-role.tf` trusts only this repository's main-branch subject, without a GitHub
environment. It shares the Plan role's read and lock permissions and adds state writes
and updates to the existing frontend bucket configuration, distribution, and OAC.
It cannot upload frontend files or invalidate the CloudFront cache; the frontend deploy
role below does that.
Its ARN is `arn:aws:iam::956519721376:role/jh-taskops-prod-terraform-apply`.

This role cannot modify IAM/OIDC permissions, create replacement website resources,
or manage the associated WAF Web ACL. IAM/OIDC changes require the local administrative
profile; additional deployment capabilities require explicitly extending the policy.

## Frontend deploy role

`github-frontend-deploy-role.tf` defines `jh-taskops-prod-frontend-deploy`, which the
private `jh-task-tracker-app` repository assumes through the same GitHub OIDC provider.
It trusts only that repository's `main` branch, using the default immutable subject
`repo:JessamyH@173381663/jh-task-tracker-app@1475012375:ref:refs/heads/main`. Confirm the
prefix before changing it:

```sh
gh api repos/JessamyH/jh-task-tracker-app/actions/oidc/customization/sub
```

The role can list the frontend bucket, upload and delete objects in it, and create and
read CloudFront invalidations for the frontend distribution. It has no access to Terraform
state, bucket or distribution configuration, or IAM. The Plan role can read it, so plans
see drift. Like the other roles, it is created and changed locally with the
administrative profile, before merging:

```sh
terraform plan -target=aws_iam_role.frontend_deploy \
  -target=aws_iam_role_policy.frontend_deploy \
  -target=aws_iam_role_policy.terraform_plan \
  -target=aws_iam_role_policy.terraform_apply -out=frontend-deploy.tfplan
terraform apply frontend-deploy.tfplan
```

Expect 2 additions (role and inline policy) and 2 in-place changes: the Plan policy gains
read access to the new role, and the Apply policy loses its object upload and invalidation
statements. Website resources do not change. The role ARN is in the
`frontend_deploy_role_arn` output.

## Custom domain certificate

`acm.tf` requests an ACM certificate for `var.domain_name` (`taskops.jessamyh.com`)
through the `aws.us_east_1` provider alias, because CloudFront only accepts certificates
from us-east-1. DNS is on Cloudflare and managed by hand: add the record from the
`acm_validation_records` output as a CNAME set to DNS only (not proxied). Keep it, or
the certificate can't renew automatically.

The Plan role can describe certificates in us-east-1, and the Apply role can request a
DNS-validated certificate only for `var.domain_name`. The Apply role cannot delete
certificates, so replacing the certificate needs the local administrative profile.
Apply these policy changes locally before merging, as with other IAM changes:

```sh
terraform plan -target=aws_iam_role_policy.terraform_plan \
  -target=aws_iam_role_policy.terraform_apply -out=acm-iam.tfplan
terraform apply acm-iam.tfplan
```

`aws_acm_certificate_validation.frontend` makes apply wait until the certificate is
`ISSUED`, then the distribution serves `var.domain_name` with that certificate
(`sni-only`, `TLSv1.2_2021`). Merge this only after the validation CNAME is in
Cloudflare and the certificate shows `ISSUED`, so the apply job doesn't wait on DNS:

```sh
aws acm describe-certificate --region us-east-1 \
  --certificate-arn "$(terraform output -raw certificate_arn)" \
  --query Certificate.Status
```

After the apply, add `taskops` as a DNS-only CNAME to the `cloudfront_domain_name` output.

## GitHub Actions

`.github/workflows/terraform.yml` pins Terraform 1.13.5 and action commit SHAs.
PRs targeting main run formatting and validation without AWS credentials. Internal PRs
also assume the Plan role through OIDC, log the AWS identity, and run a remote-state plan.
Fork PRs and Dependabot PRs do not run the AWS plan job.

Infrastructure and workflow changes pushed to main automatically assume
the Apply role, create a saved plan, and apply that exact plan in the same job. Review changes before
merging. Manual workflow dispatch on main also runs deployment; dispatch on other
branches runs validation only. There is no GitHub environment attached to these jobs,
so OIDC uses the PR/branch subjects configured in IAM.

The AWS jobs share a concurrency group and do not cancel an active Terraform operation.
Both use the S3 backend's native locking. No AWS access-key secrets are needed, and no
state or binary plan is uploaded as an artifact. Plan output is visible in Actions logs.

IAM/OIDC changes must first be applied locally because the Apply role intentionally
cannot grant or modify IAM permissions.

## Frontend deployment

This repository no longer deploys the frontend. The app is built and deployed from the
private `jh-task-tracker-app` repository, which assumes the frontend deploy role on pushes
to its `main` branch, syncs its files to the bucket, then invalidates `/*` on CloudFront and
waits for the invalidation to complete. It reads the bucket name and distribution ID from
repository variables, because the role cannot read Terraform state:

```sh
terraform output -raw frontend_bucket_name
terraform output -raw frontend_distribution_id
terraform output -raw frontend_deploy_role_arn
```

The previous single-file app is no longer in this repository. Its last deployed version
is in the `v3.0.0` tag (`git show v3.0.0:index.html`), and bucket versioning keeps it as a
previous object version. To confirm a deployment, check the upload time and latest
invalidation:

```sh
aws s3 ls s3://jh-taskops-frontend/
aws cloudfront list-invalidations --distribution-id EXCBTOO7K393B --max-items 3
```
