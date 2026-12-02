# Infra2Agent — Deployment Guide

> **Status (2 Dec 2026):** The environment is currently destroyed. It was last deployed, tested and destroyed on 1-2 Dec 2026. Follow this guide to deploy it again.

## 1. Purpose

This guide describes the deployment workflow for the Infra2Agent AWS infrastructure using Packer and Terraform.

The deployment is performed in AWS Mumbai (`ap-south-1`).

## 2. Prerequisites

Install and configure:

- AWS CLI.
- Terraform CLI.
- Packer.
- Git.
- An AWS account with permissions for the required infrastructure resources.
- A customer-managed KMS key with the alias `alias/infra2agent-ebs` in `ap-south-1` (used by the Packer build and by RDS).
- An email address to receive CloudWatch alarm notifications.

Configure the AWS CLI profile or another supported AWS credential provider.

For the existing sandbox profile:

```powershell
$env:AWS_PROFILE = "terraform-sandbox"
```

Verify the active identity:

```powershell
aws sts get-caller-identity
```

## 3. Build the Application AMI with Packer

The Packer configuration is located at:

`packer/app.pkr.hcl`

The image is based on Amazon Linux 2023 and includes:

- Apache HTTP Server.
- AWS Systems Manager Agent.
- Application health-check page.

Run the following commands from the repository root.

### Initialize Packer

```powershell
packer init .\packer\app.pkr.hcl
```

### Validate the template

```powershell
packer validate .\packer\app.pkr.hcl
```

### Build the image

```powershell
packer build .\packer\app.pkr.hcl
```

Record the generated AMI ID and confirm that the image is available in `ap-south-1`.

The AMI must be accessible to the AWS account and region where Terraform will deploy the application. The template builds in a default-VPC subnet that is hardcoded in `packer/app.pkr.hcl`; set it to a subnet that exists in your account before building.

## 4. Configure Terraform

Change to the development environment:

```powershell
Set-Location .\environments\dev
```

Create the local variable file:

```powershell
Copy-Item .\dev.tfvars.example .\dev.tfvars
```

Edit `dev.tfvars` with the required values.

The file includes:

- Application bucket name.
- Environment name.
- Project name.
- Management tag.
- VPC CIDR.
- Availability Zones.
- Public subnet CIDRs.
- Private application subnet CIDRs.
- Private database subnet CIDRs.

Add the Packer-generated AMI ID:

```hcl
app_ami_id = "ami-your-generated-image-id"
```

Replace the placeholder with the actual AMI ID.

Set the address that receives CloudWatch alarm emails:

```hcl
alert_email = "you@example.com"
```

The address is subscribed to an SNS topic, so confirm the subscription email after the first apply. Keep the real address only in `dev.tfvars`. The placeholders for `app_ami_id` and `alert_email` in the example file deliberately fail validation until they are replaced.

Optional database variables (defaults shown):

| Variable | Default | Notes |
|---|---|---|
| `db_backup_retention_period` | 7 | A Free-plan AWS account rejected 7 days with FreeTierRestrictionError; the dev file used 1 |
| `db_final_snapshot_identifier` | `infra2agent-dev-postgres-final-001` | Final snapshot created at destroy; the name must be unused |
| `db_deletion_protection` | true | Turn off only for an approved teardown |
| `db_apply_immediately` | false | Turn on only for an approved teardown |

Do not commit `dev.tfvars`.

## 5. Initialize Terraform

Run:

```powershell
terraform init
```

The environment uses an existing S3 backend with native S3 lockfile-based state locking.

Do not change the backend key or initialize a different state location unless intentionally migrating the environment.

## 6. Format and Validate

```powershell
terraform fmt -recursive
terraform validate
```

Resolve formatting and validation errors before proceeding.

## 7. Review the Terraform Plan

```powershell
terraform plan -var-file="dev.tfvars"
```

Review:

- Resources to create.
- Resources to modify.
- Resources to destroy.
- IAM and KMS policy changes.
- Network and security group changes.
- Launch Template and Auto Scaling changes.
- Potentially billable resources.

Do not apply a plan containing unexpected replacement or destruction actions.

## 8. Apply the Configuration

Only after reviewing and approving the plan:

```powershell
terraform apply -var-file="dev.tfvars"
```

Terraform state is stored remotely. Avoid concurrent operations against the same state. Creating the Multi-AZ RDS instance is the longest step; it took 14 minutes 40 seconds on 1 Dec 2026.

If an apply operation fails, inspect the error and current AWS resource state before retrying. Do not assume that a failed apply means no resources were created.

## 9. Verify Deployment

### Inspect Terraform outputs

```powershell
terraform output
```

### Inspect Auto Scaling Group

```powershell
aws autoscaling describe-auto-scaling-groups `
  --auto-scaling-group-names terraform-production-dev-app-asg `
  --output table
```

### Inspect ALB target health

Use the target group ARN from the deployed environment:

```powershell
aws elbv2 describe-target-health `
  --target-group-arn <TARGET_GROUP_ARN> `
  --output table
```

### Test application response

Use the ALB DNS name from the deployed environment:

```powershell
$ALB_DNS = aws elbv2 describe-load-balancers --names terraform-production-dev-alb --query "LoadBalancers[0].DNSName" --output text

Invoke-WebRequest -Uri "http://$ALB_DNS/" -UseBasicParsing
```

Expected response:

`Infra2Agent application is healthy`

## 10. Operational Safety

Before applying or changing infrastructure:

- Confirm the AWS account and region.
- Review the complete Terraform plan.
- Check whether existing resources will be replaced or destroyed.
- Preserve remote state and state locking.
- Protect local variable files and saved plans.
- Verify KMS permissions before deploying encrypted EBS-backed instances.
- Avoid terminating instances during normal operation unless performing an approved test.

Never commit AWS credentials, Terraform state, private keys, or secret values.

## 11. Cost Considerations

Potential AWS charges include:

- EC2 instances and EBS volumes.
- Application Load Balancer.
- RDS PostgreSQL Multi-AZ instance, storage and backups.
- CloudWatch alarms and the enabled Auto Scaling group metrics.
- Four interface VPC endpoints.
- S3 storage and versioning.
- Customer-managed KMS key.
- Data transfer and service requests.

The current architecture avoids NAT Gateway charges, but interface endpoints still incur hourly and data-processing costs.

Review AWS billing regularly and remove resources when the environment is no longer needed.

## 12. Teardown

The stack was destroyed after each test run. The README has the full procedure. These points affect any destroy:

1. RDS deletion protection is on by default and blocks the destroy. For an approved teardown, set `db_deletion_protection = false` and `db_apply_immediately = true` in `dev.tfvars`, review the plan (one in-place change to the database), and apply that change on its own first.
2. Set an unused `db_final_snapshot_identifier` in `dev.tfvars`. Terraform takes a final snapshot at destroy, and the destroy fails if the name already exists.
3. Run `terraform plan -destroy -var-file="dev.tfvars"`, review it, then destroy. On 1-2 Dec 2026 destroying 65 resources took 7 minutes 41 seconds.
4. Secrets Manager reserves a deleted secret's name for its recovery window (7 days). To redeploy sooner, force-delete the application secret after the destroy.
5. Afterwards, remove the teardown flags from `dev.tfvars` so the defaults (protection on) apply again, and scan for leftovers: AMIs and snapshots, the RDS final snapshot and the secret.

## 13. Deployment Status

The environment was last deployed on 1-2 Dec 2026 and then destroyed. During that run it was validated for:

- Two healthy EC2 application instances.
- Healthy ALB target registrations.
- Successful HTTP 200 application response.
- Encrypted Packer AMI snapshot.
- Terraform state consistency.
- Private Systems Manager access (Run Command) and application secret retrieval.
- RDS Multi-AZ reachability and a forced failover.
- SNS alarm delivery.

Further validation remains outstanding: an interactive Session Manager session and the controlled Auto Scaling replacement test at capacity 2. Evidence is in production-validation.md.
