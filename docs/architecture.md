# Infra2Agent — AWS Architecture

## 1. Overview

Infra2Agent is a production-style AWS infrastructure project deployed using Terraform and Packer in `ap-south-1` (Mumbai).

The architecture uses a multi-AZ VPC, an internet-facing Application Load Balancer, private EC2 application instances, VPC endpoints for AWS service connectivity, IAM workload identity, and customer-managed KMS encryption.

The current deployment does not use a NAT Gateway.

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

Private database subnets are provisioned for a future database tier. No RDS instance is currently deployed.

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

Endpoint resources and routing are configured. End-to-end Session Manager access and application-level Secrets Manager retrieval still require explicit validation.

## 6. Security Groups

### ALB Security Group

- Inbound: TCP 80 from `0.0.0.0/0`.
- Outbound: TCP 80 to the application security group.

This is the current HTTP learning configuration, not a complete production ingress policy.

### Application Security Group

- Inbound application traffic: TCP 80 from the ALB security group.
- Outbound HTTPS: TCP 443 to the endpoint security group.
- Outbound S3: TCP 443 to the S3 managed prefix list.

The application instances are placed in private subnets.

### Endpoint Security Group

- Inbound: TCP 443 from the application security group.

## 7. IAM Architecture

The EC2 application role is associated with an instance profile.

Its permissions include:

- `AmazonSSMManagedInstanceCore`.
- A customer-managed policy scoped to the application secret.

The secret policy grants the required Secrets Manager read actions against the specific secret ARN.

The application role is intended for workload access through temporary IAM credentials rather than static access keys.

## 8. Encryption and KMS

EBS encryption by default is enabled in `ap-south-1` using a customer-managed KMS key.

The Packer AMI root snapshot was verified as encrypted with this key.

During deployment, the Auto Scaling Group initially encountered:

`Client.InvalidKMSKey.InvalidState`

The KMS key policy was updated to grant the Auto Scaling service-linked role the required EBS encryption and grant-management permissions.

The original key-policy statements were preserved.

The application S3 bucket separately uses SSE-S3 (`AES256`).

## 9. Secrets Manager

Terraform provisions the secret metadata container:

`terraform-production/dev/app`

The secret has a seven-day recovery window.

The Terraform configuration does not define a secret value. Application-level retrieval remains a validation task.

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
- EC2 instances and EBS volumes.
- S3 storage and versioning.
- Customer-managed KMS key.
- Data transfer.

Review AWS billing and remove unused resources when the environment is no longer required.

## 12. Architecture Status

### Deployed and verified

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

### Remaining validation and hardening

- End-to-end Systems Manager session test.
- Application secret retrieval test.
- Controlled ASG replacement test.
- HTTPS and ACM.
- CloudWatch alarms, dashboards, and operational monitoring.
- Further production security review.
