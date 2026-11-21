# Self-Healing Test — EC2 Auto Scaling

## 1. Objective

Validate that the EC2 Auto Scaling Group can detect an unhealthy or terminated application instance and launch a replacement while maintaining the desired capacity.

## 2. Current Auto Scaling Configuration

| Setting | Value |
|---|---|
| Auto Scaling Group | `terraform-production-dev-app-asg` |
| Minimum capacity | 2 |
| Desired capacity | 2 |
| Maximum capacity | 3 |
| Health check type | ELB |
| Health check grace period | 180 seconds |
| Availability Zones | `ap-south-1a`, `ap-south-1b` |
| Target group | Application target group |

## 3. Baseline Validation

The following baseline checks have been completed:

- Two EC2 instances were running.
- Both instances were `InService` and `Healthy` in the ASG.
- Both target group registrations were healthy.
- The ALB returned HTTP `200 OK`.
- The application returned:

`Infra2Agent application is healthy`

These checks establish the deployed baseline. They do not independently prove automatic instance replacement.

## 4. Controlled Replacement Test

**Status: Pending execution**

Perform this test only when it is safe to interrupt one application instance.

### Step 1 — Record current ASG capacity

```powershell
aws autoscaling describe-auto-scaling-groups `
  --auto-scaling-group-names terraform-production-dev-app-asg `
  --query "AutoScalingGroups[0].{Min:MinSize,Desired:DesiredCapacity,Max:MaxSize,Instances:Instances[*].{Id:InstanceId,Health:HealthStatus,Lifecycle:LifecycleState}}" `
  --output json
```

### Step 2 — Record target group health

```powershell
aws elbv2 describe-target-health `
  --target-group-arn <TARGET_GROUP_ARN> `
  --output table
```

Obtain the target group ARN from the AWS console or Terraform outputs/state.

### Step 3 — Select one application instance

Identify one instance currently registered with the ASG.

Confirm that the other instance is healthy and serving traffic before continuing.

### Step 4 — Terminate the selected instance

Only after confirming the instance ID and impact, execute:

```powershell
aws ec2 terminate-instances --instance-ids <INSTANCE_ID>
```

Do not change the ASG desired capacity.

### Step 5 — Observe Auto Scaling activity

```powershell
aws autoscaling describe-scaling-activities `
  --auto-scaling-group-name terraform-production-dev-app-asg `
  --max-records 15 `
  --output table
```

Look for the termination detection, replacement launch, and successful instance lifecycle events.

### Step 6 — Verify replacement capacity

Repeat the ASG inspection command.

Confirm:

- Desired capacity remains 2.
- Two instances return to `InService`.
- Both instances report healthy ASG health status.
- Instances are distributed across the intended Availability Zones.

### Step 7 — Verify ALB target health

Repeat the target health inspection.

Confirm both targets reach `healthy`.

### Step 8 — Test application availability

```powershell
$ALB_DNS = "terraform-production-dev-alb-1718137406.ap-south-1.elb.amazonaws.com"

Invoke-WebRequest -Uri "http://$ALB_DNS/" -UseBasicParsing
```

Expected application response:

`Infra2Agent application is healthy`

## 5. Pass Criteria

The test passes only when evidence confirms all of the following:

1. One application instance was deliberately terminated.
2. Auto Scaling detected the capacity reduction.
3. A replacement EC2 instance was launched.
4. The ASG returned to two healthy `InService` instances.
5. Both ALB targets became healthy.
6. The ALB continued serving the application successfully.

Record timestamps, instance IDs, ASG activity messages, target health, and HTTP response.

## 6. Failure Investigation

If replacement fails, inspect:

- Auto Scaling activity history.
- EC2 instance state reason.
- Launch Template AMI and version.
- IAM instance profile and service permissions.
- KMS key state and key policy.
- Subnet IP availability.
- Security group configuration.
- VPC endpoint connectivity.
- ALB target health and application health-check response.

Do not assume an ALB health-check failure and an EC2 launch failure have the same root cause.

## 7. Test Results

| Validation | Status |
|---|---|
| Initial two-instance baseline | Confirmed |
| Both ALB targets healthy | Confirmed |
| ALB HTTP 200 response | Confirmed |
| Deliberate instance termination | Pending |
| Automatic replacement | Pending |
| Recovery to two healthy instances | Pending |
| Application availability after replacement | Pending |

## 8. Conclusion

The deployed infrastructure has a two-instance Auto Scaling baseline and verified ALB application health.

Automatic instance replacement is an intended capability of the architecture, but it must not be reported as tested until the controlled replacement procedure has been executed and its evidence recorded.
