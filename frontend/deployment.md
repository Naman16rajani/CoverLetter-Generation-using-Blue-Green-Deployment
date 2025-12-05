# Blue-Green Deployment Guide: Next.js Frontend on AWS ECS Fargate + CodeDeploy

This guide deploys the `frontend/` Next.js 14 app (with Supabase auth, LaTeX compilation) using **AWS ECS Fargate** and **CodeDeploy blue-green strategy**. Enables zero-downtime deploys, automated rollbacks on failures/alarms.

**Estimated time**: 60-90 mins  
**Cost**: ~$0.50/hour (Fargate + ALB; clean up after testing)  
**Region**: `us-east-1` (change as needed)

## Prerequisites

- AWS CLI v2 (`aws --version`)
- Docker installed
- AWS account with admin perms (or IAM roles for ECS/CodeDeploy/ECR/ALB)
- `.env` with: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `NEXT_PUBLIC_BACKEND_URL`, `LATEX_ONLINE_URL` (e.g., `http://latex-service:2700` or external)
- Build & test locally: `docker-compose build && docker-compose up`

## Environment Setup

```bash
# Set vars (customize!)
export AWS_REGION=us-east-1
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export PROJECT_NAME=coverletter-frontend
RANDOM_SUFFIX=$(openssl rand -hex 4)
export ECR_REPO=&quot;${PROJECT_NAME}-${RANDOM_SUFFIX}&quot;
export ECS_CLUSTER=&quot;${PROJECT_NAME}-cluster-${RANDOM_SUFFIX}&quot;
export ECS_SERVICE=&quot;${PROJECT_NAME}-service-${RANDOM_SUFFIX}&quot;
export ALB_NAME=&quot;${PROJECT_NAME}-alb-${RANDOM_SUFFIX}&quot;
export CD_APP_NAME=&quot;${PROJECT_NAME}-codedeploy-${RANDOM_SUFFIX}&quot;

echo &quot;Project: ${PROJECT_NAME}, ECR: ${ECR_REPO}&quot;
```

## Step 1: Create ECR Repo & Push Docker Image

```bash
# Create ECR repo
aws ecr create-repository --repository-name $ECR_REPO --image-scanning-configuration scanOnPush=true
export ECR_URI=$(aws ecr describe-repositories --repository-names $ECR_REPO --query 'repositories[0].repositoryUri' --output text)

# Auth Docker
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $ECR_URI

# Build & tag (v1.0.0)
cd frontend
docker build --build-arg NEXT_PUBLIC_SUPABASE_URL=$NEXT_PUBLIC_SUPABASE_URL \
             --build-arg NEXT_PUBLIC_SUPABASE_ANON_KEY=$NEXT_PUBLIC_SUPABASE_ANON_KEY \
             --build-arg NEXT_PUBLIC_BACKEND_URL=$NEXT_PUBLIC_BACKEND_URL \
             --build-arg LATEX_ONLINE_URL=$LATEX_ONLINE_URL \
             -t $ECR_URI:1.0.0 .
docker push $ECR_URI:1.0.0
docker tag $ECR_URI:1.0.0 $ECR_URI:latest
docker push $ECR_URI:latest

# For v2.0.0 (future deploys): change code, bump version, rebuild/push
```

**Note**: Add `/app/api/health/route.ts` for ALB health checks:

```ts
// app/api/health/route.ts
export async function GET() {
  return Response.json({
    status: "healthy",
    timestamp: new Date().toISOString(),
  });
}
```

## Step 2: VPC Infra & ALB

```bash
# Default VPC/Subnets
export VPC_ID=$(aws ec2 describe-vpcs --filters &quot;Name=is-default,Values=true&quot; --query 'Vpcs[0].VpcId' --output text)
export SUBNETS=$(aws ec2 describe-subnets --filters &quot;Name=vpc-id,Values=${VPC_ID}&quot; --query 'Subnets[?MapPublicIpOnLaunch==`true`].SubnetId' --output text)
export SUBNET1=$(echo $SUBNETS | cut -d' ' -f1)
export SUBNET2=$(echo $SUBNETS | cut -d' ' -f2)

# ALB SG (HTTP/HTTPS)
export ALB_SG=$(aws ec2 create-security-group --group-name &quot;${ALB_NAME}-sg&quot; --description &quot;ALB SG&quot; --vpc-id $VPC_ID --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $ALB_SG --protocol tcp --port 80 --cidr 0.0.0.0/0
aws ec2 authorize-security-group-ingress --group-id $ALB_SG --protocol tcp --port 443 --cidr 0.0.0.0/0

# ECS Task SG (from ALB, port 3000)
export ECS_SG=$(aws ec2 create-security-group --group-name &quot;${ECS_SERVICE}-sg&quot; --description &quot;ECS SG&quot; --vpc-id $VPC_ID --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $ECS_SG --protocol tcp --port 3000 --source-group $ALB_SG

# ALB
export ALB_ARN=$(aws elbv2 create-load-balancer --name $ALB_NAME --subnets $SUBNET1 $SUBNET2 --security-groups $ALB_SG --scheme internet-facing --type application --query 'LoadBalancers[0].LoadBalancerArn' --output text)
export ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns $ALB_ARN --query 'LoadBalancers[0].DNSName' --output text)
echo &quot;ALB DNS: $ALB_DNS&quot;

# Target Groups (Blue/Green, health: /api/health)
export TG_BLUE=$(aws elbv2 create-target-group --name &quot;${ECS_SERVICE}-blue&quot; --protocol HTTP --port 3000 --vpc-id $VPC_ID --target-type ip --health-check-path /api/health --health-check-interval-seconds 30 --healthy-threshold-count 2 --unhealthy-threshold-count 3 --query 'TargetGroups[0].TargetGroupArn' --output text)
export TG_GREEN=$(aws elbv2 create-target-group --name &quot;${ECS_SERVICE}-green&quot; --protocol HTTP --port 3000 --vpc-id $VPC_ID --target-type ip --health-check-path /api/health --health-check-interval-seconds 30 --healthy-threshold-count 2 --unhealthy-threshold-count 3 --query 'TargetGroups[0].TargetGroupArn' --output text)

# Listener (default to Blue)
export LISTENER_ARN=$(aws elbv2 create-listener --load-balancer-arn $ALB_ARN --protocol HTTP --port 80 --default-actions 'Type=forward,TargetGroupArn='$TG_BLUE --query 'Listeners[0].ListenerArn' --output text)
```

## Step 3: IAM Roles

```bash
# ECS Execution Role
cat &gt; ecs-exec-trust.json &lt;&lt;EOF
{ &quot;Version&quot;: &quot;2012-10-17&quot;, &quot;Statement&quot;: [{ &quot;Effect&quot;: &quot;Allow&quot;, &quot;Principal&quot;: { &quot;Service&quot;: &quot;ecs-tasks.amazonaws.com&quot; }, &quot;Action&quot;: &quot;sts:AssumeRole&quot; }] }
EOF
export ECS_EXEC_ROLE=$(aws iam create-role --role-name &quot;${PROJECT_NAME}-exec-${RANDOM_SUFFIX}&quot; --assume-role-policy-document file://ecs-exec-trust.json --query Role.Arn --output text)
aws iam attach-role-policy --role-name $(aws iam get-role --role-name &quot;${PROJECT_NAME}-exec-${RANDOM_SUFFIX}&quot; --query Role.RoleName --output text) --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy

# ECS Task Role (logs)
export ECS_TASK_ROLE=$(aws iam create-role --role-name &quot;${PROJECT_NAME}-task-${RANDOM_SUFFIX}&quot; --assume-role-policy-document file://ecs-exec-trust.json --query Role.Arn --output text)
cat &gt; ecs-task-policy.json &lt;&lt;EOF
{ &quot;Version&quot;: &quot;2012-10-17&quot;, &quot;Statement&quot;: [{ &quot;Effect&quot;: &quot;Allow&quot;, &quot;Action&quot;: [&quot;logs:CreateLogStream&quot;,&quot;logs:PutLogEvents&quot;], &quot;Resource&quot;: &quot;*&quot; }] }
EOF
aws iam put-role-policy --role-name $(aws iam get-role --role-name &quot;${PROJECT_NAME}-task-${RANDOM_SUFFIX}&quot; --query Role.RoleName --output text) --policy-name LogsPolicy --policy-document file://ecs-task-policy.json

# CodeDeploy Role
cat &gt; codedeploy-trust.json &lt;&lt;EOF
{ &quot;Version&quot;: &quot;2012-10-17&quot;, &quot;Statement&quot;: [{ &quot;Effect&quot;: &quot;Allow&quot;, &quot;Principal&quot;: { &quot;Service&quot;: &quot;codedeploy.amazonaws.com&quot; }, &quot;Action&quot;: &quot;sts:AssumeRole&quot; }] }
EOF
export CD_ROLE=$(aws iam create-role --role-name &quot;${PROJECT_NAME}-codedeploy-${RANDOM_SUFFIX}&quot; --assume-role-policy-document file://codedeploy-trust.json --query Role.Arn --output text)
aws iam attach-role-policy --role-name $(aws iam get-role --role-name &quot;${PROJECT_NAME}-codedeploy-${RANDOM_SUFFIX}&quot; --query Role.RoleName --output text) --policy-arn arn:aws:iam::aws:policy/AWSCodeDeployRoleForECS
```

## Step 4: ECS Cluster & Service (Blue Environment)

```bash
# Cluster
aws ecs create-cluster --cluster-name $ECS_CLUSTER --capacity-providers FARGATE --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1

# Log Group
aws logs create-log-group --log-group-name &quot;/ecs/${ECS_SERVICE}&quot; --retention-in-days 7

# Task Def (v1.0.0 Blue)
cat &gt; task-def.json &lt;&lt;EOF
{
  &quot;family&quot;: &quot;${ECS_SERVICE}&quot;,
  &quot;networkMode&quot;: &quot;awsvpc&quot;,
  &quot;requiresCompatibilities&quot;: [&quot;FARGATE&quot;],
  &quot;cpu&quot;: &quot;512&quot;,
  &quot;memory&quot;: &quot;1024&quot;,
  &quot;executionRoleArn&quot;: &quot;${ECS_EXEC_ROLE}&quot;,
  &quot;taskRoleArn&quot;: &quot;${ECS_TASK_ROLE}&quot;,
  &quot;containerDefinitions&quot;: [{
    &quot;name&quot;: &quot;frontend&quot;,
    &quot;image&quot;: &quot;${ECR_URI}:1.0.0&quot;,
    &quot;portMappings&quot;: [{ &quot;containerPort&quot;: 3000 }],
    &quot;essential&quot;: true,
    &quot;environment&quot;: [
      { &quot;name&quot;: &quot;NEXT_PUBLIC_SUPABASE_URL&quot;, &quot;value&quot;: &quot;$NEXT_PUBLIC_SUPABASE_URL&quot; },
      { &quot;name&quot;: &quot;NEXT_PUBLIC_SUPABASE_ANON_KEY&quot;, &quot;value&quot;: &quot;$NEXT_PUBLIC_SUPABASE_ANON_KEY&quot; },
      { &quot;name&quot;: &quot;NEXT_PUBLIC_BACKEND_URL&quot;, &quot;value&quot;: &quot;$NEXT_PUBLIC_BACKEND_URL&quot; },
      { &quot;name&quot;: &quot;LATEX_ONLINE_URL&quot;, &quot;value&quot;: &quot;$LATEX_ONLINE_URL&quot; }
    ],
    &quot;logConfiguration&quot;: { &quot;logDriver&quot;: &quot;awslogs&quot;, &quot;options&quot;: { &quot;awslogs-group&quot;: &quot;/ecs/${ECS_SERVICE}&quot;, &quot;awslogs-region&quot;: &quot;$AWS_REGION&quot;, &quot;awslogs-stream-prefix&quot;: &quot;ecs&quot; } },
    &quot;healthCheck&quot;: { &quot;command&quot;: [&quot;CMD-SHELL&quot;, &quot;curl -f http://localhost:3000/api/health || exit 1&quot;], &quot;interval&quot;: 30, &quot;timeout&quot;: 5, &quot;retries&quot;: 3 }
  }]
}
EOF
aws ecs register-task-definition --cli-input-json file://task-def.json

# Service (attach Blue TG, 2 tasks)
aws ecs create-service --cluster $ECS_CLUSTER --service-name $ECS_SERVICE --task-definition ${ECS_SERVICE}:1 \
  --desired-count 2 --launch-type FARGATE \
  --network-configuration &quot;awsvpcConfiguration={subnets=[${SUBNET1},${SUBNET2}],securityGroups=[${ECS_SG}],assignPublicIp=ENABLED}&quot; \
  --load-balancers targetGroupArn=$TG_BLUE,containerName=frontend,containerPort=3000 \
  --deployment-configuration &quot;maximumPercent=200,minimumHealthyPercent=50&quot;

echo &quot;✅ Blue environment live at $ALB_DNS&quot;
```

## Step 5: CodeDeploy Blue-Green

```bash
# App & Deployment Group
aws deploy create-application --application-name $CD_APP_NAME --compute-platform ECS

aws deploy create-deployment-group \
  --application-name $CD_APP_NAME \
  --deployment-group-name &quot;${ECS_SERVICE}-bluegreen&quot; \
  --service-role-arn $CD_ROLE \
  --auto-rollback-configuration enabled=true,events=DEPLOYMENT_FAILURE,DEPLOYMENT_STOP_ON_ALARM \
  --blue-green-deployment-configuration '{ &quot;deploymentReadyOption&quot;: { &quot;actionOnTimeout&quot;: &quot;CONTINUE_DEPLOYMENT&quot; }, &quot;terminateBlueInstancesOnDeploymentSuccess&quot;: { &quot;action&quot;: &quot;TERMINATE&quot;, &quot;terminationWaitTimeInMinutes&quot;: 5 }, &quot;greenFleetProvisioningOption&quot;: { &quot;action&quot;: &quot;COPY_AUTO_SCALING_GROUP&quot; } }' \
  --ecs-services clusterName=$ECS_CLUSTER,serviceName=$ECS_SERVICE \
  --load-balancer-info targetGroupPairInfoList='[{ &quot;targetGroup&quot;: { &quot;name&quot;: &quot;'$(basename $TG_BLUE)'&quot; }, &quot;prodTrafficRoute&quot;: { &quot;listenerArns&quot;: [&quot;$LISTENER_ARN&quot;] }, &quot;testTrafficRoute&quot;: { &quot;listenerArns&quot;: [] } }, { &quot;targetGroup&quot;: { &quot;name&quot;: &quot;'$(basename $TG_GREEN)'&quot; }, &quot;prodTrafficRoute&quot;: { &quot;listenerArns&quot;: [] }, &quot;testTrafficRoute&quot;: { &quot;listenerArns&quot;: [] } }]'
```

## Step 6: CloudWatch Alarms (Rollback Triggers)

```bash
export SNS_TOPIC=$(aws sns create-topic --name &quot;${PROJECT_NAME}-alarms-${RANDOM_SUFFIX}&quot; --query TopicArn --output text)

# 5XX Errors (Green TG)
aws cloudwatch put-metric-alarm --alarm-name &quot;${ECS_SERVICE}-5xx-green&quot; \
  --metric-name HTTPCode_Target_5XX_Count --namespace AWS/ApplicationELB --statistic Sum --period 60 --threshold 10 --comparison-operator GreaterThanThreshold --evaluation-periods 3 \
  --dimensions Name=TargetGroup,Value=$(basename $TG_GREEN) Name=LoadBalancer,Value=$(basename $ALB_ARN) \
  --alarm-actions $SNS_TOPIC

# High Latency
aws cloudwatch put-metric-alarm --alarm-name &quot;${ECS_SERVICE}-latency-green&quot; \
  --metric-name TargetResponseTime --namespace AWS/ApplicationELB --statistic Average --period 60 --threshold 2 --comparison-operator GreaterThanThreshold --evaluation-periods 5 \
  --dimensions Name=TargetGroup,Value=$(basename $TG_GREEN) Name=LoadBalancer,Value=$(basename $ALB_ARN) \
  --alarm-actions $SNS_TOPIC
```

## Deploy New Version (e.g., v2.0.0)

1. Update code, build/push `$ECR_URI:2.0.0`
2. Create `appspec.yaml`:

```yaml
version: 0.0
Resources:
  - TargetService:
      Type: AWS::ECS::Service
      Properties:
        TaskDefinition: &quot;${ECS_SERVICE}:2&quot;
        LoadBalancerInfo:
          ContainerName: &quot;frontend&quot;
          ContainerPort: 3000
Hooks:
  - BeforeInstall: &quot;AWS::CodeDeploy::Lambda&quot;  # Optional hooks
```

3. `aws deploy create-deployment --app $CD_APP_NAME --deployment-group ${ECS_SERVICE}-bluegreen --revision file://appspec.yaml`

**Monitor**: AWS Console > CodeDeploy > Deployments  
**Rollback**: Automatic on alarms/failure; manual via `aws deploy stop-deployment`

## Cleanup

```bash
aws ecs delete-service --cluster $ECS_CLUSTER --service $ECS_SERVICE --force
aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN
aws ecr delete-repository --repository-name $ECR_REPO --force
# Delete roles, SGs, alarms, etc.
```

Test: `curl $ALB_DNS` → Healthy frontend!
