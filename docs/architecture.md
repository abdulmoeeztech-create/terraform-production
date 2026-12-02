# Infra2Agent — AWS Architecture

> **Status (2 Dec 2026):** The environment is currently destroyed. It was last deployed, tested and destroyed on 1-2 Dec 2026; results are in the README and in production-validation.md.

## 1. Overview

Infra2Agent is a production-style AWS infrastructure project deployed using Terraform and Packer in `ap-south-1` (Mumbai).

The architecture uses a multi-AZ VPC, an internet-facing Application Load Balancer, private EC2 application instances, VPC endpoints for AWS service connectivity, IAM workload identity, customer-managed KMS encryption, a Multi-AZ RDS PostgreSQL database tier, and CloudWatch alarms with SNS alerting.

The architecture does not use a NAT Gateway.

## 2. Network Architecture

### VPC

- VPC CIDR: `10.20.0.0/16`
- Availability Zones: `ap-south-1a` and `ap-south-1b`

### Subnets

| Subnet tier | AZ 1 | AZ 2 |
|---|---|---|
| Public | `10.20.1.0/24` | `10.20.2.0/24` |
| Private application | `10.20.11.0/24` | `10.20.12.0/24` |
| Private database | `10.20.21.0/24` | `10.20.22.0/24` |

The public subnets host the internet-facing ALB.

The private application subnets host EC2 instances managed by the Auto Scaling Group.

Private database subnets host the RDS PostgreSQL instance described in section 12.

## 3. Application Traffic Flow

1. An internet client connects to the ALB using HTTP on port 80.
2. The ALB listener forwards traffic to the application target group.
3. The target group routes requests to healthy EC2 instances.
4. Apache HTTP Server responds with the application health page.

### Load Balancer

- Type: Application Load Balancer
- Scheme: Internet-facing
- Listener: HTTP port 80
- Target group protocol and port: HTTP, port 80
- Target type: Instance
- Health check path: `/`
- Success matcher: `200-399`

HTTPS and ACM integration remain future hardening work.

## 4. Application Compute

The application tier uses:

- Amazon Linux 2023 custom AMI.
- Apache HTTP Server.
- AWS Systems Manager Agent.
- EC2 Launch Template.
- EC2 Auto Scaling Group.

### Auto Scaling Group

| Setting | Value |
|---|---|
| Minimum capacity | 2 |
| Desired capacity | 2 |
| Maximum capacity | 3 |
| Subnets | Private application subnets |
| Health check type | ELB |
| Health check grace period | 180 seconds |
| Target group | Application target group |

The ASG registers instances with the ALB target group and uses a rolling instance refresh configuration.

### Launch Template

- Instance type: `t3.micro`
- AMI: Packer-built Amazon Linux 2023 image
- Instance profile: Application IAM role
- IMDSv2: Required
- Metadata hop limit: 1

## 5. Private AWS Service Connectivity

The architecture uses VPC endpoints to allow private application instances to communicate with required AWS services without a NAT Gateway.

### Interface Endpoints

The following interface endpoints are configured:

| Service | Purpose |
|---|---|
| `ssm` | Systems Manager control-plane connectivity |
| `ssmmessages` | Systems Manager messaging |
| `ec2messages` | Systems Manager messaging compatibility |
| `secretsmanager` | Application secret API access |

Private DNS is enabled.

The endpoints are deployed across the private application subnets. Their security group permits TCP 443 from the application security group.

### S3 Gateway Endpoint

An S3 Gateway endpoint is associated with the private application route table or tables.

This provides private routing to S3 without requiring NAT-based internet access.

### Important Validation Note

Endpoint resources and routing were verified at runtime on 1 Dec 2026: both application instances registered with Systems Manager (checked with Run Command) and an instance read the application secret through the Secrets Manager endpoint, with no NAT Gateway. An interactive Session Manager session has not been tested.

## 6. Security Groups

### ALB Security Group

- Inbound: TCP 80 from `0.0.0.0/0`.
- Outbound: TCP 80 to the application security group.

This is the current HTTP learning configuration, not a complete production ingress policy.

### Application Security Group

- Inbound application traffic: TCP 80 from the ALB security group.
- Outbound HTTPS: TCP 443 to the endpoint security group.
- Outbound S3: TCP 443 to the S3 managed prefix list.
- Outbound database: TCP 5432 to the database security group.

The application instances are placed in private subnets.

### Endpoint Security Group

- Inbound: TCP 443 from the application security group.

### Database Security Group

- Inbound: TCP 5432 from the application security group only.

## 7. IAM Architecture

The EC2 application role is associated with an instance profile.

Its permissions include:

- `AmazonSSMManagedInstanceCore`.
- A customer-managed policy scoped to the application secret.

The secret policy grants the required Secrets Manager read actions against the specific secret ARN. The role has no access to the RDS-managed master secret, which was confirmed at runtime on 1 Dec 2026 when GetSecretValue on it was denied.

The application role is intended for workload access through temporary IAM credentials rather than static access keys.

## 8. Encryption and KMS

EBS encryption by default is enabled in `ap-south-1` using a customer-managed KMS key.

The Packer AMI root snapshot was verified as encrypted with this key.

During deployment, the Auto Scaling Group initially encountered:

`Client.InvalidKMSKey.InvalidState`

The KMS key policy was updated to grant the Auto Scaling service-linked role the required EBS encryption and grant-management permissions.

The original key-policy statements were preserved.

The RDS instance is configured to encrypt its storage with the same customer-managed key. The application S3 bucket separately uses SSE-S3 (`AES256`).

## 9. Secrets Manager

Terraform provisions the secret metadata container:

`terraform-production/dev/app`

The secret has a seven-day recovery window.

The Terraform configuration does not define a secret value. On 1 Dec 2026 a throwaway test value was written manually and an instance retrieved it through the Secrets Manager endpoint. Because deletion keeps the name reserved for the recovery window, the secret is force-deleted at teardown so the name is free for the next deployment. The RDS master password is stored separately, in a secret that RDS manages.

## 10. Terraform State

Terraform state is stored remotely in Amazon S3:

- Bucket: `moeez-terraform-state-lab`
- Key: `environments/dev/terraform.tfstate`
- Region: `ap-south-1`
- Locking: Native S3 lockfile using `use_lockfile = true`

The state backend is managed separately from the application infrastructure.

## 11. Cost Considerations

The current architecture avoids NAT Gateway charges.

However, four interface VPC endpoints incur hourly and data-processing charges. Other potential costs include:

- Application Load Balancer.
- RDS PostgreSQL Multi-AZ instance, storage and backups.
- CloudWatch alarms and the enabled Auto Scaling group metrics.
- EC2 instances and EBS volumes.
- S3 storage and versioning.
- Customer-managed KMS key.
- Data transfer.

Review AWS billing and remove unused resources when the environment is no longer required. The environment is currently destroyed: after the 1-2 Dec 2026 test only the AMI and its snapshot, the KMS key and alias, and the state bucket were kept.

## 12. Database Tier

Terraform provisions a PostgreSQL database on Amazon RDS in the private database subnets.

| Setting | Value |
|---|---|
| Engine | PostgreSQL 16.15 (minor upgrades are automatic; Terraform ignores engine version changes) |
| Instance class | `db.t3.micro` |
| Availability | Multi-AZ |
| Storage | 20 GiB gp3, autoscaling to 100 GiB |
| Database name | `infra2agent` |
| Public access | Disabled |
| Encryption | Customer-managed KMS key |
| Master password | Managed by RDS in Secrets Manager; not defined in Terraform |
| Automated backups | `db_backup_retention_period` variable; default 7 days, 1 day in the dev environment |
| Deletion protection | On by default |
| Final snapshot | Required at destroy; the identifier is a variable and must be unused |

Network and access:

- The database uses a subnet group made of the private database subnets.
- Its security group allows TCP 5432 only from the application security group.
- The application role cannot read the master secret. A separate restricted database user and secret for the application are planned but not built, and the application does not connect to the database yet.

The Free-plan account rejected 7-day backup retention with FreeTierRestrictionError during the 1 Dec 2026 deployment, which is why the dev environment sets 1 day. The exact limit for that plan is not known.

Runtime evidence (1-2 Dec 2026): the endpoint resolved to a private IP and TCP 5432 was open from an application instance. A forced failover completed in about 44 seconds, and the endpoint moved from a node in one database subnet to the other.

## 13. Monitoring and Alerting

- An SNS topic sends alarm notifications to an email subscription. The address is supplied through the `alert_email` variable and is not stored in the repository.
- Six application alarms: Auto Scaling CPU high, Auto Scaling in-service instances low, ALB healthy hosts low, ALB unhealthy hosts, ALB 5xx responses, and target 5xx responses.
- Three database alarms: RDS CPU high, RDS CPU credits low (RDS T3 instances run in unlimited mode, so a low balance means surplus-credit charges rather than throttling), and RDS free storage low.
- Missing data is treated as not breaching.
- Eight Auto Scaling group metrics are enabled; they incur CloudWatch charges while deployed.
- Runtime evidence: on 1 Dec 2026 the SNS subscription was confirmed and a forced alarm delivered an email. No dashboards exist.

## 14. Architecture Status

### Deployed and verified (last run 1-2 Dec 2026; environment since destroyed)

- Multi-AZ VPC and subnet architecture.
- Internet-facing ALB and HTTP listener.
- Private EC2 application tier.
- Two healthy ASG instances.
- Healthy ALB target registrations.
- Packer-built AMI.
- Four interface endpoints and S3 Gateway endpoint.
- IAM instance profile and application role.
- Customer-managed KMS encryption configuration.
- Remote Terraform state.
- Private Systems Manager access (Run Command) and application secret retrieval.
- RDS PostgreSQL Multi-AZ instance, reachable privately, with a forced failover tested.
- CloudWatch alarms and SNS email alerting (a forced alarm delivered an email).

### Remaining validation and hardening

- Interactive Session Manager session test.
- Controlled ASG replacement test at capacity 2.
- HTTPS and ACM.
- CloudWatch dashboards.
- A restricted database user and secret for the application (the application does not use the database yet).
- Further production security review.
