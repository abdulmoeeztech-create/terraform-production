# Self-Healing Test — EC2 Auto Scaling

> **Status (2 Dec 2026):** The environment is currently destroyed. It was last deployed and tested on 1-2 Dec 2026 (results in the README). The replacement test in this runbook (Test 2, capacity 2) has not been run. An earlier replacement test at capacity 1 passed on 29 Oct 2026; see section 9.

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

The following baseline checks were recorded after the 22 Nov 2026 deployment. On 1 Dec 2026 both ALB targets were healthy again and the ALB returned HTTP `200 OK`:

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
$ALB_DNS = aws elbv2 describe-load-balancers --names terraform-production-dev-alb --query "LoadBalancers[0].DNSName" --output text --profile terraform-sandbox --region ap-south-1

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
| Initial two-instance baseline | Confirmed (1 Dec 2026) |
| Both ALB targets healthy | Confirmed (1 Dec 2026) |
| ALB HTTP 200 response | Confirmed (1 Dec 2026) |
| Deliberate instance termination | Pending |
| Automatic replacement | Pending |
| Recovery to two healthy instances | Pending |
| Application availability after replacement | Pending |

## 8. Conclusion

When deployed (1-2 Dec 2026), the infrastructure had a two-instance Auto Scaling baseline and verified ALB application health. It is currently destroyed.

Automatic instance replacement was tested once, at capacity 1 (section 9). It has not been tested in the current two-instance configuration and must not be reported as tested there until the controlled replacement procedure above has been executed and its evidence recorded.

## 9. Earlier Result - Test 1 (29 Oct 2026, capacity 1)

The first deployment ran with minimum, desired and maximum capacity all set to 1. One instance was terminated through the Auto Scaling API without decrementing desired capacity.

| Check | Result |
|---|---|
| ASG desired capacity | 1 |
| Replacement instance ID | `i-088c9f2dcfd31ade4` |
| Replacement lifecycle | `InService` |
| Replacement health status | `Healthy` |
| ALB response | HTTP 200 |
| Application response body | `Infra2Agent application is healthy` |
| Original instance removed from ASG | Confirmed |

**Outcome: passed.** The ASG restored its desired capacity and the application kept responding through the ALB. This validates that one scenario only. It does not prove zero downtime, multi-instance high availability, or recovery from every failure.

Evidence: [ASG](../screenshots/asg-healthy.png), [target group](../screenshots/target-group-healthy.png) and [ALB response](../screenshots/alb-http-200.png), all captured on 29 Oct 2026.
