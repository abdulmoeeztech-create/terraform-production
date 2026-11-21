# Infra2Agent — Production Validation Checklist

## 1. Purpose

This checklist records the validation status of the deployed Infra2Agent AWS infrastructure.

It distinguishes confirmed deployment evidence from runtime tests that remain outstanding.

This is a portfolio project validation record, not a claim of formal production certification or a security audit.

## 2. Environment

| Setting | Value |
|---|---|
| AWS Region | `ap-south-1` |
| Environment | `dev` |
| VPC CIDR | `10.20.0.0/16` |
| Availability Zones | `ap-south-1a`, `ap-south-1b` |
| NAT Gateway | Not deployed |
| Application instances | 2 desired |
| Auto Scaling maximum | 3 |
| Load balancer | Internet-facing ALB |

## 3. Network Validation

| Validation | Status | Evidence |
|---|---|---|
| VPC deployed | Confirmed | VPC `10.20.0.0/16` |
| Two public subnets | Confirmed | Deployed in two AZs |
| Two private application subnets | Confirmed | Deployed in two AZs |
| Two private database subnets | Confirmed | Deployed; no RDS currently |
| Internet Gateway | Confirmed | Configured for public subnets |
| NAT Gateway | Not deployed | Architecture intentionally avoids NAT |
| SSM interface endpoints | Deployed | `ssm`, `ssmmessages`, `ec2messages` |
| Secrets Manager interface endpoint | Deployed | Private DNS enabled |
| S3 Gateway endpoint | Deployed | Configured for private application routing |

Endpoint deployment does not by itself prove end-to-end connectivity.

## 4. Compute and Auto Scaling Validation

| Validation | Status | Evidence |
|---|---|---|
| Packer application AMI | Confirmed | AMI `ami-09c04a29d5a6b0db7` |
| Launch Template | Confirmed | `lt-02ee6bb32f8c8d336`, version 1 |
| IMDSv2 required | Confirmed | Hop limit 1 |
| Auto Scaling Group | Confirmed | `terraform-production-dev-app-asg` |
| Desired capacity | Confirmed | 2 |
| Minimum capacity | Confirmed | 2 |
| Maximum capacity | Confirmed | 3 |
| Two instances running | Confirmed | Baseline deployment evidence |
| Both instances InService and healthy | Confirmed | Baseline ASG inspection |
| Controlled instance replacement | Pending | Test not yet executed |
| Recovery after replacement | Pending | Requires controlled test evidence |

## 5. Load Balancer and Application Validation

| Validation | Status | Evidence |
|---|---|---|
| Internet-facing ALB | Confirmed | Deployed |
| HTTP listener | Confirmed | Port 80 |
| Target group | Confirmed | HTTP port 80 |
| Health-check path | Confirmed | `/` |
| Health-check matcher | Confirmed | `200-399` |
| Both registered targets healthy | Confirmed | Baseline target health |
| ALB application response | Confirmed | HTTP 200 |
| Expected application content | Confirmed | `Infra2Agent application is healthy` |
| Application availability after replacement | Pending | Requires controlled test |

HTTPS with ACM is a future enhancement and is not part of the currently verified HTTP configuration.

## 6. Identity and Security Validation

| Validation | Status | Evidence |
|---|---|---|
| EC2 instance profile | Configured | Application IAM role |
| Systems Manager managed-instance policy | Configured | `AmazonSSMManagedInstanceCore` |
| Secrets Manager read permissions | Configured | Scoped application policy |
| Runtime SSM session | Pending | End-to-end test required |
| Runtime secret retrieval | Pending | End-to-end test required |
| EBS encryption by default | Confirmed | Enabled in the region |
| Customer-managed KMS key | Confirmed | Key configured |
| KMS Auto Scaling permissions | Updated | Key policy includes service-linked role permissions |
| Packer snapshot encryption | Confirmed | Encrypted snapshot |
| S3 public access block | Configured | Application bucket |
| S3 HTTPS-only access | Configured | Bucket policy |
| S3 server-side encryption | Configured | SSE-S3 |
| S3 versioning | Configured | Enabled |

Configuration evidence should not be treated as proof of successful runtime authorization.

## 7. Terraform State and Configuration

| Validation | Status | Evidence |
|---|---|---|
| Remote S3 backend | Confirmed | Configured |
| Native S3 state lockfile | Confirmed | `use_lockfile = true` |
| Terraform validation | Confirmed | Previously successful |
| Terraform plan | Confirmed | Previously returned no changes |
| Local `dev.tfvars` ignored by Git | Confirmed | `git check-ignore` |
| No unexpected infrastructure drift | Requires recheck | Run a fresh plan before final sign-off |

## 8. Operational Test Commands

Run these from `environments/dev` after confirming the AWS profile and region.

### Verify AWS identity

```powershell
aws sts get-caller-identity
```

### Verify Auto Scaling capacity

```powershell
aws autoscaling describe-auto-scaling-groups `
  --auto-scaling-group-names terraform-production-dev-app-asg `
  --query "AutoScalingGroups[0].{Min:MinSize,Desired:DesiredCapacity,Max:MaxSize,Instances:Instances[*].{Id:InstanceId,Health:HealthStatus,Lifecycle:LifecycleState}}" `
  --output json
```

### Verify ALB target health

```powershell
aws elbv2 describe-target-health `
  --target-group-arn <TARGET_GROUP_ARN> `
  --output table
```

### Verify application response

```powershell
$ALB_DNS = "terraform-production-dev-alb-1718137406.ap-south-1.elb.amazonaws.com"

Invoke-WebRequest -Uri "http://$ALB_DNS/" -UseBasicParsing
```

### Verify Terraform configuration

```powershell
terraform validate
terraform plan -var-file="dev.tfvars"
```

Review the plan before any apply operation.

## 9. Outstanding Validation Work

The following tasks remain open:

1. Establish an end-to-end Systems Manager session to a private EC2 instance.
2. Test application IAM permissions by retrieving the configured secret without exposing its value.
3. Execute the controlled ASG replacement test during an approved maintenance window.
4. Verify that the replacement instance becomes healthy in the ASG and ALB target group.
5. Verify application availability after replacement.
6. Run a fresh Terraform plan and investigate any unexpected drift.

Record timestamps, resource IDs, command output, and results for each test.

## 10. Cost and Operational Considerations

The architecture avoids NAT Gateway charges but includes resources that can incur ongoing costs:

- EC2 instances and EBS storage.
- Application Load Balancer.
- Four interface VPC endpoints.
- S3 storage and requests.
- Customer-managed KMS key.
- Data transfer and service requests.

Review resource usage and AWS billing before leaving the environment running.

## 11. Final Assessment

The deployed environment has confirmed baseline evidence for:

- Multi-AZ VPC and subnet deployment.
- Private application compute.
- Two healthy Auto Scaling instances.
- Healthy ALB targets.
- Successful HTTP 200 application response.
- KMS-backed EBS encryption configuration.
- S3-backed Terraform remote state.

The following capabilities are configured but not yet fully validated end to end:

- Private Systems Manager access.
- Runtime Secrets Manager retrieval.
- Automatic instance replacement and recovery.

The project should be described as having a validated deployment baseline with additional operational tests pending. Do not describe pending tests as completed.
