# receiptvault-infra

Terraform and deploy scripts for ReceiptVault (us-east-1). See `../SPEC.md` for the design. Clone this repo next to `receiptvault-api` and `receiptvault-web`; the scripts read across them.

```text
bootstrap/        state bucket (applied once, local state)
modules/
  lambda/         shared: one function from receiptvault-api/dist/<name>, role, logs
  frontend/       app bucket, CloudFront + OAC, ACM cert, Cloudflare DNS
  auth/           Cognito pool, web client, Google IdP, pre-sign-up Lambda
  storage/        receipts bucket, CORS, lifecycle backstop
  database/       Aurora Serverless v2 (scales to 0), Data API, managed secret
  api/            HTTP API, JWT authorizer, API + worker Lambdas
  jobs/           nightly retention schedule + Lambda
envs/prod/        root module
scripts/          deploy-api.sh, deploy-web.sh, write-web-env.sh (run in Git Bash)
```

Requires Terraform 1.10+ (S3 native locking), the AWS CLI v2, and Node 24+.

## First-time setup

### 1. AWS sign-in (IAM Identity Center)

In the AWS console, enable IAM Identity Center, create a user for yourself, and assign it to the account with the `AdministratorAccess` permission set. Then:

```sh
aws configure sso --profile receiptvault   # region us-east-1, output json
aws sso login --profile receiptvault
export AWS_PROFILE=receiptvault
```

### 2. Cloudflare

- Create an API token with **Zone → DNS → Edit** on **martykokes.com only**. Export it as `CLOUDFLARE_API_TOKEN`.
- Copy the zone ID from the martykokes.com overview page into `terraform.tfvars`.

### 3. Google OAuth client

In Google Cloud Console → APIs & Services:

1. Configure the OAuth consent screen (External; scopes `openid`, `email`, `profile`).
2. Create an OAuth client ID of type **Web application** with:
   - Authorized JavaScript origin: `https://receiptvault-martykokes.auth.us-east-1.amazoncognito.com`
   - Authorized redirect URI: `https://receiptvault-martykokes.auth.us-east-1.amazoncognito.com/oauth2/idpresponse`

   (These follow `cognito_domain_prefix`; after the first apply, `terraform output google_redirect_uri` confirms the exact value.)
3. Put the client ID in `terraform.tfvars` and export the secret as `TF_VAR_google_client_secret`.

### 4. State bucket

```sh
cd bootstrap
terraform init
terraform apply
```

Keep `bootstrap/terraform.tfstate` somewhere safe; it is git-ignored.

### 5. Production stack

```sh
cd envs/prod
cp terraform.tfvars.example terraform.tfvars   # fill in
terraform init -backend-config="bucket=$(terraform -chdir=../../bootstrap output -raw state_bucket)"
../../scripts/deploy-api.sh
```

The first apply takes a while: the ACM certificate waits for DNS validation, and CloudFront and Aurora take several minutes each.

### 6. Accounts

Either person can simply **Sign in with Google**: the pre-sign-up trigger creates and links a Cognito user for allowlisted emails. Cognito rejects the very first Google sign-in once while it links the identity; sign in again and it works.

To also allow email + password sign-in (with required TOTP MFA), create the user directly:

```sh
aws cognito-idp admin-create-user --user-pool-id "$(terraform output -raw user_pool_id)" \
  --username you@example.com --user-attributes Name=email,Value=you@example.com Name=email_verified,Value=true
```

## Day-to-day

| Change | Run |
| --- | --- |
| API code or migrations | `scripts/deploy-api.sh` (build → migrate → apply) |
| Web app | `scripts/deploy-web.sh` (write `.env.production` → build → S3 sync → invalidate) |
| Infra only | `terraform -chdir=envs/prod apply` (still needs the API built: `dist/` is zipped at plan time) |

## Notes

- Secrets (`TF_VAR_google_client_secret`, `CLOUDFLARE_API_TOKEN`) stay in your shell, never in git. The Google secret still lands in state, which is why the state bucket is private and encrypted.
- Both Cloudflare records are DNS-only (grey cloud). Don't proxy them.
- Aurora pauses after 5 idle minutes; the first request afterwards waits about 15 seconds.
- `aurora_engine_version` must support scaling to zero (16.3+). List versions with `aws rds describe-db-engine-versions --engine aurora-postgresql --query "DBEngineVersions[].EngineVersion"`.
