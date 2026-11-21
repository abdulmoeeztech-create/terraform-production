
# Infra2Agent — Production-Style AWS Infrastructure with Terraform

A hands-on AWS infrastructure project focused on building, deploying, validating, and documenting production-style cloud infrastructure using Terraform, Packer, and AWS native services.

The project demonstrates a secure, multi-AZ AWS architecture with private application instances, an Application Load Balancer, Auto Scaling, Systems Manager connectivity, and encrypted Terraform state.

---

## Project Overview

Infra2Agent is designed to demonstrate practical cloud infrastructure engineering skills through an end-to-end AWS implementation.

The infrastructure includes:

- Multi-AZ VPC architecture.
- Public and private subnet separation.
- Internet-facing Application Load Balancer.
- Private EC2 instances managed by an Auto Scaling Group.
- Custom Amazon Linux 2023 AMI built using Packer.
- AWS Systems Manager connectivity through VPC interface endpoints.
- Secrets Manager connectivity through a private interface endpoint.
- S3 Gateway VPC endpoint for private S3 access.
- IAM roles and least-privilege-oriented permissions.
- EBS encryption using a customer-managed KMS key.
- Remote Terraform state stored in Amazon S3 with native state locking.

**Current status:** Core infrastructure has been deployed and validated. The ALB returned HTTP 200 during the last recorded application validation, and both registered targets were healthy. Additional runtime validation and security hardening remain in progress.

---

## Architecture

### Infrastructure Summary

| Component | Configuration |
|---|---|
| Cloud provider | AWS |
| Region | ap-south-1 |
| Availability Zones | ap-south-1a, ap-south-1b |
| VPC CIDR | 10.20.0.0/16 |
| Public subnet A | 10.20.1.0/24 |
| Public subnet B | 10.20.2.0/24 |
| Private application subnet A | 10.20.11.0/24 |
| Private application subnet B | 10.20.12.0/24 |
| Private database subnet A | 10.20.21.0/24 |
| Private database subnet B | 10.20.22.0/24 |
| Load balancer | Application Load Balancer |
| Compute | EC2 Auto Scaling Group |
| Instance type | t3.micro |
| ASG minimum / desired / maximum | 2 / 2 / 3 |
| Operating system | Amazon Linux 2023 |
| AMI creation | HashiCorp Packer |
| Instance management | AWS Systems Manager |
| Terraform state | Amazon S3 |
| State locking | S3 native lockfile |

### High-Level Traffic Flow

```text
                         Internet
                            |
                    Application Load
                        Balancer
                       HTTP : 80
                            |
                     Target Group
                            |
               -------------------------
               |                       |
          Private App A           Private App B
          EC2 Instance            EC2 Instance
               |                       |
               -----------+-------------
                          |
                  VPC Endpoints
                          |
       -----------------------------------------
       |             |             |           |
      SSM        SSM Messages  EC2 Messages  Secrets
                                             Manager

                          |
                    S3 Gateway
                      Endpoint
                          |
                     Amazon S3
```

Application instances run in private subnets and receive application traffic through the ALB.

AWS service connectivity is provided through VPC endpoints. The architecture does not use a NAT Gateway.

---

## Core Infrastructure Components

### 1. Networking

- Custom VPC with CIDR `10.20.0.0/16`.
- Two Availability Zones.
- Two public subnets.
- Two private application subnets.
- Two private database subnets.
- Internet Gateway for public-subnet connectivity.
- Route tables and security groups.
- No NAT Gateway.

### 2. Application Load Balancer

- Internet-facing Application Load Balancer.
- HTTP listener on port 80.
- Target group forwarding traffic to application instances.
- Health check path `/`.
- Health check matcher `200-399`.
- Application instances are registered through the Auto Scaling Group.

### 3. EC2 and Auto Scaling

- Launch Template for application instances.
- Custom Amazon Linux 2023 AMI built using Packer.
- EC2 instances deployed in private application subnets.
- Instance type: `t3.micro`.
- Auto Scaling Group configuration:
  - Minimum capacity: 2
  - Desired capacity: 2
  - Maximum capacity: 3
- Multi-AZ instance distribution.
- Elastic Load Balancing health checks.
- Instance refresh configuration.
- IMDSv2 required.

The application image installs Apache and the SSM Agent and serves a basic health-check page.

Expected application response:

```text
Infra2Agent application is healthy
```

### 4. Private AWS Service Connectivity

The project uses VPC endpoints to avoid requiring a NAT Gateway for the configured AWS service paths.

**Interface endpoints:**

- `ssm`
- `ssmmessages`
- `ec2messages`
- `secretsmanager`

**Gateway endpoint:**

- `s3`

The interface endpoints use private DNS. Their security group allows HTTPS traffic from the application security group.

End-to-end Systems Manager and Secrets Manager runtime access still require validation.

### 5. IAM and Security

- EC2 instance role and instance profile.
- `AmazonSSMManagedInstanceCore` managed policy.
- Scoped Secrets Manager read permissions.
- Private application instances.
- Application inbound HTTP access restricted to the ALB security group.
- HTTPS access to interface endpoints restricted to the application security group.
- IMDSv2 required on EC2 instances.
- EBS encryption by default enabled in the AWS region.
- Customer-managed KMS key used for EBS encryption.
- Packer-built root volume snapshot encrypted.
- KMS key policy includes permissions required by the Auto Scaling service-linked role.
- Application S3 bucket uses server-side encryption with Amazon S3-managed keys (SSE-S3).

Secrets Manager secret metadata is configured for:

```text
terraform-production/dev/app
```

The secret is configured with a seven-day recovery window. No secret value is documented in this repository. Runtime retrieval has not yet been confirmed.

### 6. Terraform Remote State
Never commit Terraform state, saved plans, credentials, private keys, or real environment variable files to Git.
Terraform state is stored remotely in Amazon S3.

| Setting | Value |
|---|---|
| S3 bucket | `moeez-terraform-state-lab` |
| State key | `environments/dev/terraform.tfstate` |
| AWS region | `ap-south-1` |
| Locking | S3 native lockfile |
| Configuration | `use_lockfile = true` |

The backend bucket is managed separately from the application infrastructure.

### 7. Application S3 Bucket

The application S3 bucket includes:

- Versioning enabled.
- All four S3 Block Public Access settings enabled.
- HTTPS-only bucket policy.
- Server-side encryption using SSE-S3 (`AES256`).
- Noncurrent object version expiration after 30 days.
- Expired delete marker cleanup.
- Incomplete multipart upload cleanup after 7 days.

---

## Repository Structure

terraform-production/
│
├── .github/
│
├── docs/
│   ├── architecture.md
│   ├── deployment.md
│   ├── production-validation.md
│   ├── self-healing-test.md
│   └── troubleshooting.md
│
├── environments/
│   └── dev/
│       ├── backend.tf
│       ├── main.tf
│       ├── outputs.tf
│       ├── providers.tf
│       ├── variables.tf
│       └── dev.tfvars.example
│
├── examples/
│
├── modules/
│   ├── s3/
│   └── vpc/
│
├── packer/
│   └── app.pkr.hcl
│
├── screenshots/
│
├── .gitignore
└── README.md

*The structure above is illustrative. Confirm directory and file names against the actual repository.*

---

## Prerequisites

Install the following tools:

- [Terraform](https://developer.hashicorp.com/terraform/install)
- [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
- [HashiCorp Packer](https://developer.hashicorp.com/packer/install)
- [Git](https://git-scm.com/downloads)

You also need:

- An AWS account.
- Configured AWS credentials.
- An AWS CLI profile with the required permissions.
- An existing S3 bucket for Terraform remote state.
- Access to the required AWS services in `ap-south-1`.

Verify your AWS profile:

```powershell
aws sts get-caller-identity --profile terraform-sandbox
```

---

## Deployment Workflow

For the complete deployment procedure, prerequisites, and validation commands, see the [Deployment Guide](docs/deployment.md).

The high-level workflow is:

### 1. Build the Application AMI

Run these commands from the repository root:

```powershell
packer init .\packer\app.pkr.hcl
packer validate .\packer\app.pkr.hcl
packer build .\packer\app.pkr.hcl
```

Record the AMI ID returned by Packer.

### 2. Configure Terraform Variables

From the repository root:

```powershell
Copy-Item .\environments\dev\dev.tfvars.example .\environments\dev\dev.tfvars
```

Update `environments/dev/dev.tfvars` with the required values, including the Packer-generated AMI ID:

```hcl
app_ami_id = "ami-xxxxxxxxxxxxxxxxx"
```

Do not commit `dev.tfvars` or other files containing sensitive values.

### 3. Initialize and Validate Terraform

Change to the development environment directory:

```powershell
Set-Location .\environments\dev
```

Initialize Terraform:

```powershell
terraform init
```

Format the Terraform configuration from the repository root:

```powershell
Set-Location ..\..
terraform fmt -recursive
```

Return to the development environment directory:

```powershell
Set-Location .\environments\dev
```

Validate the configuration:

```powershell
terraform validate
```

### 4. Review and Apply the Infrastructure Plan

```powershell
terraform plan -var-file="dev.tfvars"
```

Review the complete plan before applying it.

If the planned changes are expected and approved:

```powershell
terraform apply -var-file="dev.tfvars"
```

**Important:** This repository describes an existing deployed environment. It is not a guarantee that applying the configuration in a new AWS account will reproduce the same environment without additional setup. Confirm the backend, AMI, variables, permissions, and existing Terraform state first. Terraform apply can create billable AWS resources or modify existing infrastructure.

---


## Outputs

The development environment exposes the following Terraform outputs:

- `bucket_name` — Application S3 bucket name.
- `bucket_arn` — Application S3 bucket ARN.
- `vpc_id` — VPC ID.
- `vpc_cidr` — VPC CIDR range.
- `public_subnet_ids` — Public subnet IDs.
- `private_app_subnet_ids` — Private application subnet IDs.
- `private_db_subnet_ids` — Private database subnet IDs.

Inspect deployed values from `environments/dev` with:

```powershell
terraform output
```


## Validation and Testing

The following checks were confirmed during the last recorded infrastructure validation:

| Validation | Recorded result |
|---|---|
| Terraform plan | No changes at the last recorded plan |
| EC2 instances | Two running instances |
| Auto Scaling Group | Both instances InService and Healthy |
| ALB target group | Both targets healthy |
| Application HTTP test | HTTP 200 |
| Application response | Expected health-page content |
| EBS encryption | Encrypted AMI/root snapshot verified |
| KMS permissions | ASG service-linked-role permissions present in key policy |

Example application test:

```powershell
Invoke-WebRequest -Uri "http://terraform-production-dev-alb-1718137406.ap-south-1.elb.amazonaws.com"
```

The recorded successful response included:

```text
Infra2Agent application is healthy
```

### Remaining Validation Work

The following tests are not yet confirmed complete:

- Establishing an interactive AWS Systems Manager session to a private EC2 instance.
- Retrieving a secret from Secrets Manager from an application instance.
- Performing a controlled Auto Scaling instance replacement test.
- Validating CloudWatch monitoring and alerting.
- Implementing HTTPS with ACM.
- Additional IAM and network security review.
- CI/CD integration and rollback validation.

See the detailed validation documents:

- [Production Validation](docs/production-validation.md)
- [Self-Healing Test](docs/self-healing-test.md)
- [Troubleshooting Guide](docs/troubleshooting.md)

---

## Cost Considerations

The architecture avoids NAT Gateway hourly and data-processing charges, but it is not cost-free.

Potential recurring costs include:

- Application Load Balancer.
- EC2 instances and EBS volumes.
- Four interface VPC endpoints.
- KMS customer-managed key.
- S3 storage and versioning.
- Data transfer and endpoint data processing.

Review AWS pricing and billing before deploying or leaving resources running.

---

## Documentation

Detailed project documentation:

| Document | Description |
|---|---|
| [Architecture](docs/architecture.md) | Infrastructure architecture, components, and traffic flow |
| [Deployment](docs/deployment.md) | Packer and Terraform deployment workflow |
| [Production Validation](docs/production-validation.md) | Validation evidence and remaining checks |
| [Self-Healing Test](docs/self-healing-test.md) | Auto Scaling replacement test procedure |
| [Troubleshooting](docs/troubleshooting.md) | Common deployment and infrastructure issues |

---

## Engineering Approach

This project follows an architecture-first implementation approach:

1. Understand the infrastructure requirements.
2. Design the AWS architecture.
3. Implement infrastructure using Terraform.
4. Build custom application images using Packer.
5. Validate deployed AWS resources.
6. Troubleshoot infrastructure and service integration issues.
7. Document implementation decisions and validation evidence.
8. Identify improvements for security, reliability, and automation.

The objective is to demonstrate practical cloud infrastructure engineering—not simply Terraform syntax or resource creation.

---

## Future Improvements

Planned improvements include:

- Complete SSM and Secrets Manager runtime validation.
- Execute and document a controlled ASG replacement test.
- Add HTTPS using AWS Certificate Manager.
- Improve CloudWatch monitoring, alarms, and observability.
- Add CI/CD automation.
- Implement deployment and rollback workflows.
- Perform further IAM, network, and security hardening.

---

## Project Status

**Core infrastructure deployed. Application health and ALB target health validated. Additional production-readiness checks remain in progress.**
