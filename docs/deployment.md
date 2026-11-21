# Infra2Agent — Deployment Guide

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

The AMI must be accessible to the AWS account and region where Terraform will deploy the application.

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

Terraform state is stored remotely. Avoid concurrent operations against the same state.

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
$ALB_DNS = "your-alb-dns-name"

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
- Four interface VPC endpoints.
- S3 storage and versioning.
- Customer-managed KMS key.
- Data transfer and service requests.

The current architecture avoids NAT Gateway charges, but interface endpoints still incur hourly and data-processing costs.

Review AWS billing regularly and remove resources when the environment is no longer needed.

## 12. Deployment Status

The current environment has been deployed and validated for:

- Two healthy EC2 application instances.
- Healthy ALB target registrations.
- Successful HTTP 200 application response.
- Encrypted Packer AMI snapshot.
- Terraform state consistency.

Further validation, including end-to-end Systems Manager access, application secret retrieval, and controlled Auto Scaling replacement, remains outstanding.
