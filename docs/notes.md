# Engineering Notes

Update after each session.

## Template

### Date · Phase · Session N

- **Built:**
- **Issues and fixes:**
- **Learned:**

## Sessions

### 30 Oct 2026 · Phase 2.1 · Session 1

- **Built:** ACM certificate for `taskops.jessamyh.com` in `us-east-1` through the `aws.us_east_1` provider alias, DNS-validated with a Cloudflare CNAME. CloudFront serves the domain as an alias with `sni-only` and `TLSv1.2_2021`.
- **Issues and fixes:**
  - The Apply role can't modify IAM, so the new ACM permissions couldn't go through the pipeline. Applied `aws_iam_role_policy.terraform_plan` and `aws_iam_role_policy.terraform_apply` locally with the admin profile before merging.
  - The apply job would hang on `aws_acm_certificate_validation.frontend` until DNS validated. Added the validation CNAME first and merged only after the certificate showed `ISSUED`.
- **Learned:** CloudFront only accepts certificates from `us-east-1`, and the validation CNAME must stay in Cloudflare for auto-renewal.

### 28 Nov 2026 · Phase 3 · Session 1

- **Built:** The site now serves the standalone app (v3.0.0), deployed from its own repository. A new `jh-taskops-prod-frontend-deploy` role trusts only that repository's `main` branch through GitHub OIDC. It can list the bucket, upload and delete objects, and invalidate the distribution, with no access to Terraform state, IAM or resource settings. The Apply role lost its frontend upload and invalidation permissions, and the Terraform workflow no longer deploys `index.html`. The app pipeline runs tests and a privacy check on pull requests. On merge to main it syncs the files, invalidates CloudFront, waits, and smoke-tests the live site. The app also removes leftover Gist and Claude API keys from LocalStorage on start-up.
- **Issues and fixes:**
  - The Apply role can't modify IAM, so the new role and both policy changes (2 to add, 2 to change) were applied locally with the admin profile from a saved plan, after re-planning to confirm it was still current. The PR plan and the main apply then showed no changes.
  - The plan showed both updated policies as `(known after apply)` because they reference the new role's ARN. Checked the final policies in IAM after the apply, and used the IAM policy simulator to confirm what each role can and can't do.
  - File names aren't content-hashed and the distribution uses the CachingOptimized policy, so a release could mix old and new modules. HTML, JS and CSS are now uploaded with `Cache-Control: no-cache` and `index.html` goes last.
  - `node --test tests/` fails on Node 24 because the folder is treated as a module, so the app now uses plain `node --test`. The browser test had a hard-coded Windows Chrome path; it now finds Chrome per platform or uses `CHROME_PATH`.
- **Learned:** GitHub's default OIDC subject for repositories created after July 2026 includes the owner and repository IDs; the `actions/oidc/customization/sub` API confirms the exact prefix before writing a trust policy. One role per pipeline keeps the app repository away from Terraform state entirely. After uploading everything, `aws s3 sync --delete --size-only` makes a delete-only pass.
