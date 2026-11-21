# Infra2Agent — Production-Style AWS Infrastructure with Terraform

Infra2Agent is an Infrastructure as Code portfolio project demonstrating the design, deployment, and validation of secure AWS application infrastructure using Terraform and Packer.

## Project Overview

The project demonstrates:

- Multi-AZ AWS networking using a custom VPC.
- Public and private subnet architecture.
- Application Load Balancer and EC2 Auto Scaling.
- Custom Amazon Linux 2023 AMI built using Packer.
- Private AWS Systems Manager and Secrets Manager connectivity.
- S3 Gateway VPC endpoint connectivity.
- IAM roles and scoped Secrets Manager permissions.
- Customer-managed KMS encryption for EBS resources.
- Remote Terraform state with native S3 state locking.

**Deployment status:** Core infrastructure is deployed. The ALB returns HTTP 200, and both application instances have been verified healthy. Additional production validation and hardening remain in progress.

## Architecture

The environment is deployed in AWS Mumbai (`ap-south-1`).

| Component | Configuration |
|---|---|
| VPC CIDR | `10.20.0.0/16` |
| Availability Zones | `ap-south-1a`, `ap-south-1b` |
| Public subnets | `10.20.1.0/24`, `10.20.2.0/24` |
| Private application subnets | `10.20.11.0/24`, `10.20.12.0/24` |
| Private database subnets | `10.20.21.0/24`, `10.20.22.0/24` |
| Load balancer | Application Load Balancer |
| Compute | EC2 Auto Scaling Group |
| Instance type | `t3.micro` |
| ASG minimum / desired / maximum | `2 / 2 / 3` |
| AMI | Custom Amazon Linux 2023 |
| Image builder | Packer |
| Instance management | AWS Systems Manager |

### Traffic Flow

1. Internet clients connect to the public ALB over HTTP port 80.
2. The ALB forwards requests to its target group.
3. Healthy EC2 instances serve application traffic from private subnets.
4. Systems Manager and Secrets Manager connectivity uses private interface endpoints.
5. S3 connectivity uses an S3 Gateway endpoint.

The current architecture does not use a NAT Gateway.

See [docs/architecture.md](docs/architecture.md) for details.

## Compute and Auto Scaling

Packer builds a custom Amazon Linux 2023 AMI containing:

- Apache HTTP Server.
- AWS Systems Manager Agent.
- Application health-check page.

Terraform deploys the AMI through an EC2 Launch Template.

The Auto Scaling Group maintains two desired instances across two Availability Zones, registers them with the ALB target group, and uses ELB health checks.

The Launch Template requires IMDSv2.

## Security

### IAM

The application EC2 role uses an instance profile with:

- `AmazonSSMManagedInstanceCore`.
- A customer-managed policy scoped to the application secret.

### Network

- Application instances run in private subnets.
- Application inbound HTTP is restricted to the ALB security group.
- Interface endpoint security group allows HTTPS from the application security group.
- Application egress is restricted to configured AWS service connectivity paths.

### Encryption

- EBS encryption by default is enabled in `ap-south-1` using a customer-managed KMS key.
- The Packer AMI root snapshot was verified as encrypted.
- Auto Scaling service-linked-role permissions were added to the KMS key policy.
- The application S3 bucket uses SSE-S3 (`AES256`).

### Secrets Manager

Terraform creates the secret metadata container and scoped IAM access. The secret has a seven-day recovery window.

No secret value is defined in Terraform. Application-level secret retrieval still requires end-to-end validation.

## Terraform State Management

Terraform uses an S3 backend:

- Bucket: `moeez-terraform-state-lab`
- Key: `environments/dev/terraform.tfstate`
- Region: `ap-south-1`
- Locking: Native S3 lockfile (`use_lockfile = true`)

The backend is managed separately from the application infrastructure.

Never commit Terraform state, saved plans, credentials, private keys, or real environment variable files.

## Application S3 Bucket

The reusable S3 module configures:

- Versioning.
- All four S3 Block Public Access settings.
- HTTPS-only bucket policy.
- SSE-S3 encryption.
- Noncurrent version expiration after 30 days.
- Expired delete-marker cleanup.
- Incomplete multipart upload cleanup after seven days.

Versioning and retained object versions can increase storage costs.

## Repository Structure

```text
terraform-production/
+-- docs/
+-- environments/
¦   +-- dev/
+-- examples/
+-- modules/
+-- packer/
+-- screenshots/
+-- .gitignore
+-- README.md
```

## Prerequisites

- Terraform CLI.
- AWS CLI.
- Packer.
- Git.
- AWS credentials with the required permissions.
- An existing S3 backend bucket.

## Deployment Workflow

Run commands from `environments/dev`.

### 1. Configure AWS credentials

For the existing sandbox profile:

```powershell
$env:AWS_PROFILE = "terraform-sandbox"
```

### 2. Prepare environment variables

```powershell
Copy-Item .\dev.tfvars.example .\dev.tfvars
```

Edit `dev.tfvars` and configure the bucket name and other required values.

The example file does not contain `app_ami_id`. Supply the AMI ID generated by your Packer build as a separate Terraform variable.

For example, add this to your local `dev.tfvars`:

```hcl
app_ami_id = "ami-your-packer-generated-id"
```

Replace the example with an actual AMI ID from your AWS account and region.

Do not commit `dev.tfvars`.

### 3. Initialize Terraform

```powershell
terraform init
```

### 4. Format and validate

```powershell
terraform fmt -recursive
terraform validate
```

### 5. Review the plan

```powershell
terraform plan -var-file="dev.tfvars"
```

Review all proposed changes before applying.

### 6. Apply only after approval

```powershell
terraform apply -var-file="dev.tfvars"
```

Terraform can create billable AWS resources. Review the plan and expected costs before approval.

**Important:** This environment already has deployed resources and remote state. Do not treat it as a fresh deployment or run destructive operations without reviewing their impact.

## Outputs

The development environment exposes:

- `bucket_name`
- `bucket_arn`
- `vpc_id`
- `vpc_cidr`
- `public_subnet_ids`
- `private_app_subnet_ids`
- `private_db_subnet_ids`

Inspect deployed values with:

```powershell
terraform output
```

## Validation Status

### Confirmed

- Terraform plan reported no pending changes at the last recorded validation.
- Two EC2 instances reached `InService` and `Healthy`.
- Both ALB target group registrations reported healthy.
- The ALB returned HTTP `200 OK`.
- The application returned `Infra2Agent application is healthy`.
- The Packer AMI snapshot was verified as encrypted.
- The KMS key policy includes Auto Scaling service-linked-role permissions.

### Remaining Work

- End-to-end private Systems Manager session validation.
- Application-role Secrets Manager retrieval validation.
- Controlled Auto Scaling replacement testing.
- CloudWatch monitoring, dashboards, and alarms.
- HTTPS listener and ACM certificate.
- Further IAM and network hardening.
- CI/CD and rollback validation.

See [docs/production-validation.md](docs/production-validation.md).

## Cost Considerations

Potential ongoing AWS charges include:

- Application Load Balancer.
- EC2 instances and EBS volumes.
- Four interface VPC endpoints.
- S3 storage and versioned objects.
- Customer-managed KMS key.
- Data transfer and other AWS services.

There is no NAT Gateway, but interface endpoints incur hourly and data-processing charges.

Review AWS billing and clean up resources when they are no longer required.

## Documentation

- [Architecture](docs/architecture.md)
- [Deployment](docs/deployment.md)
- [Self-Healing Test](docs/self-healing-test.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Production Validation](docs/production-validation.md)

## Engineering Approach

Infra2Agent follows an architecture-first engineering workflow:

1. Design infrastructure.
2. Implement using Terraform and Packer.
3. Validate connectivity, security, and availability.
4. Troubleshoot real infrastructure failures.
5. Document architecture decisions and operational evidence.
6. Improve the platform through production-engineering practices.
