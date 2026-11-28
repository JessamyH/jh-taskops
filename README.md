# JH TaskOps

A personal task and planning app, deployed on AWS with infrastructure as code and automated CI/CD.

> **Status:** Phase 3 complete. The live app is v3.0.0.

**Live:** https://taskops.jessamyh.com

JH TaskOps builds on [JH Task Tracker](https://github.com/JessamyH/jh-task-tracker). The latest frontend is adapted from the version developed for the Anna platform and runs as a standalone web application.

The application is maintained and deployed from a separate private repository. This repository focuses on how it is hosted, secured and delivered on AWS.

## Features

- Projects, a daily list, a weekly calendar, a Pomodoro focus log and weekly reports
- Data stays in the browser (LocalStorage), with export and import for backups
- Demo mode with realistic sample data: open https://taskops.jessamyh.com/?demo=1 or select **Try Demo**. Demo data is kept in memory and never mixes with real data.
- No backend: there are no accounts, and nothing is sent to a server

## Architecture

```mermaid
flowchart LR
    User([Browser]) -->|DNS| CFDNS[Cloudflare DNS]
    CFDNS -->|CNAME| CF[CloudFront<br/>HTTPS, TLS 1.2+]
    ACM[ACM certificate<br/>us-east-1] --> CF
    CF -->|Origin access control| S3[(Private S3 bucket)]
```

Key decisions:

- **Private origin:** the S3 bucket is not public. CloudFront is the only entry point and reads from S3 through origin access control (OAC).
- **Custom domain:** DNS stays on Cloudflare (DNS only). The ACM certificate is issued in us-east-1 through a Terraform provider alias and renews automatically.
- **Imported, not recreated:** the existing S3 bucket, CloudFront distribution and OAC were imported into Terraform, with `terraform plan` showing no changes.
- **Remote state:** Terraform state lives in a dedicated S3 bucket with versioning, encryption, Block Public Access and native locking (`use_lockfile`).
- **Cost control:** an AWS Budget with alert thresholds.

## CI/CD

Infrastructure and application are deployed by separate pipelines, each with its own role.

```mermaid
flowchart LR
    subgraph Infra[jh-taskops: infrastructure]
        PR[Pull request<br/>fmt, validate, plan] --> PlanRole[Plan role<br/>read-only]
        Main[main] --> ApplyRole[Apply role]
    end
    subgraph App[jh-task-tracker-app: application]
        AppMain[main<br/>tests, privacy check] --> DeployRole[Frontend deploy role]
    end
    ApplyRole -->|terraform apply| AWS[AWS resources]
    DeployRole -->|Sync files| S3[(Frontend bucket)]
    DeployRole -->|Invalidate cache| CF[CloudFront]
```

- **No stored credentials:** GitHub Actions assumes short-lived AWS roles through OIDC. No access keys exist in GitHub or in the repository history.
- **Separate roles:** a read-only Plan role runs on pull requests; the Apply role trusts only `main` of this repository. The frontend deploy role trusts only `main` of the app repository and can only upload files and invalidate the cache. It cannot read Terraform state.
- **On pull requests:** `terraform fmt -check`, `terraform validate` and `terraform plan`.
- **On merge to main:** `terraform apply`. The app repository deploys the frontend on its own merges to main.
- **IAM changes** are applied locally with an admin profile before merging, because the Apply role cannot modify IAM.

See [infrastructure/README.md](infrastructure/README.md) for setup and operations.

## Project history

| Phase | Scope |
|---|---|
| 1 | Frontend on private S3 behind CloudFront over HTTPS |
| 2 | Terraform import, remote state, GitHub Actions with OIDC |
| 2.1 | Custom domain with ACM and Cloudflare |
| 3 | Standalone app (v3.0.0) deployed from its own repository, with separate infrastructure and application pipelines |

<details>
<summary>Phase 1 verification</summary>

**Done when:** the app is served through CloudFront over HTTPS from a private S3 bucket, and existing features still work.

- Application loads successfully through CloudFront over HTTPS
- S3 bucket remains private and is accessible only through CloudFront
- LocalStorage persists application data correctly
- GitHub Gist sync continues to work
- Claude AI integration continues to work

</details>

<details>
<summary>Phase 2 verification</summary>

**Done when:** a frontend change merged to main reaches the live site automatically, infrastructure changes are reviewed through a Terraform plan on each pull request, and the repository contains no AWS credentials.

- Existing AWS resources imported into Terraform with `terraform plan` showing no changes
- Remote state with locking works locally and in GitHub Actions
- GitHub Actions assumes the Plan and Apply roles through OIDC without access keys
- Pull request plan workflow runs successfully
- Merging a frontend change to main runs `terraform apply`, syncs `index.html` to S3 and completes a CloudFront invalidation
- Live site serves the new version after the automated deploy
- Repository and git history contain no AWS credentials
- Final `terraform plan` shows no changes

</details>

<details>
<summary>Phase 2.1 verification</summary>

**Done when:** https://taskops.jessamyh.com serves the app with a valid ACM certificate, the certificate can renew automatically, and `terraform plan` shows no changes.

- https://taskops.jessamyh.com loads with a valid certificate
- HTTP redirects to HTTPS
- Validation CNAME retained for auto-renewal
- `terraform plan` shows no changes

</details>

<details>
<summary>Phase 3 verification</summary>

**Done when:** the standalone app is deployed from its own repository through a dedicated least-privilege role, this repository only manages infrastructure, and `terraform plan` shows no changes.

- Frontend deploy role trusts only the app repository's `main` branch and can only upload files and invalidate the cache
- Apply role no longer uploads frontend files; the IAM policy simulator confirms both roles' limits
- App pipeline runs tests and a privacy check on every pull request, and deploys, invalidates and smoke-tests on merge to main
- New visitors start with an empty workspace; demo mode shows only sample data and never touches LocalStorage
- Legacy Gist and Claude API keys are removed from LocalStorage on start-up
- `terraform plan` shows no changes after the cutover

The previous single-file app was removed from this repository after the cutover. Its last deployed version is in the `v3.0.0` tag (`git show v3.0.0:index.html`) and is kept as a previous object version in the frontend bucket.

</details>

## License

MIT. See [LICENSE](LICENSE).
