# Infra2Agent — Production-Style AWS Infrastructure with Terraform

A hands-on AWS infrastructure project focused on building, deploying, validating, and documenting production-style cloud infrastructure using Terraform, Packer, and AWS native services.

The project demonstrates a secure, multi-AZ AWS architecture with private application instances, an Application Load Balancer, Auto Scaling, Systems Manager connectivity, a Multi-AZ PostgreSQL database, CloudWatch alarms with SNS email alerts, and encrypted Terraform state.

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
- Multi-AZ Amazon RDS for PostgreSQL in private database subnets, encrypted with a customer-managed KMS key, with an RDS-managed master password stored in Secrets Manager.
- CloudWatch alarms for the Auto Scaling Group, the load balancer, and the database, with SNS email notifications.
- IAM roles and least-privilege-oriented permissions.
- EBS encryption using a customer-managed KMS key.
- Remote Terraform state stored in Amazon S3 with native state locking.

**Current status:** The full environment (65 Terraform-managed resources) was deployed, runtime-tested, and destroyed in a single controlled window on 1–2 December 2026. The AWS resources are not running now. The configuration can be applied again (see [Deployment Workflow](#deployment-workflow) and [Teardown](#teardown)). Test results are in [Validation and Testing](#validation-and-testing), and several checks remain open.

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
| Database | Amazon RDS for PostgreSQL 16, db.t3.micro, Multi-AZ |
| Monitoring | CloudWatch alarms, SNS email notifications |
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

Application instances reach the RDS instance in the private database subnets on TCP 5432. Access is restricted by security groups.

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

The Packer template installs Apache and the SSM Agent, and the image serves a basic health-check page.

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

Runtime result (1–2 December 2026): both application instances registered with Systems Manager through the interface endpoints with no NAT Gateway, and an instance read a secret through the Secrets Manager endpoint. An interactive Session Manager session has not been tested.

### 5. IAM and Security

- EC2 instance role and instance profile.
- `AmazonSSMManagedInstanceCore` managed policy.
- Scoped Secrets Manager read permissions: the instance role can read only the application secret. At runtime it was denied access to the RDS master secret.
- Private application instances.
- Application inbound HTTP access restricted to the ALB security group.
- HTTPS access to interface endpoints restricted to the application security group.
- Application security group egress is restricted to HTTPS to the endpoint security group, S3 through the gateway-endpoint prefix list, and PostgreSQL to the database security group. There is no allow-all egress rule.
- IMDSv2 required on EC2 instances.
- EBS encryption by default is enabled in `ap-south-1` with the customer-managed key. This is an account-level setting configured outside this Terraform code.
- The customer-managed KMS key and its alias `alias/infra2agent-ebs` are created outside this repository. Terraform looks the key up by alias.
- Packer-built root volume snapshot encrypted.
- KMS key policy includes permissions required by the Auto Scaling service-linked role.
- Application S3 bucket uses server-side encryption with Amazon S3-managed keys (SSE-S3).

Secrets Manager secret metadata is configured for:

```text
terraform-production/dev/app
```

The secret is configured with a seven-day recovery window. Terraform creates the secret but not a value, and no secret value is stored in this repository. During the 1–2 December test, a throwaway value was set by hand and an application instance read it successfully.

Because of the recovery window, redeploying the same secret name after a destroy requires force-deleting the old secret first (see [Teardown](#teardown)).

### 6. RDS PostgreSQL

- Amazon RDS for PostgreSQL 16 (16.15 at deployment time; Terraform ignores later minor-version upgrades).
- Instance class `db.t3.micro`, Multi-AZ.
- 20 GiB gp3 storage with storage autoscaling up to 100 GiB.
- Storage encrypted with the customer-managed KMS key.
- Not publicly accessible. The database security group allows TCP 5432 only from the application security group.
- Master password managed by RDS and stored in Secrets Manager. Terraform outputs the secret ARN, not the password.
- Deletion protection is on by default (`db_deletion_protection`).
- A final snapshot is taken on destroy (`db_final_snapshot_identifier`).
- Automated backup retention is configurable (`db_backup_retention_period`, default 7 days). On an AWS Free-plan account, RDS rejected the default 7-day retention (`FreeTierRestrictionError`), so the dev environment overrides it to 1 day in its local variable file.

### 7. Monitoring and Alerting

- SNS topic with an email subscription. The address comes from the `alert_email` variable and is not stored in this repository. The subscription must be confirmed from the email AWS sends.
- Nine CloudWatch alarms: six for the Auto Scaling Group and load balancer (ASG CPU, ASG in-service capacity, healthy hosts, unhealthy hosts, ALB 5xx, target 5xx) and three for RDS (CPU, CPU credit balance, free storage).
- Missing data is treated as not breaching, and every alarm notifies the SNS topic.
- Eight ASG group metrics are enabled.

### 8. Terraform Remote State

Terraform state is stored remotely in Amazon S3.

| Setting | Value |
|---|---|
| S3 bucket | `moeez-terraform-state-lab` |
| State key | `environments/dev/terraform.tfstate` |
| AWS region | `ap-south-1` |
| Locking | S3 native lockfile |
| Configuration | `use_lockfile = true` |

The backend bucket is managed separately from the application infrastructure.

Never commit Terraform state, saved plans, credentials, private keys, or real environment variable files to Git.

### 9. Application S3 Bucket

The application S3 bucket includes:

- Versioning enabled.
- All four S3 Block Public Access settings enabled.
- HTTPS-only bucket policy.
- Server-side encryption using SSE-S3 (`AES256`).
- Noncurrent object version expiration after 30 days.
- Expired delete marker cleanup.
- Incomplete multipart upload cleanup after 7 days.

### 10. Continuous Integration

A GitHub Actions workflow runs on pushes and pull requests to `master`, with path filters:

- `terraform fmt -check -recursive`
- `terraform init -backend=false`
- `terraform validate`

The workflow uses no AWS credentials. It covers Terraform only. Plan and apply automation is not implemented.

---

## Repository Structure

```text
terraform-production/
├── .github/
│   └── workflows/
│       └── terraform-ci.yml
├── docs/
│   ├── architecture.md
│   ├── deployment.md
│   ├── production-validation.md
│   ├── self-healing-test.md
│   └── troubleshooting.md
├── environments/
│   └── dev/
│       ├── .terraform.lock.hcl
│       ├── dev.tfvars.example
│       ├── main.tf
│       ├── monitoring.tf
│       ├── outputs.tf
│       ├── rds.tf
│       └── variables.tf
├── examples/
│   ├── ec2-secrets-manager-lab/
│   │   ├── README.md
│   │   └── main.tf.example
│   └── secrets-manager-iam/
│       └── main.tf.example
├── modules/
│   ├── s3/
│   │   ├── main.tf
│   │   ├── outputs.tf
│   │   └── variables.tf
│   └── vpc/
│       ├── main.tf
│       ├── outputs.tf
│       └── variables.tf
├── packer/
│   └── app.pkr.hcl
├── screenshots/
│   ├── alb-http-200.png
│   ├── asg-healthy.png
│   └── target-group-healthy.png
├── .gitignore
└── README.md
```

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
- A customer-managed KMS key with the alias `alias/infra2agent-ebs`, whose key policy allows the Auto Scaling service-linked role. This repository does not create it.
- An email address to receive alarm notifications.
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

Update `environments/dev/dev.tfvars` with the required values. Two variables have no default and must be set: the Packer-generated AMI ID and the alert email address.

```hcl
app_ami_id  = "ami-xxxxxxxxxxxxxxxxx"
alert_email = "you@example.com"
```

On an AWS Free-plan account, also set a lower backup retention (the 1–2 December run used 1 day):

```hcl
db_backup_retention_period = 1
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

Review the complete plan before applying it. On a clean state it should show 65 resources to add.

If the planned changes are expected and approved:

```powershell
terraform apply -var-file="dev.tfvars"
```

Creating the Multi-AZ RDS instance takes roughly 15 minutes. Confirm the SNS subscription from the email AWS sends, or no alarm notification will be delivered.

**Important:** The environment was destroyed after validation, so applying creates every resource again. It is not a guarantee that applying the configuration in a new AWS account will reproduce the same environment without additional setup. Confirm the backend, AMI, variables, KMS key alias, permissions, and existing Terraform state first. Terraform apply creates billable AWS resources, including a Multi-AZ RDS instance, an Application Load Balancer, and four interface VPC endpoints.

### Teardown

The database is protected against accidental deletion, so a plain destroy fails. Tear down in this order:

1. In `dev.tfvars`, set `db_deletion_protection = false` and `db_apply_immediately = true`, then apply that change on its own.
2. Make sure `db_final_snapshot_identifier` names a snapshot that does not exist yet. A destroy takes a final snapshot and fails if the name is taken.
3. Run `terraform destroy -var-file="dev.tfvars"` and review the plan first. The 1–2 December destroy took under 8 minutes.
4. Force-delete the application secret so its name can be reused, because it sits in a seven-day recovery window after the destroy:

   ```powershell
   aws secretsmanager delete-secret --secret-id terraform-production/dev/app --force-delete-without-recovery
   ```

5. Remove the two teardown variables from `dev.tfvars` so deletion protection is on again for the next deployment.
6. Delete the final RDS snapshot if you no longer need it. Snapshots, and the AMI with its backing snapshot, keep billing after a destroy.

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
- `db_endpoint` — RDS endpoint (host and port).
- `db_port` — RDS port.
- `db_name` — Database name.
- `db_master_user_secret_arn` — ARN of the RDS-managed master secret (not the password).

Inspect deployed values from `environments/dev` with:

```powershell
terraform output
```

The ALB DNS name is not a Terraform output. Look it up with:

```powershell
aws elbv2 describe-load-balancers --names terraform-production-dev-alb --query "LoadBalancers[0].DNSName" --output text
```

## Validation and Testing

### Runtime validation, 1–2 December 2026

All 65 resources were created, tested, and destroyed in one controlled window.

| Validation | Result |
|---|---|
| Terraform apply | 61 resources were created by the first apply. The RDS create was then rejected by the Free-plan backup-retention limit. After `db_backup_retention_period = 1`, the remaining 4 resources were created. |
| Terraform drift | A plan run after deployment (including the failover test) showed only the two intentionally changed teardown variables. |
| Auto Scaling Group | Both instances launched successfully from the encrypted AMI. |
| ALB target group | Both targets healthy. |
| Application HTTP test | HTTP 200 through the ALB (status code only on this run). |
| Systems Manager | Both instances Online through the private endpoints with no NAT Gateway. A command ran on an instance through Run Command. |
| Secrets Manager | An instance read the application secret through the Secrets Manager endpoint, using a throwaway value set by hand. The same role was denied access to the RDS master secret. |
| RDS | Available, Multi-AZ, storage encrypted, deletion protection on, not publicly accessible. The endpoint resolved to a private IP in the database subnets, and TCP 5432 was open from an application instance. |
| RDS failover | A forced failover completed in about 44 seconds. The endpoint's IP moved from the AZ-a database subnet to the AZ-b database subnet, and TCP 5432 stayed open. The availability-zone fields reported by `describe-db-instances` did not change in the checks run afterwards. |
| Alerting | The SNS email subscription was confirmed. One alarm was forced into the ALARM state and the notification email arrived. |
| Teardown | Destroy removed all 65 resources. A follow-up scan found no leftover compute, network, database, secret, topic, or alarm resources. |

### Recorded earlier

These checks come from an earlier deployment, before the Auto Scaling Group moved to 2 / 2 / 3, and were not repeated in the December window.

| Validation | Recorded result |
|---|---|
| Application response | Expected health-page content |
| Self-healing test | An instance was terminated and replaced by a healthy one (single-instance configuration) |
| EBS encryption | Encrypted AMI/root snapshot verified |
| KMS permissions | ASG service-linked-role permissions present in key policy |

### Remaining Validation Work

The following tests are not yet confirmed complete:

- Establishing an interactive AWS Systems Manager Session Manager session to a private EC2 instance (only Run Command was tested).
- A controlled Auto Scaling instance replacement and instance refresh test for the 2 / 2 / 3 configuration.
- Triggering the remaining CloudWatch alarms under real conditions (one alarm was forced).
- Implementing HTTPS with ACM, which needs a domain and DNS.
- Confirming the AMI in use was built from the current Packer template.
- Additional IAM and network security review.
- Plan and apply automation in CI, and rollback validation.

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
- Multi-AZ RDS instance and storage.
- KMS customer-managed key.
- Secrets Manager secrets.
- CloudWatch alarms and enabled Auto Scaling group metrics.
- S3 storage and versioning.
- Snapshots that outlive a destroy: the AMI's backing snapshot and any final RDS snapshot.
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

- Add HTTPS using AWS Certificate Manager and an HTTP-to-HTTPS redirect.
- Test an interactive Session Manager session.
- Execute and document a controlled ASG replacement test for the current configuration.
- Trigger and document the remaining CloudWatch alarms.
- Add a Terraform plan workflow in CI using GitHub OIDC with a least-privilege role and no automatic apply.
- Implement deployment and rollback workflows.
- Perform further IAM, network, and security hardening.

---

## Project Status

**Deployed, runtime-tested, and destroyed (1–2 December 2026). Networking, the Auto Scaling group and ALB, private Systems Manager and Secrets Manager connectivity, the Multi-AZ database, and alerting were validated. HTTPS and several validation items remain open.**
