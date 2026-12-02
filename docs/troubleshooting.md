# Infra2Agent — Troubleshooting Guide

## 1. Purpose

This document records common troubleshooting areas for the Infra2Agent AWS infrastructure.

It includes issues encountered during implementation and diagnostic steps for future failures.

## 2. Terraform State Locking

### Symptoms

Terraform reports that it cannot acquire the state lock.

### Investigation

Inspect the Terraform command output and identify:

- Backend S3 bucket.
- State object key.
- Lock information.
- Whether another Terraform operation is running.

The configured backend uses S3 native lockfile-based state locking.

### Resolution approach

1. Confirm that no other Terraform process is running.
2. Check whether another operator is using the same state.
3. Inspect the lock information.
4. Remove a stale lock only after confirming that no active operation owns it.
5. Retry the Terraform operation.

Do not delete the state object to resolve a lock error.

### Stale lock left by an interrupted run

With `use_lockfile`, the lock is a separate object stored next to the state object, with the suffix `.tflock`. If a run is interrupted (terminal closed, network lost, Ctrl+C during apply), the lock object can remain, and the next command fails with a lock error that prints a lock ID.

1. Confirm that no Terraform process is still running.
2. Copy the lock ID from the error output.
3. Run `terraform force-unlock <LOCK_ID>` and confirm the prompt.
4. Run `terraform plan -var-file="dev.tfvars"` and confirm that the state is consistent before applying anything.

## 3. EC2 Launch Failure — KMS Permissions

### Symptoms

Auto Scaling reports EC2 launch failures involving:

`Client.InvalidKMSKey.InvalidState`

### Investigation

Check:

- KMS key state.
- KMS key policy.
- EBS encryption configuration.
- Auto Scaling service-linked role permissions.
- EC2 instance launch events.
- Auto Scaling activity history.

### Resolution approach

Verify that the KMS key is enabled and that the required AWS service permissions are present.

For this project, the KMS key policy was updated with permissions for the Auto Scaling service-linked role, including encryption operations and the required grant permissions.

After policy changes, inspect Auto Scaling activity history and verify whether new instances launch successfully.

Do not assume that every EC2 launch failure is caused by KMS.

## 4. Auto Scaling Group — Instances Not Reaching InService

### Symptoms

The Auto Scaling Group does not reach its desired healthy capacity.

### Investigation

Inspect the ASG:

```powershell
aws autoscaling describe-auto-scaling-groups `
  --auto-scaling-group-names terraform-production-dev-app-asg `
  --output json
```

Inspect scaling activities:

```powershell
aws autoscaling describe-scaling-activities `
  --auto-scaling-group-name terraform-production-dev-app-asg `
  --max-records 20 `
  --output table
```

Inspect EC2 instance states and state reasons:

```powershell
aws ec2 describe-instances `
  --filters "Name=tag:aws:autoscaling:groupName,Values=terraform-production-dev-app-asg" `
  --query "Reservations[].Instances[].{Id:InstanceId,State:State.Name,Reason:StateReason.Message,AZ:Placement.AvailabilityZone}" `
  --output table
```

### Common areas to inspect

- Launch Template AMI ID and version.
- Instance type availability.
- IAM instance profile.
- KMS key permissions.
- Private subnet IP capacity.
- Security group rules.
- Availability Zone capacity.
- VPC endpoint connectivity.

## 5. ALB Target Health Problems

### Symptoms

An EC2 instance is running but its target group health is `unhealthy` or `initial`.

### Investigation

Inspect target health:

```powershell
aws elbv2 describe-target-health `
  --target-group-arn <TARGET_GROUP_ARN> `
  --output table
```

Review:

- Target health reason.
- Health-check path.
- Health-check port.
- Security group ingress.
- Application service status.
- Application response code.

The configured application health-check path is `/`, using HTTP port 80 and matcher `200-399`.

### Resolution approach

Confirm that Apache is running and serving the expected health-check response.

Verify that the ALB security group can reach the application instances on port 80.

Do not treat an EC2 instance being `running` as proof that it is healthy behind the ALB.

## 6. Systems Manager Connectivity

### Symptoms

An EC2 instance does not appear as an online managed node in Systems Manager.

### Investigation

Check:

- SSM Agent installation and service status.
- EC2 instance profile.
- `AmazonSSMManagedInstanceCore` permissions.
- Interface endpoints for `ssm`, `ssmmessages`, and `ec2messages`.
- Private DNS configuration.
- Endpoint security group rules.
- DNS resolution and network connectivity.

Systems Manager Run Command reached the instances through the `ssm`, `ssmmessages` and `ec2messages` interface endpoints with no NAT Gateway, and the instances showed as Online (confirmed 1 Dec 2026).

An interactive Session Manager session has not been tested yet. Test it independently before it is reported as verified.

## 7. Secrets Manager Access

### Symptoms

The application or EC2 instance cannot retrieve its configured secret.

### Investigation

Check:

- Secret name and ARN.
- Instance IAM role permissions.
- Secrets Manager interface endpoint.
- Endpoint security group.
- Region configuration.
- KMS permissions if the secret uses a customer-managed key.

The configured secret metadata is:

`terraform-production/dev/app`

Do not expose secret values in terminal logs, documentation, screenshots, or Git commits.

Successful secret creation does not prove successful runtime retrieval.

Runtime retrieval was confirmed on 1 Dec 2026: an instance read the application secret (a throwaway value) through the Secrets Manager interface endpoint, and the instance role was denied access to the RDS master secret.

## 8. Packer AMI Issues

### Symptoms

Packer fails to build an AMI or Terraform cannot launch instances from the generated image.

### Investigation

Check:

- Packer template syntax.
- AWS credentials and region.
- Source AMI availability.
- Builder subnet and security group.
- Temporary instance connectivity.
- Provisioning script execution.
- AMI creation status.
- Snapshot encryption and KMS permissions.

Validate the template before building:

```powershell
packer validate .\packer\app.pkr.hcl
```

After a successful build, record the generated AMI ID and verify its availability in the target region.

Ensure that Terraform uses the intended AMI ID.

## 9. Terraform Plan Shows Unexpected Changes

### Symptoms

Terraform proposes unexpected resource updates, replacements, or destruction.

### Investigation

Run:

```powershell
terraform plan -var-file="dev.tfvars"
```

Review:

- Resource addresses.
- Before and after values.
- Replacement indicators.
- Provider configuration.
- Variable values.
- Remote state consistency.
- Changes made outside Terraform.

Do not apply an unexpected destructive plan.

If infrastructure was changed manually, investigate drift before deciding whether to update configuration or import/reconcile resources.

## 10. RDS Apply Fails with FreeTierRestrictionError

### Symptoms

`terraform apply` creates most of the stack and then fails on the RDS instance with `FreeTierRestrictionError`, because the requested backup retention period is not allowed.

### Cause (confirmed 1 Dec 2026)

The account was on the AWS Free plan, which rejected the default 7-day backup retention. A retention of 1 day was accepted.

### Resolution

1. Set `db_backup_retention_period = 1` in the gitignored `dev.tfvars`.
2. Run `terraform plan -var-file="dev.tfvars"` and confirm that only the missing resources are proposed.
3. Run `terraform apply -var-file="dev.tfvars"`.

A failed apply does not roll back. Terraform keeps the resources it already created in state. On 1 Dec 2026 the first apply created 61 of 65 resources before the failure, and the second apply created the remaining 4 (the RDS instance took 14m40s).

Raise the retention period again only on an account that accepts it.

## 11. Secrets Manager Name Already Scheduled for Deletion

### Symptoms

After `terraform destroy`, a new `terraform apply` fails while creating the secret `terraform-production/dev/app`, because a secret with that name is already scheduled for deletion. This was encountered during the 1-2 Dec 2026 run.

### Cause

Secrets Manager keeps a deleted secret during its recovery window, and the name cannot be reused until the window ends.

### Resolution

If the old secret holds only a throwaway value, delete it permanently:

```powershell
aws secretsmanager delete-secret `
  --secret-id terraform-production/dev/app `
  --force-delete-without-recovery `
  --profile terraform-sandbox `
  --region ap-south-1
```

This cannot be undone. Never use it for a secret that holds a real value. Otherwise wait for the recovery window to end, or restore the secret with `aws secretsmanager restore-secret` and import it into state.

## 12. Destroy Blocked by RDS Deletion Protection or Final Snapshot Name

### Deletion protection

**Symptom:** `terraform destroy` fails on the RDS instance because deletion protection is enabled.

**Cause:** `db_deletion_protection` defaults to `true`.

**Resolution:**

1. Set `db_deletion_protection = false` in `dev.tfvars` and apply that change.
2. Confirm that it took effect:

```powershell
aws rds describe-db-instances `
  --db-instance-identifier <DB_INSTANCE_ID> `
  --query "DBInstances[0].DeletionProtection" `
  --profile terraform-sandbox `
  --region ap-south-1
```

3. If it still reports `true`, check `db_apply_immediately` (default `false`), then retry.
4. Run `terraform destroy -var-file="dev.tfvars"`.

### Final snapshot name already exists

**Symptom:** destroy fails because the final snapshot identifier is already in use.

**Cause:** `db_final_snapshot_identifier` defaults to `infra2agent-dev-postgres-final-001`. A snapshot with that name from an earlier teardown still exists, and snapshot identifiers must be unique.

**Resolution:** either set `db_final_snapshot_identifier` to a new value (for example `-002`), or delete the old snapshot after confirming its data is no longer needed:

```powershell
aws rds delete-db-snapshot `
  --db-snapshot-identifier infra2agent-dev-postgres-final-001 `
  --profile terraform-sandbox `
  --region ap-south-1
```

## 13. General Diagnostic Sequence

When an infrastructure issue occurs:

1. Identify the affected resource.
2. Capture the exact error message.
3. Inspect Terraform state and plan where relevant.
4. Check AWS service events and activity history.
5. Verify IAM and KMS permissions.
6. Inspect network paths and security groups.
7. Confirm application-level health.
8. Apply the smallest justified correction.
9. Re-run the relevant validation.
10. Record the root cause and resolution.

## 14. Evidence and Reporting

For every resolved issue, record:

- Date and time.
- Affected AWS resource.
- Exact error or symptom.
- Root cause, if confirmed.
- Corrective action.
- Validation performed.
- Final outcome.

Clearly distinguish a confirmed root cause from a suspected cause.

## 15. Project-Specific Pending Validation

The following checks must not be marked complete until evidence is collected:

- Interactive Session Manager session (Run Command was confirmed on 1 Dec 2026).
- Controlled ASG instance replacement at capacity 2 (the capacity-1 test of 29 Oct 2026 is recorded in `docs/self-healing-test.md`).
- Application availability after instance replacement at capacity 2.

Confirmed on 1 Dec 2026: Run Command through the interface endpoints without a NAT Gateway, and runtime retrieval of the application secret.

A deployed configuration is not equivalent to a successfully tested runtime capability.
