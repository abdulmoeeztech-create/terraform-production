# Infra2Agent — Production Validation Checklist

## 1. Purpose

This checklist records the validation status of the Infra2Agent AWS infrastructure. The environment is currently destroyed. Rows without a date were recorded before the 1-2 Dec 2026 run, and the stack was destroyed after each run, so resource IDs from earlier runs no longer exist. Runtime results from the 1-2 Dec 2026 run are in section 12.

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
| Two private database subnets | Confirmed | Deployed; host the RDS instance (section 12) |
| Internet Gateway | Confirmed | Configured for public subnets |
| NAT Gateway | Not deployed | Architecture intentionally avoids NAT |
| SSM interface endpoints | Deployed | `ssm`, `ssmmessages`, `ec2messages` |
| Secrets Manager interface endpoint | Deployed | Private DNS enabled |
| S3 Gateway endpoint | Deployed | Configured for private application routing |

Endpoint deployment does not by itself prove end-to-end connectivity. Connectivity through these endpoints was verified on 1 Dec 2026 (section 12).

## 4. Compute and Auto Scaling Validation

| Validation | Status | Evidence |
|---|---|---|
| Packer application AMI | Confirmed | AMI `ami-09c04a29d5a6b0db7` |
| Launch Template | Confirmed | Created by Terraform (the ID changes on each deployment) |
| IMDSv2 required | Confirmed | Hop limit 1 |
| Auto Scaling Group | Confirmed | `terraform-production-dev-app-asg` |
| Desired capacity | Confirmed | 2 |
| Minimum capacity | Confirmed | 2 |
| Maximum capacity | Confirmed | 3 |
| Two instances running | Confirmed | Baseline deployment evidence |
| Both instances InService and healthy | Confirmed | Baseline ASG inspection |
| Controlled instance replacement | Pending | Not executed at capacity 2 (passed once at capacity 1 on 29 Oct 2026) |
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
| Runtime SSM access | Confirmed (1 Dec 2026) | Both instances Online through the interface endpoints; verified with Run Command |
| Interactive Session Manager session | Pending | Not tested |
| Runtime secret retrieval | Confirmed (1 Dec 2026) | Instance read the application secret through the Secrets Manager endpoint; the role was denied on the RDS master secret |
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
| Terraform plan | Confirmed | 65 to add before the 1 Dec 2026 deployment; 65 to destroy before teardown |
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
$ALB_DNS = aws elbv2 describe-load-balancers --names terraform-production-dev-alb --query "LoadBalancers[0].DNSName" --output text --profile terraform-sandbox --region ap-south-1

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

1. Establish an interactive Session Manager session to a private EC2 instance (Run Command access was verified on 1 Dec 2026).
2. Execute the controlled ASG replacement test at capacity 2 during an approved maintenance window.
3. Verify that the replacement instance becomes healthy in the ASG and ALB target group.
4. Verify application availability after replacement.
5. After the next deployment, run a fresh Terraform plan and investigate any unexpected drift.

Record timestamps, resource IDs, command output, and results for each test.

## 10. Cost and Operational Considerations

The architecture avoids NAT Gateway charges but includes resources that can incur ongoing costs:

- EC2 instances and EBS storage.
- Application Load Balancer.
- Four interface VPC endpoints.
- RDS PostgreSQL Multi-AZ instance, storage and backups.
- CloudWatch alarms and the enabled Auto Scaling group metrics.
- S3 storage and requests.
- Customer-managed KMS key.
- Data transfer and service requests.

Review resource usage and AWS billing before leaving the environment running. After the 1-2 Dec 2026 test the whole stack was destroyed; only the AMI and its snapshot, the KMS key and alias, and the state bucket were kept.

## 11. Final Assessment

When deployed, the environment had confirmed baseline evidence for:

- Multi-AZ VPC and subnet deployment.
- Private application compute.
- Two healthy Auto Scaling instances.
- Healthy ALB targets.
- Successful HTTP 200 application response.
- KMS-backed EBS encryption configuration.
- S3-backed Terraform remote state.

The following were validated at runtime on 1-2 Dec 2026 (section 12):

- Private Systems Manager access (Run Command).
- Runtime Secrets Manager retrieval.
- RDS Multi-AZ failover and private database reachability.
- SNS alarm delivery.

The following are still not validated end to end:

- Interactive Session Manager sessions.
- Automatic instance replacement and recovery at capacity 2.

The project should be described as having a validated deployment baseline with additional operational tests pending. Do not describe pending tests as completed.

## 12. Runtime Validation Results (1-2 Dec 2026)

The reviewed 65-resource stack was deployed once, tested and destroyed. The first apply created 61 resources, then the RDS instance was rejected with FreeTierRestrictionError because 7-day automated backups exceed what the Free-plan account allows. With retention set to 1 day through the db_backup_retention_period variable, the second apply created the remaining 4 resources.

| Check | Status | Evidence |
|---|---|---|
| Instances launch with CMK-encrypted volumes | Confirmed | Both ASG instances |
| ALB targets and application | Confirmed | Both targets healthy, HTTP 200 |
| Systems Manager access without NAT | Confirmed | Both instances Online through the interface endpoints; verified with Run Command |
| Application secret retrieval | Confirmed | Read from an instance through the Secrets Manager endpoint using a throwaway test value |
| Least privilege on the database secret | Confirmed | Instance role denied GetSecretValue on the RDS master secret |
| Database reachability | Confirmed | Endpoint resolves to a private IP, TCP 5432 open from an instance, not publicly accessible |
| Multi-AZ failover | Confirmed | Forced failover completed in about 44 seconds; the endpoint IP moved from the 1a subnet to the 1b subnet |
| Alarm delivery | Confirmed | SNS subscription confirmed; a forced alarm delivered an email |
| Teardown | Confirmed | 65 resources destroyed in about 7m41s; leftover scan clean; Terraform state empty |
| Interactive Session Manager session | Not tested | |
| ASG replacement at capacity 2 | Not tested | |
| HTTPS with ACM | Not implemented | |

Kept after teardown: the Packer AMI and its snapshot, the KMS key and alias, and the Terraform state bucket.
