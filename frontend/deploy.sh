#!/bin/bash

# =============================================================================
# Blue-Green Deployment Script for Next.js Frontend on AWS ECS Fargate
# =============================================================================
# 
# This script deploys the Next.js frontend application using AWS ECS Fargate
# with CodeDeploy blue-green deployment strategy for zero-downtime deployments.
#
# Features:
# - Builds and pushes Docker image to ECR
# - Creates VPC infrastructure with ALB and two target groups (blue/green)
# - Sets up ECS Fargate cluster and service
# - Configures CodeDeploy for automated blue-green deployments
# - Creates CloudWatch alarms for automated rollback
#
# Prerequisites:
# - AWS CLI v2 installed and configured
# - Docker installed and running
# - .env file with: NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY,
#   NEXT_PUBLIC_BACKEND_URL, LATEX_ONLINE_URL
# =============================================================================

set -euo pipefail

# =============================================================================
# CONFIGURATION
# =============================================================================

# Get the directory where this script is located (frontend folder)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${SCRIPT_DIR}/deploy.log"
ERROR_LOG="${SCRIPT_DIR}/deploy-errors.log"

# Next.js app configuration - port 3000 is the default Next.js port
FRONTEND_PORT=3000
HEALTH_CHECK_PATH="/api/health"

# =============================================================================
# COLOR CODES FOR TERMINAL OUTPUT
# =============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# =============================================================================
# LOGGING FUNCTIONS
# =============================================================================

# Log success messages in green
log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $*" | tee -a "$LOG_FILE"
}

# Log warning messages in yellow
warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING:${NC} $*" | tee -a "$LOG_FILE"
}

# Log error messages in red and write to error log
error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR:${NC} $*" | tee -a "$ERROR_LOG"
}

# Log info messages in blue
info() {
    echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] INFO:${NC} $*" | tee -a "$LOG_FILE"
}

# =============================================================================
# DOCKER PUSH WITH RETRY
# Handles network failures by retrying with exponential backoff
# =============================================================================
push_with_retry() {
    local image="$1"
    local max_retries=5
    local retry_count=0
    local wait_time=5
    
    while [[ $retry_count -lt $max_retries ]]; do
        log "   Pushing $image (attempt $((retry_count + 1))/$max_retries)..."
        
        if docker push "$image" 2>&1; then
            log "   ✅ Successfully pushed $image"
            return 0
        fi
        
        ((retry_count++))
        
        if [[ $retry_count -lt $max_retries ]]; then
            warn "   Push failed. Retrying in ${wait_time}s..."
            sleep $wait_time
            # Exponential backoff: 5s, 10s, 20s, 40s
            wait_time=$((wait_time * 2))
            
            # Re-authenticate before retry (ECR tokens can expire)
            log "   Re-authenticating with ECR..."
            local ECR_REGISTRY="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
            aws ecr get-login-password --region $AWS_REGION | \
                docker login --username AWS --password-stdin $ECR_REGISTRY
        fi
    done
    
    error "Failed to push $image after $max_retries attempts"
    return 1
}

# =============================================================================
# ERROR HANDLING
# =============================================================================

# Cleanup function called when script fails
cleanup_on_error() {
    error "Deployment failed. Check logs: $ERROR_LOG"
    error "You may need to manually clean up partially created resources."
    exit 1
}

# Trap ERR signal to run cleanup on any error
trap cleanup_on_error ERR

# =============================================================================
# HELP FUNCTION
# =============================================================================

show_help() {
    cat << EOF
Next.js Frontend Blue-Green Deployment Script

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -h, --help              Show this help message
    -r, --region REGION     AWS region (default: from AWS CLI config or us-east-1)
    -p, --project PROJECT   Project name prefix (default: coverletter-frontend)
    -s, --skip-build        Skip Docker image build (use existing images)
    -v, --verbose           Enable verbose logging
    -d, --dry-run           Show what would be deployed without executing
    -e, --env-file FILE     Path to .env file (default: .env in script directory)
    --step N                Start from step N (1-6), resumes from saved config

STEPS:
    1. Create ECR repository and build Docker image
    2. Create VPC infrastructure and ALB
    3. Create IAM roles
    4. Set up ECS cluster and service
    5. Configure CodeDeploy for blue-green
    6. Create CloudWatch alarms

EXAMPLES:
    $0                                  # Deploy with default settings
    $0 -r us-west-2 -p my-frontend     # Deploy to specific region
    $0 --skip-build                     # Deploy without rebuilding Docker image
    $0 --dry-run                        # Preview deployment without executing
    $0 --step=4                         # Resume from step 4 (ECS setup)

PREREQUISITES:
    - AWS CLI v2 installed and configured
    - Docker installed and running
    - .env file with required environment variables
    - IAM permissions for ECS, ALB, CodeDeploy, ECR, IAM, CloudWatch

EOF
}

# =============================================================================
# DEFAULT VALUES
# =============================================================================
AWS_REGION=""
PROJECT_NAME=""
SKIP_BUILD=false
VERBOSE=false
DRY_RUN=false
ENV_FILE="${SCRIPT_DIR}/.env"
START_STEP=1

# =============================================================================
# PARSE COMMAND LINE ARGUMENTS
# =============================================================================
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            exit 0
            ;;
        -r|--region)
            AWS_REGION="$2"
            shift 2
            ;;
        -p|--project)
            PROJECT_NAME="$2"
            shift 2
            ;;
        -s|--skip-build)
            SKIP_BUILD=true
            shift
            ;;
        -v|--verbose)
            VERBOSE=true
            shift
            ;;
        -d|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -e|--env-file)
            ENV_FILE="$2"
            shift 2
            ;;
        --step=*)
            START_STEP="${1#*=}"
            shift
            ;;
        --step)
            START_STEP="$2"
            shift 2
            ;;
        *)
            error "Unknown option: $1"
            show_help
            exit 1
            ;;
    esac
done

# Validate START_STEP
if ! [[ "$START_STEP" =~ ^[1-6]$ ]]; then
    error "Invalid step: $START_STEP. Must be between 1 and 6."
    exit 1
fi

# =============================================================================
# INITIALIZE LOGGING
# =============================================================================
mkdir -p "$(dirname "$LOG_FILE")"
echo "=== Deployment started at $(date) ===" > "$LOG_FILE"
echo "=== Error log for deployment started at $(date) ===" > "$ERROR_LOG"

log "Starting Next.js Frontend Blue-Green Deployment..."

# =============================================================================
# LOAD SAVED DEPLOYMENT CONFIG (for resuming from a step)
# =============================================================================
load_deployment_config() {
    local config_file="${SCRIPT_DIR}/.deployment-config"
    
    if [[ -f "$config_file" ]]; then
        log "   Loading saved deployment configuration..."
        set -a
        source "$config_file"
        set +a
        log "   ✅ Loaded config: PROJECT_NAME=$PROJECT_NAME"
        return 0
    else
        return 1
    fi
}

# =============================================================================
# LOAD ENVIRONMENT VARIABLES FROM .env FILE
# Reads the .env file and exports all variables for use in Docker build args
# =============================================================================
load_env_file() {
    log "Loading environment variables from .env file..."
    
    if [[ -f "$ENV_FILE" ]]; then
        # Source the .env file to load variables into current shell
        set -a  # Automatically export all variables
        source "$ENV_FILE"
        set +a
        log "✅ Loaded environment variables from $ENV_FILE"
    else
        warn "No .env file found at $ENV_FILE"
        warn "Make sure to set environment variables manually or create .env file"
    fi
    
    # Validate required environment variables for Next.js app
    # These are needed for Supabase auth and backend API calls
    local required_vars=("NEXT_PUBLIC_SUPABASE_URL" "NEXT_PUBLIC_SUPABASE_ANON_KEY" "NEXT_PUBLIC_BACKEND_URL" "LATEX_ONLINE_URL" "APP_VERSION")
    for var in "${required_vars[@]}"; do
        if [[ -z "${!var:-}" ]]; then
            warn "Required environment variable $var is not set"
        fi
    done
}

# =============================================================================
# PREREQUISITES CHECK
# Verifies all required tools and configurations are in place before deployment
# =============================================================================
check_prerequisites() {
    log "Checking prerequisites..."
    
    # Check if AWS CLI is installed
    if ! command -v aws &> /dev/null; then
        error "AWS CLI is not installed. Please install AWS CLI v2."
        exit 1
    fi
    
    # Check AWS CLI version - v2 is recommended for best compatibility
    local aws_version
    aws_version=$(aws --version 2>&1 | cut -d/ -f2 | cut -d' ' -f1)
    if [[ ! "$aws_version" =~ ^2\. ]]; then
        warn "AWS CLI v1 detected. AWS CLI v2 is recommended for best compatibility."
    fi
    
    # Check if Docker is installed
    if ! command -v docker &> /dev/null; then
        error "Docker is not installed. Please install Docker."
        exit 1
    fi
    
    # Check if Docker daemon is running
    if ! docker info &> /dev/null; then
        error "Docker daemon is not running. Please start Docker."
        exit 1
    fi
    
    # Check if AWS credentials are configured
    if ! aws sts get-caller-identity &> /dev/null; then
        error "AWS credentials not configured. Run 'aws configure' first."
        exit 1
    fi
    
    # Check if jq is installed - needed for JSON parsing in AWS CLI responses
    if ! command -v jq &> /dev/null; then
        error "jq is not installed. Please install jq for JSON processing."
        exit 1
    fi
    
    # Verify Dockerfile exists in the frontend directory
    if [[ ! -f "${SCRIPT_DIR}/Dockerfile" ]]; then
        error "Dockerfile not found in ${SCRIPT_DIR}"
        exit 1
    fi
    
    # Verify package.json exists - confirms this is a Next.js project
    if [[ ! -f "${SCRIPT_DIR}/package.json" ]]; then
        error "package.json not found. Make sure you're in the frontend directory."
        exit 1
    fi
    
    # Verify health check endpoint exists for ALB health checks
    if [[ ! -f "${SCRIPT_DIR}/app/api/health/route.ts" ]]; then
        warn "Health check endpoint not found at app/api/health/route.ts"
        warn "ALB health checks may fail without this endpoint"
    fi
    
    log "✅ Prerequisites check passed"
}

# =============================================================================
# SETUP ENVIRONMENT VARIABLES
# Configures all AWS resource names with unique suffixes to avoid conflicts
# =============================================================================
setup_environment() {
    log "Setting up environment variables..."
    
    # Set AWS region - priority: CLI arg > AWS config > default us-east-1
    if [[ -z "$AWS_REGION" ]]; then
        AWS_REGION=$(aws configure get region)
        if [[ -z "$AWS_REGION" ]]; then
            AWS_REGION="us-east-1"
            warn "No region specified, using default: $AWS_REGION"
        fi
    fi
    export AWS_REGION
    
    # Get AWS account ID - needed for constructing resource ARNs
    export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
    
    # Generate unique project suffix to avoid resource naming conflicts
    # Uses random hex string for uniqueness across deployments
    if [[ -z "$PROJECT_NAME" ]]; then
        local random_suffix
        random_suffix=$(openssl rand -hex 4 2>/dev/null || echo "$(date +%s | tail -c 8)")
        PROJECT_NAME="coverletter-frontend-${random_suffix}"
    fi
    
    # Export all resource names with unique suffixes
    # These names are used throughout the script for AWS resources
    export PROJECT_NAME
    export ECR_REPOSITORY="coverletter-frontend-${PROJECT_NAME##*-}"      # ECR repo for Docker images
    export ECS_CLUSTER_NAME="frontend-cluster-${PROJECT_NAME##*-}"        # ECS Fargate cluster
    export ECS_SERVICE_NAME="frontend-service-${PROJECT_NAME##*-}"        # ECS service running tasks
    export ALB_NAME="frontend-alb-${PROJECT_NAME##*-}"                    # Application Load Balancer
    export CD_APP_NAME="frontend-codedeploy-${PROJECT_NAME##*-}"          # CodeDeploy application
    export ECS_TASK_ROLE="FrontendTaskRole-${PROJECT_NAME##*-}"           # IAM role for running tasks
    export ECS_EXECUTION_ROLE="FrontendExecRole-${PROJECT_NAME##*-}"      # IAM role for ECS agent
    export CODEDEPLOY_ROLE="FrontendCDRole-${PROJECT_NAME##*-}"           # IAM role for CodeDeploy
    
    # Save configuration to file for later reference and cleanup scripts
    cat > "${SCRIPT_DIR}/.deployment-config" << EOF
# Deployment Configuration - Generated at $(date)
# Use this file to reference deployed resources or for cleanup
AWS_REGION=$AWS_REGION
AWS_ACCOUNT_ID=$AWS_ACCOUNT_ID
PROJECT_NAME=$PROJECT_NAME
ECR_REPOSITORY=$ECR_REPOSITORY
ECS_CLUSTER_NAME=$ECS_CLUSTER_NAME
ECS_SERVICE_NAME=$ECS_SERVICE_NAME
ALB_NAME=$ALB_NAME
CD_APP_NAME=$CD_APP_NAME
ECS_TASK_ROLE=$ECS_TASK_ROLE
ECS_EXECUTION_ROLE=$ECS_EXECUTION_ROLE
CODEDEPLOY_ROLE=$CODEDEPLOY_ROLE
FRONTEND_PORT=$FRONTEND_PORT
HEALTH_CHECK_PATH=$HEALTH_CHECK_PATH
EOF
    
    log "✅ Environment configured"
    log "   Project: $PROJECT_NAME"
    log "   Region: $AWS_REGION"
    log "   Account: $AWS_ACCOUNT_ID"
}

# =============================================================================
# STEP 1: CREATE ECR REPOSITORY AND BUILD DOCKER IMAGE
# Creates ECR repo and builds/pushes the Next.js frontend Docker image
# =============================================================================
create_ecr_and_build_frontend() {
    log "STEP 1: Creating ECR repository and building Next.js frontend..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create ECR repository: $ECR_REPOSITORY"
        info "[DRY RUN] Would build and push Docker image with tags: 1.0.0, latest"
        return 0
    fi
    
    # ---------------------------------------------------------------------
    # Create ECR Repository
    # Private container registry to store Docker images
    # Image scanning enabled to detect vulnerabilities
    # ---------------------------------------------------------------------
    log "   Creating ECR repository: $ECR_REPOSITORY"
    aws ecr create-repository \
        --repository-name $ECR_REPOSITORY \
        --image-scanning-configuration scanOnPush=true \
        --tags Key=Name,Value=$ECR_REPOSITORY Key=Project,Value=$PROJECT_NAME \
        2>/dev/null || warn "ECR repository may already exist, continuing..."
    
    # Get the full ECR URI for pushing images
    export ECR_URI=$(aws ecr describe-repositories \
        --repository-names $ECR_REPOSITORY \
        --query 'repositories[0].repositoryUri' --output text)
    
    log "   ECR URI: $ECR_URI"
    
    if [[ "$SKIP_BUILD" == "false" ]]; then
        # -----------------------------------------------------------------
        # Build Next.js Docker Image
        # Uses the existing Dockerfile in the frontend directory
        # Passes environment variables as build args for Next.js build
        # -----------------------------------------------------------------
        log "   Building Next.js Docker image..."
        
        # Authenticate Docker with ECR - required before push
        local ECR_REGISTRY="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
        aws ecr get-login-password --region $AWS_REGION | \
            docker login --username AWS --password-stdin $ECR_REGISTRY
        
        # Build the Docker image with all required build args
        # These environment variables are baked into the Next.js build
        # NOTE: --platform linux/amd64 is required for ECS Fargate compatibility
        # (Apple Silicon Macs build arm64 by default which ECS cannot run)
        cd "$SCRIPT_DIR"
        docker build \
            --platform linux/amd64 \
            --build-arg NEXT_PUBLIC_SUPABASE_URL="${NEXT_PUBLIC_SUPABASE_URL:-}" \
            --build-arg NEXT_PUBLIC_SUPABASE_ANON_KEY="${NEXT_PUBLIC_SUPABASE_ANON_KEY:-}" \
            --build-arg NEXT_PUBLIC_BACKEND_URL="${NEXT_PUBLIC_BACKEND_URL:-}" \
            --build-arg LATEX_ONLINE_URL="${LATEX_ONLINE_URL:-}" \
            --build-arg APP_VERSION="${APP_VERSION:-1.0.0}" \
            -t $ECR_URI:$APP_VERSION \
            -t $ECR_URI:latest \
            .
        
        # Push both tagged images to ECR with retry logic
        log "   Pushing Docker images to ECR..."
        push_with_retry "$ECR_URI:$APP_VERSION"
        push_with_retry "$ECR_URI:latest"
        
        log "   ✅ Docker image built and pushed: $ECR_URI:1.0.0"
    else
        log "   Skipping Docker image build as requested (--skip-build)"
    fi
    
    # Save ECR URI to deployment config
    echo "ECR_URI=$ECR_URI" >> "${SCRIPT_DIR}/.deployment-config"
    
    log "✅ STEP 1 Complete: ECR repository created and frontend image pushed"
}

# =============================================================================
# STEP 2: CREATE VPC INFRASTRUCTURE AND ALB
# Sets up networking: security groups, ALB, and two target groups for blue-green
# =============================================================================
create_vpc_infrastructure() {
    log "STEP 2: Creating VPC infrastructure and Application Load Balancer..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create: ALB security group (ports 80/443)"
        info "[DRY RUN] Would create: ECS security group (port 3000 from ALB)"
        info "[DRY RUN] Would create: Application Load Balancer"
        info "[DRY RUN] Would create: Target groups (frontend-blue, frontend-green)"
        return 0
    fi
    
    # Get the default VPC - using default for simplicity
    # In production, consider using a custom VPC with private subnets
    export DEFAULT_VPC_ID=$(aws ec2 describe-vpcs \
        --filters "Name=is-default,Values=true" \
        --query 'Vpcs[0].VpcId' --output text)
    
    if [[ "$DEFAULT_VPC_ID" == "None" || -z "$DEFAULT_VPC_ID" ]]; then
        error "No default VPC found. Please create a VPC first or specify one."
        exit 1
    fi
    log "   Using VPC: $DEFAULT_VPC_ID"
    
    # Get subnets - ALB requires at least 2 subnets in different AZs
    local subnet_ids
    subnet_ids=$(aws ec2 describe-subnets \
        --filters "Name=vpc-id,Values=${DEFAULT_VPC_ID}" \
        --query 'Subnets[*].SubnetId' --output text)
    
    export SUBNET_ID_1=$(echo $subnet_ids | cut -d' ' -f1)
    export SUBNET_ID_2=$(echo $subnet_ids | cut -d' ' -f2)
    
    if [[ -z "$SUBNET_ID_1" || -z "$SUBNET_ID_2" ]]; then
        error "Need at least 2 subnets for ALB. Found subnets: $subnet_ids"
        exit 1
    fi
    log "   Using subnets: $SUBNET_ID_1, $SUBNET_ID_2"
    
    # ---------------------------------------------------------------------
    # Create Security Group for ALB
    # Allows inbound HTTP (80) and HTTPS (443) from anywhere on internet
    # ---------------------------------------------------------------------
    log "   Creating ALB security group (allows HTTP/HTTPS from internet)..."
    export ALB_SG_ID=$(aws ec2 create-security-group \
        --group-name "${ALB_NAME}-sg" \
        --description "Security group for ALB - allows HTTP/HTTPS traffic from internet" \
        --vpc-id $DEFAULT_VPC_ID \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=${ALB_NAME}-sg},{Key=Project,Value=${PROJECT_NAME}}]" \
        --query 'GroupId' --output text)
    
    # Allow HTTP traffic on port 80 from anywhere
    aws ec2 authorize-security-group-ingress \
        --group-id $ALB_SG_ID \
        --protocol tcp --port 80 --cidr 0.0.0.0/0
    
    # Allow HTTPS traffic on port 443 from anywhere
    aws ec2 authorize-security-group-ingress \
        --group-id $ALB_SG_ID \
        --protocol tcp --port 443 --cidr 0.0.0.0/0
    
    # ---------------------------------------------------------------------
    # Create Security Group for ECS Tasks
    # Only allows traffic from ALB security group on port 3000
    # This ensures tasks are not directly accessible from internet
    # ---------------------------------------------------------------------
    log "   Creating ECS tasks security group (port 3000 from ALB only)..."
    export ECS_SG_ID=$(aws ec2 create-security-group \
        --group-name "${ECS_SERVICE_NAME}-sg" \
        --description "Security group for ECS tasks - only allows traffic from ALB on port 3000" \
        --vpc-id $DEFAULT_VPC_ID \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=${ECS_SERVICE_NAME}-sg},{Key=Project,Value=${PROJECT_NAME}}]" \
        --query 'GroupId' --output text)
    
    # Allow traffic from ALB on Next.js port (3000)
    aws ec2 authorize-security-group-ingress \
        --group-id $ECS_SG_ID \
        --protocol tcp --port $FRONTEND_PORT \
        --source-group $ALB_SG_ID
    
    # ---------------------------------------------------------------------
    # Create Application Load Balancer
    # Internet-facing ALB that routes traffic to ECS tasks
    # Distributes traffic across tasks in multiple AZs
    # ---------------------------------------------------------------------
    log "   Creating Application Load Balancer..."
    export ALB_ARN=$(aws elbv2 create-load-balancer \
        --name $ALB_NAME \
        --subnets $SUBNET_ID_1 $SUBNET_ID_2 \
        --security-groups $ALB_SG_ID \
        --scheme internet-facing \
        --type application \
        --ip-address-type ipv4 \
        --tags Key=Name,Value=$ALB_NAME Key=Project,Value=$PROJECT_NAME \
        --query 'LoadBalancers[0].LoadBalancerArn' --output text)
    
    # Get ALB DNS name - this is the public URL to access the application
    export ALB_DNS=$(aws elbv2 describe-load-balancers \
        --load-balancer-arns $ALB_ARN \
        --query 'LoadBalancers[0].DNSName' --output text)
    
    # ---------------------------------------------------------------------
    # Create Target Groups for Blue-Green Deployment
    # BLUE = current production environment (stable)
    # GREEN = new version being deployed (canary)
    # Health checks hit /api/health endpoint on port 3000
    # ---------------------------------------------------------------------
    log "   Creating BLUE target group (current production)..."
    export TG_BLUE_ARN=$(aws elbv2 create-target-group \
        --name "${ECS_SERVICE_NAME}-blue" \
        --protocol HTTP --port $FRONTEND_PORT \
        --vpc-id $DEFAULT_VPC_ID \
        --target-type ip \
        --health-check-path $HEALTH_CHECK_PATH \
        --health-check-interval-seconds 30 \
        --health-check-timeout-seconds 5 \
        --healthy-threshold-count 2 \
        --unhealthy-threshold-count 3 \
        --tags Key=Name,Value="${ECS_SERVICE_NAME}-blue" Key=Project,Value=$PROJECT_NAME Key=Environment,Value=blue \
        --query 'TargetGroups[0].TargetGroupArn' --output text)
    
    log "   Creating GREEN target group (new deployments)..."
    export TG_GREEN_ARN=$(aws elbv2 create-target-group \
        --name "${ECS_SERVICE_NAME}-green" \
        --protocol HTTP --port $FRONTEND_PORT \
        --vpc-id $DEFAULT_VPC_ID \
        --target-type ip \
        --health-check-path $HEALTH_CHECK_PATH \
        --health-check-interval-seconds 30 \
        --health-check-timeout-seconds 5 \
        --healthy-threshold-count 2 \
        --unhealthy-threshold-count 3 \
        --tags Key=Name,Value="${ECS_SERVICE_NAME}-green" Key=Project,Value=$PROJECT_NAME Key=Environment,Value=green \
        --query 'TargetGroups[0].TargetGroupArn' --output text)
    
    # ---------------------------------------------------------------------
    # Create ALB Listener
    # Listens on port 80 and forwards to Blue target group by default
    # CodeDeploy will manage switching between blue/green during deployments
    # ---------------------------------------------------------------------
    log "   Creating ALB listener (port 80 -> Blue target group)..."
    export LISTENER_ARN=$(aws elbv2 create-listener \
        --load-balancer-arn $ALB_ARN \
        --protocol HTTP --port 80 \
        --default-actions Type=forward,TargetGroupArn=$TG_BLUE_ARN \
        --tags Key=Name,Value="${ALB_NAME}-listener" Key=Project,Value=$PROJECT_NAME \
        --query 'Listeners[0].ListenerArn' --output text)
    
    # Save VPC infrastructure config to deployment config file
    cat >> "${SCRIPT_DIR}/.deployment-config" << EOF
DEFAULT_VPC_ID=$DEFAULT_VPC_ID
SUBNET_ID_1=$SUBNET_ID_1
SUBNET_ID_2=$SUBNET_ID_2
ALB_SG_ID=$ALB_SG_ID
ECS_SG_ID=$ECS_SG_ID
ALB_ARN=$ALB_ARN
ALB_DNS=$ALB_DNS
TG_BLUE_ARN=$TG_BLUE_ARN
TG_GREEN_ARN=$TG_GREEN_ARN
LISTENER_ARN=$LISTENER_ARN
EOF
    
    log "✅ STEP 2 Complete: VPC infrastructure created"
    log "   ALB DNS: http://$ALB_DNS"
}

# =============================================================================
# STEP 3: CREATE IAM ROLES
# Sets up IAM roles for ECS task execution, task runtime, and CodeDeploy
# Following least-privilege principle for security
# =============================================================================
create_iam_roles() {
    log "STEP 3: Creating IAM roles for ECS and CodeDeploy..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create: ECSTaskExecutionRole (for ECR pull, CloudWatch logs)"
        info "[DRY RUN] Would create: ECSTaskRole (for app to access AWS services)"
        info "[DRY RUN] Would create: CodeDeployRole (for blue-green deployments)"
        return 0
    fi
    
    local temp_dir
    temp_dir=$(mktemp -d)
    
    # ---------------------------------------------------------------------
    # Create ECS Task Execution Role
    # This role is used by the ECS agent to:
    # - Pull Docker images from ECR
    # - Write logs to CloudWatch Logs
    # - Retrieve secrets from Secrets Manager (if needed)
    # ---------------------------------------------------------------------
    log "   Creating ECS Task Execution Role (AmazonECSTaskExecutionRolePolicy)..."
    
    # Trust policy allows ECS tasks service to assume this role
    cat > "$temp_dir/ecs-execution-trust-policy.json" << 'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Service": "ecs-tasks.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
EOF
    
    aws iam create-role \
        --role-name $ECS_EXECUTION_ROLE \
        --assume-role-policy-document file://"$temp_dir/ecs-execution-trust-policy.json" \
        --tags Key=Project,Value=$PROJECT_NAME \
        2>/dev/null || warn "ECS Execution Role may already exist, continuing..."
    
    # Attach AWS managed policy - provides ECR pull and CloudWatch logs permissions
    aws iam attach-role-policy \
        --role-name $ECS_EXECUTION_ROLE \
        --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy \
        2>/dev/null || true
    
    # ---------------------------------------------------------------------
    # Create ECS Task Role
    # This role is used by the running container (application) to:
    # - Write custom CloudWatch metrics
    # - Access other AWS services if needed
    # ---------------------------------------------------------------------
    log "   Creating ECS Task Role (for CloudWatch logs)..."
    aws iam create-role \
        --role-name $ECS_TASK_ROLE \
        --assume-role-policy-document file://"$temp_dir/ecs-execution-trust-policy.json" \
        --tags Key=Project,Value=$PROJECT_NAME \
        2>/dev/null || warn "ECS Task Role may already exist, continuing..."
    
    # Custom policy for task to write CloudWatch logs and custom metrics
    cat > "$temp_dir/ecs-task-policy.json" << 'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "cloudwatch:PutMetricData",
        "logs:CreateLogStream",
        "logs:PutLogEvents"
      ],
      "Resource": "*"
    }
  ]
}
EOF
    
    aws iam create-policy \
        --policy-name "ECSTaskPolicy-${PROJECT_NAME##*-}" \
        --policy-document file://"$temp_dir/ecs-task-policy.json" \
        --tags Key=Project,Value=$PROJECT_NAME \
        2>/dev/null || warn "ECS Task Policy may already exist, continuing..."
    
    aws iam attach-role-policy \
        --role-name $ECS_TASK_ROLE \
        --policy-arn "arn:aws:iam::${AWS_ACCOUNT_ID}:policy/ECSTaskPolicy-${PROJECT_NAME##*-}" \
        2>/dev/null || true
    
    # ---------------------------------------------------------------------
    # Create CodeDeploy Service Role
    # This role is used by CodeDeploy to:
    # - Manage ECS service deployments
    # - Update ALB target group routing
    # - Perform blue-green traffic shifting
    # ---------------------------------------------------------------------
    log "   Creating CodeDeploy Service Role (AWSCodeDeployRoleForECS)..."
    
    # Trust policy allows CodeDeploy service to assume this role
    cat > "$temp_dir/codedeploy-trust-policy.json" << 'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Service": "codedeploy.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
EOF
    
    aws iam create-role \
        --role-name $CODEDEPLOY_ROLE \
        --assume-role-policy-document file://"$temp_dir/codedeploy-trust-policy.json" \
        --tags Key=Project,Value=$PROJECT_NAME \
        2>/dev/null || warn "CodeDeploy Role may already exist, continuing..."
    
    # Attach AWS managed policy for CodeDeploy ECS blue-green deployments
    aws iam attach-role-policy \
        --role-name $CODEDEPLOY_ROLE \
        --policy-arn arn:aws:iam::aws:policy/AWSCodeDeployRoleForECS \
        2>/dev/null || true
    
    # Wait for IAM roles to propagate across AWS (eventual consistency)
    log "   Waiting for IAM roles to propagate (10 seconds)..."
    sleep 10
    
    # Get role ARNs for use in task definitions and CodeDeploy
    export ECS_EXECUTION_ROLE_ARN=$(aws iam get-role \
        --role-name $ECS_EXECUTION_ROLE \
        --query Role.Arn --output text)
    
    export ECS_TASK_ROLE_ARN=$(aws iam get-role \
        --role-name $ECS_TASK_ROLE \
        --query Role.Arn --output text)
    
    export CODEDEPLOY_ROLE_ARN=$(aws iam get-role \
        --role-name $CODEDEPLOY_ROLE \
        --query Role.Arn --output text)
    
    # Save role ARNs to deployment config
    cat >> "${SCRIPT_DIR}/.deployment-config" << EOF
ECS_EXECUTION_ROLE_ARN=$ECS_EXECUTION_ROLE_ARN
ECS_TASK_ROLE_ARN=$ECS_TASK_ROLE_ARN
CODEDEPLOY_ROLE_ARN=$CODEDEPLOY_ROLE_ARN
EOF
    
    # Cleanup temp files
    rm -rf "$temp_dir"
    
    log "✅ STEP 3 Complete: IAM roles created"
}

# =============================================================================
# STEP 4: CREATE ECS CLUSTER AND SERVICE
# Sets up ECS Fargate cluster, task definition, and service attached to blue TG
# =============================================================================
create_ecs_cluster_and_service() {
    log "STEP 4: Creating ECS Fargate cluster and service..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create: ECS Fargate cluster"
        info "[DRY RUN] Would create: Task definition with Next.js container (port 3000)"
        info "[DRY RUN] Would create: ECS service with 2 tasks attached to blue target group"
        return 0
    fi
    
    # ---------------------------------------------------------------------
    # Ensure ECS Service-Linked Role Exists
    # This role is required for ECS to manage resources on your behalf
    # It's automatically created when using ECS console, but must be
    # created manually when using CLI for the first time
    # ---------------------------------------------------------------------
    log "   Ensuring ECS service-linked role exists..."
    aws iam create-service-linked-role --aws-service-name ecs.amazonaws.com 2>/dev/null || true
    # Give AWS a moment to propagate the role
    sleep 5
    
    # ---------------------------------------------------------------------
    # Create ECS Cluster
    # Fargate cluster - serverless, no EC2 instances to manage
    # AWS manages the underlying infrastructure
    # ---------------------------------------------------------------------
    log "   Creating ECS Fargate cluster: $ECS_CLUSTER_NAME"
    aws ecs create-cluster \
        --cluster-name $ECS_CLUSTER_NAME \
        --capacity-providers FARGATE \
        --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1 \
        --tags key=Name,value=$ECS_CLUSTER_NAME key=Project,value=$PROJECT_NAME
    
    # ---------------------------------------------------------------------
    # Create CloudWatch Log Group
    # Stores container stdout/stderr for debugging
    # Retention set to 7 days to manage costs
    # CRITICAL: This must exist before task definition is registered
    # ---------------------------------------------------------------------
    log "   Creating CloudWatch log group for container logs..."
    local log_group_name="/ecs/${ECS_SERVICE_NAME}"
    
    # Check if log group already exists
    if aws logs describe-log-groups --log-group-name-prefix "$log_group_name" --query "logGroups[?logGroupName=='$log_group_name'].logGroupName" --output text | grep -q "$log_group_name"; then
        log "   Log group $log_group_name already exists"
    else
        # Create the log group
        aws logs create-log-group --log-group-name "$log_group_name" || {
            error "Failed to create CloudWatch log group: $log_group_name"
            exit 1
        }
        
        # Set retention policy separately (create-log-group doesn't support --retention-in-days)
        aws logs put-retention-policy --log-group-name "$log_group_name" --retention-in-days 7 || true
        
        # Tag the log group
        aws logs tag-log-group --log-group-name "$log_group_name" --tags Project="$PROJECT_NAME" || true
        
        log "   ✅ Created log group: $log_group_name"
    fi
    
    # Verify log group exists before proceeding
    if ! aws logs describe-log-groups --log-group-name-prefix "$log_group_name" --query "logGroups[?logGroupName=='$log_group_name'].logGroupName" --output text | grep -q "$log_group_name"; then
        error "CloudWatch log group $log_group_name was not created successfully"
        exit 1
    fi
    
    # Wait for log group to propagate
    sleep 3
    
    # ---------------------------------------------------------------------
    # Create ECS Task Definition
    # Defines the container configuration:
    # - Docker image from ECR
    # - Port mappings (3000 for Next.js)
    # - Environment variables for Supabase, backend, etc.
    # - CPU/Memory allocation (512 CPU, 1024 MB RAM)
    # - Health check command
    # ---------------------------------------------------------------------
    log "   Creating ECS task definition (Next.js on port 3000)..."
    
    local temp_dir
    temp_dir=$(mktemp -d)
    
    # Task definition JSON with Next.js frontend configuration
    cat > "$temp_dir/task-definition.json" << EOF
{
  "family": "${ECS_SERVICE_NAME}",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "512",
  "memory": "1024",
  "executionRoleArn": "${ECS_EXECUTION_ROLE_ARN}",
  "taskRoleArn": "${ECS_TASK_ROLE_ARN}",
  "tags": [
    { "key": "Project", "value": "${PROJECT_NAME}" }
  ],
  "containerDefinitions": [
    {
      "name": "frontend",
      "image": "${ECR_URI}:1.0.0",
      "portMappings": [
        {
          "containerPort": ${FRONTEND_PORT},
          "protocol": "tcp"
        }
      ],
      "environment": [
        { "name": "NODE_ENV", "value": "production" },
        { "name": "APP_VERSION", "value": "${APP_VERSION:-1.0.0}" },
        { "name": "NEXT_PUBLIC_SUPABASE_URL", "value": "${NEXT_PUBLIC_SUPABASE_URL:-}" },
        { "name": "NEXT_PUBLIC_SUPABASE_ANON_KEY", "value": "${NEXT_PUBLIC_SUPABASE_ANON_KEY:-}" },
        { "name": "NEXT_PUBLIC_BACKEND_URL", "value": "${NEXT_PUBLIC_BACKEND_URL:-}" },
        { "name": "LATEX_ONLINE_URL", "value": "${LATEX_ONLINE_URL:-}" }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/${ECS_SERVICE_NAME}",
          "awslogs-region": "${AWS_REGION}",
          "awslogs-stream-prefix": "frontend"
        }
      },
      "healthCheck": {
        "command": [
          "CMD-SHELL",
          "curl -f http://localhost:${FRONTEND_PORT}${HEALTH_CHECK_PATH} || exit 1"
        ],
        "interval": 30,
        "timeout": 5,
        "retries": 3,
        "startPeriod": 60
      },
      "essential": true
    }
  ]
}
EOF
    
    # Register the task definition with ECS
    aws ecs register-task-definition \
        --cli-input-json file://"$temp_dir/task-definition.json"
    
    # ---------------------------------------------------------------------
    # Create ECS Service
    # Manages running tasks and integrates with ALB:
    # - Desired count: 2 tasks for high availability
    # - Launch type: Fargate (serverless)
    # - Load balancer: Attached to Blue target group
    # - Deployment config: 200% max, 50% min for rolling updates
    # ---------------------------------------------------------------------
    log "   Creating ECS service (2 tasks, attached to blue target group)..."
    aws ecs create-service \
        --cluster $ECS_CLUSTER_NAME \
        --service-name $ECS_SERVICE_NAME \
        --task-definition $ECS_SERVICE_NAME \
        --desired-count 2 \
        --launch-type FARGATE \
        --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_ID_1,$SUBNET_ID_2],securityGroups=[$ECS_SG_ID],assignPublicIp=ENABLED}" \
        --load-balancers targetGroupArn=$TG_BLUE_ARN,containerName=frontend,containerPort=$FRONTEND_PORT \
        --deployment-configuration "maximumPercent=200,minimumHealthyPercent=50" \
        --deployment-controller type=CODE_DEPLOY \
        --tags key=Name,value=$ECS_SERVICE_NAME key=Project,value=$PROJECT_NAME
    
    # Cleanup temp files
    rm -rf "$temp_dir"
    
    log "✅ STEP 4 Complete: ECS cluster and service created"
}

# =============================================================================
# STEP 5: CONFIGURE CODEDEPLOY FOR BLUE-GREEN
# Creates CodeDeploy application and deployment group for automated deployments
# =============================================================================
create_codedeploy_application() {
    log "STEP 5: Configuring CodeDeploy for ECS blue-green deployments..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create: CodeDeploy application (frontend-deployment)"
        info "[DRY RUN] Would create: Deployment group with auto-rollback on DEPLOYMENT_FAILURE"
        info "[DRY RUN] Would link: Both target groups and ALB listener"
        return 0
    fi
    
    # ---------------------------------------------------------------------
    # Create CodeDeploy Application
    # Application is a container for deployment groups
    # Compute platform ECS indicates we're deploying to Fargate/ECS
    # ---------------------------------------------------------------------
    log "   Creating CodeDeploy application: $CD_APP_NAME"
    aws deploy create-application \
        --application-name $CD_APP_NAME \
        --compute-platform ECS \
        --tags Key=Name,Value=$CD_APP_NAME Key=Project,Value=$PROJECT_NAME
    
    # ---------------------------------------------------------------------
    # Create Deployment Group
    # Defines how blue-green deployments work:
    # - Links to ECS cluster and service
    # - Configures traffic routing between blue/green target groups
    # - Sets up automatic rollback on deployment failure or alarms
    # - Terminates old (blue) tasks 5 minutes after successful deployment
    # ---------------------------------------------------------------------
    log "   Creating CodeDeploy deployment group with auto-rollback..."
    
    # Get target group names (not ARNs) for CodeDeploy
    local tg_blue_name="${ECS_SERVICE_NAME}-blue"
    local tg_green_name="${ECS_SERVICE_NAME}-green"
    
    aws deploy create-deployment-group \
        --application-name $CD_APP_NAME \
        --deployment-group-name "${ECS_SERVICE_NAME}-bluegreen" \
        --service-role-arn $CODEDEPLOY_ROLE_ARN \
        --auto-rollback-configuration enabled=true,events=DEPLOYMENT_FAILURE,DEPLOYMENT_STOP_ON_ALARM \
        --blue-green-deployment-configuration '{
          "deploymentReadyOption": {
            "actionOnTimeout": "CONTINUE_DEPLOYMENT",
            "waitTimeInMinutes": 0
          },
          "terminateBlueInstancesOnDeploymentSuccess": {
            "action": "TERMINATE",
            "terminationWaitTimeInMinutes": 5
          }
        }' \
        --ecs-services clusterName=$ECS_CLUSTER_NAME,serviceName=$ECS_SERVICE_NAME \
        --load-balancer-info "targetGroupPairInfoList=[{targetGroups=[{name=$tg_blue_name},{name=$tg_green_name}],prodTrafficRoute={listenerArns=[$LISTENER_ARN]}}]" \
        --deployment-style deploymentType=BLUE_GREEN,deploymentOption=WITH_TRAFFIC_CONTROL
    
    log "✅ STEP 5 Complete: CodeDeploy configured for blue-green deployments"
}

# =============================================================================
# STEP 6: CREATE CLOUDWATCH ALARMS FOR ROLLBACK TRIGGERS
# Sets up monitoring alarms that can trigger automatic rollback during deployment
# =============================================================================
create_cloudwatch_alarms() {
    log "STEP 6: Creating CloudWatch alarms for deployment rollback triggers..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create: SNS topic for alarm notifications"
        info "[DRY RUN] Would create: 5XX error rate alarm (threshold: >10 errors)"
        info "[DRY RUN] Would create: High latency alarm (threshold: >2s response time)"
        return 0
    fi
    
    # ---------------------------------------------------------------------
    # Create SNS Topic for Alarm Notifications
    # Receives alarm notifications for manual review
    # Can be subscribed to email, Slack, PagerDuty, etc.
    # ---------------------------------------------------------------------
    log "   Creating SNS topic for deployment alerts..."
    export SNS_TOPIC_ARN=$(aws sns create-topic \
        --name "frontend-deployment-alarms-${PROJECT_NAME##*-}" \
        --tags Key=Project,Value=$PROJECT_NAME \
        --output text --query TopicArn)
    
    # Extract ALB and target group identifiers for CloudWatch dimensions
    # CloudWatch uses specific format for ALB/TG metrics
    local alb_suffix=$(echo $ALB_ARN | cut -d: -f6 | cut -d/ -f2-4)
    local tg_green_suffix=$(echo $TG_GREEN_ARN | cut -d: -f6)
    
    # ---------------------------------------------------------------------
    # 5XX Error Rate Alarm
    # Triggers if more than 10 server errors (500-599) in 3 consecutive minutes
    # High 5XX rate indicates the new deployment has bugs or issues
    # This alarm can trigger automatic rollback via CodeDeploy
    # ---------------------------------------------------------------------
    log "   Creating 5XX error rate alarm (threshold: >10 errors in 3 periods)..."
    aws cloudwatch put-metric-alarm \
        --alarm-name "${ECS_SERVICE_NAME}-high-5xx-errors" \
        --alarm-description "High 5XX error rate on green target group - may trigger rollback" \
        --metric-name "HTTPCode_Target_5XX_Count" \
        --namespace "AWS/ApplicationELB" \
        --statistic Sum \
        --period 60 \
        --threshold 10 \
        --comparison-operator GreaterThanThreshold \
        --evaluation-periods 3 \
        --alarm-actions $SNS_TOPIC_ARN \
        --dimensions "Name=LoadBalancer,Value=$alb_suffix" "Name=TargetGroup,Value=$tg_green_suffix" \
        --tags Key=Project,Value=$PROJECT_NAME \
        --treat-missing-data notBreaching
    
    # ---------------------------------------------------------------------
    # High Latency Alarm
    # Triggers if average response time exceeds 2 seconds for 5 consecutive minutes
    # High latency indicates performance degradation in new deployment
    # This alarm can trigger automatic rollback via CodeDeploy
    # ---------------------------------------------------------------------
    log "   Creating high latency alarm (threshold: >2s response time)..."
    aws cloudwatch put-metric-alarm \
        --alarm-name "${ECS_SERVICE_NAME}-high-latency" \
        --alarm-description "High response time on green target group - may trigger rollback" \
        --metric-name "TargetResponseTime" \
        --namespace "AWS/ApplicationELB" \
        --statistic Average \
        --period 60 \
        --threshold 2.0 \
        --comparison-operator GreaterThanThreshold \
        --evaluation-periods 5 \
        --alarm-actions $SNS_TOPIC_ARN \
        --dimensions "Name=LoadBalancer,Value=$alb_suffix" "Name=TargetGroup,Value=$tg_green_suffix" \
        --tags Key=Project,Value=$PROJECT_NAME \
        --treat-missing-data notBreaching
    
    # Save SNS topic ARN to deployment config
    echo "SNS_TOPIC_ARN=$SNS_TOPIC_ARN" >> "${SCRIPT_DIR}/.deployment-config"
    
    log "✅ STEP 6 Complete: CloudWatch alarms created for rollback triggers"
}

# =============================================================================
# WAIT FOR SERVICES TO STABILIZE
# Waits for ECS service to reach steady state before testing
# =============================================================================
wait_for_services() {
    log "Waiting for ECS service to stabilize..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would wait for ECS service to reach steady state"
        return 0
    fi
    
    log "   This may take 3-5 minutes while tasks start and pass health checks..."
    
    # Wait a moment for ECS service to be fully registered
    sleep 10
    
    # Poll for service stability instead of using wait command (which has JMESPath issues)
    local max_attempts=30
    local attempt=1
    
    while [[ $attempt -le $max_attempts ]]; do
        log "   Checking service stability (attempt $attempt/$max_attempts)..."
        
        # Get service status directly
        local service_info
        service_info=$(aws ecs describe-services \
            --cluster "$ECS_CLUSTER_NAME" \
            --services "$ECS_SERVICE_NAME" \
            --query 'services[0].{running:runningCount,desired:desiredCount,pending:pendingCount,status:status}' \
            --output json 2>/dev/null) || true
        
        if [[ -z "$service_info" || "$service_info" == "null" ]]; then
            warn "   Could not get service info, waiting..."
            sleep 10
            ((attempt++))
            continue
        fi
        
        local running_count=$(echo "$service_info" | jq -r '.running // 0')
        local desired_count=$(echo "$service_info" | jq -r '.desired // 0')
        local pending_count=$(echo "$service_info" | jq -r '.pending // 0')
        local status=$(echo "$service_info" | jq -r '.status // "UNKNOWN"')
        
        log "   Status: $status | Running: $running_count/$desired_count | Pending: $pending_count"
        
        # Check if service is stable (running count matches desired and no pending)
        if [[ "$status" == "ACTIVE" && "$running_count" -eq "$desired_count" && "$desired_count" -gt 0 && "$pending_count" -eq 0 ]]; then
            log "✅ ECS service is stable and running ($running_count tasks)"
            return 0
        fi
        
        # Check for failed tasks
        local failed_tasks
        failed_tasks=$(aws ecs list-tasks \
            --cluster "$ECS_CLUSTER_NAME" \
            --service-name "$ECS_SERVICE_NAME" \
            --desired-status STOPPED \
            --query 'taskArns' --output json 2>/dev/null) || true
        
        if [[ -n "$failed_tasks" && "$failed_tasks" != "[]" && "$failed_tasks" != "null" ]]; then
            local failed_count=$(echo "$failed_tasks" | jq 'length')
            if [[ "$failed_count" -gt 0 ]]; then
                warn "   Found $failed_count stopped task(s) - checking for errors..."
                
                # Get the most recent stopped task to check for errors
                local task_arn=$(echo "$failed_tasks" | jq -r '.[0]')
                if [[ -n "$task_arn" && "$task_arn" != "null" ]]; then
                    local stop_reason
                    stop_reason=$(aws ecs describe-tasks \
                        --cluster "$ECS_CLUSTER_NAME" \
                        --tasks "$task_arn" \
                        --query 'tasks[0].stoppedReason' --output text 2>/dev/null) || true
                    
                    if [[ -n "$stop_reason" && "$stop_reason" != "None" ]]; then
                        warn "   Task stopped reason: $stop_reason"
                    fi
                fi
            fi
        fi
        
        sleep 10
        ((attempt++))
    done
    
    warn "   Service did not stabilize after $max_attempts attempts"
    warn "   The deployment may still be starting. Check ECS console for task status."
    
    # Return success anyway to continue with health checks
    return 0
}

# =============================================================================
# TEST DEPLOYMENT
# Verifies the deployment is working by hitting the health endpoint
# =============================================================================
test_deployment() {
    log "Testing deployment..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would test health endpoint at http://ALB_DNS/api/health"
        return 0
    fi
    
    log "   Testing health endpoint at: http://$ALB_DNS$HEALTH_CHECK_PATH"
    
    local retry_count=0
    local max_retries=30
    
    # Retry health check until success or max retries
    # ALB may take time to route traffic to healthy targets
    while [[ $retry_count -lt $max_retries ]]; do
        if curl -sf "http://$ALB_DNS$HEALTH_CHECK_PATH" > /dev/null 2>&1; then
            local health_response=$(curl -s "http://$ALB_DNS$HEALTH_CHECK_PATH")
            log "   Health check response: $health_response"
            log "✅ Deployment health check passed!"
            return 0
        fi
        ((retry_count++))
        log "   Health check attempt $retry_count/$max_retries - waiting 10 seconds..."
        sleep 10
    done
    
    error "Health check failed after $max_retries attempts"
    warn "The deployment may still be starting. Check ECS console for task status."
    return 1
}

# =============================================================================
# DISPLAY DEPLOYMENT SUMMARY
# Shows all deployed resources and access URLs
# =============================================================================
display_summary() {
    log "🎉 Deployment completed successfully!"
    
    cat << EOF

===============================================================================
                     DEPLOYMENT SUMMARY
===============================================================================

Project Name:     $PROJECT_NAME
AWS Region:       $AWS_REGION
AWS Account:      $AWS_ACCOUNT_ID

-------------------------------------------------------------------------------
                     DEPLOYED RESOURCES
-------------------------------------------------------------------------------

ECR Repository:   $ECR_URI
ECS Cluster:      $ECS_CLUSTER_NAME
ECS Service:      $ECS_SERVICE_NAME
Load Balancer:    $ALB_NAME
CodeDeploy App:   $CD_APP_NAME

-------------------------------------------------------------------------------
                     ACCESS URLS
-------------------------------------------------------------------------------

🌐 Application:    http://$ALB_DNS
❤️  Health Check:   http://$ALB_DNS$HEALTH_CHECK_PATH

-------------------------------------------------------------------------------
                     BLUE-GREEN DEPLOYMENT
-------------------------------------------------------------------------------

To deploy a new version:

1. Update your code and build new Docker image:
   docker build -t $ECR_URI:2.0.0 \\
     --build-arg NEXT_PUBLIC_SUPABASE_URL=\$NEXT_PUBLIC_SUPABASE_URL \\
     --build-arg NEXT_PUBLIC_SUPABASE_ANON_KEY=\$NEXT_PUBLIC_SUPABASE_ANON_KEY \\
     --build-arg NEXT_PUBLIC_BACKEND_URL=\$NEXT_PUBLIC_BACKEND_URL \\
     .
   docker push $ECR_URI:2.0.0

2. Create appspec.yaml for CodeDeploy:
   version: 0.0
   Resources:
     - TargetService:
         Type: AWS::ECS::Service
         Properties:
           TaskDefinition: "arn:aws:ecs:${AWS_REGION}:${AWS_ACCOUNT_ID}:task-definition/${ECS_SERVICE_NAME}:2"
           LoadBalancerInfo:
             ContainerName: "frontend"
             ContainerPort: 3000

3. Trigger deployment via AWS Console or CLI

-------------------------------------------------------------------------------
                     MONITORING & LOGS
-------------------------------------------------------------------------------

CloudWatch Logs:  /ecs/${ECS_SERVICE_NAME}
Alarms:           ${ECS_SERVICE_NAME}-high-5xx-errors
                  ${ECS_SERVICE_NAME}-high-latency
SNS Topic:        $SNS_TOPIC_ARN

-------------------------------------------------------------------------------
                     CLEANUP COMMANDS
-------------------------------------------------------------------------------

# Delete ECS service (must delete service before cluster)
aws ecs delete-service --cluster $ECS_CLUSTER_NAME --service $ECS_SERVICE_NAME --force

# Wait for service to be deleted
aws ecs wait services-inactive --cluster $ECS_CLUSTER_NAME --services $ECS_SERVICE_NAME

# Delete ECS cluster
aws ecs delete-cluster --cluster $ECS_CLUSTER_NAME

# Delete ALB and target groups
aws elbv2 delete-listener --listener-arn $LISTENER_ARN
aws elbv2 delete-target-group --target-group-arn $TG_BLUE_ARN
aws elbv2 delete-target-group --target-group-arn $TG_GREEN_ARN
aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN

# Delete ECR repository
aws ecr delete-repository --repository-name $ECR_REPOSITORY --force

# Delete CodeDeploy resources
aws deploy delete-deployment-group --application-name $CD_APP_NAME --deployment-group-name ${ECS_SERVICE_NAME}-bluegreen
aws deploy delete-application --application-name $CD_APP_NAME

# Delete security groups (wait for ALB to be deleted first)
aws ec2 delete-security-group --group-id $ECS_SG_ID
aws ec2 delete-security-group --group-id $ALB_SG_ID

-------------------------------------------------------------------------------
                     CONFIGURATION FILES
-------------------------------------------------------------------------------

Deployment config: ${SCRIPT_DIR}/.deployment-config
Logs:              $LOG_FILE
Errors:            $ERROR_LOG

===============================================================================

EOF
}

# =============================================================================
# MAIN EXECUTION
# Orchestrates all deployment steps in order following the plan
# =============================================================================
main() {
    log "=== Starting Next.js Frontend Blue-Green Deployment ==="
    log "=== Following the 6-step deployment plan ==="
    
    # If resuming from a later step, load saved config first
    if [[ $START_STEP -gt 1 ]]; then
        log "Resuming deployment from Step $START_STEP..."
        if ! load_deployment_config; then
            error "Cannot resume: No saved deployment config found at ${SCRIPT_DIR}/.deployment-config"
            error "Please run a full deployment first (without --step) to create the config."
            exit 1
        fi
    fi
    
    # Load environment variables from .env file
    load_env_file
    
    # Verify all prerequisites are met
    check_prerequisites
    
    # Setup environment variables and resource names (only if starting from step 1)
    if [[ $START_STEP -le 1 ]]; then
        setup_environment
    else
        # Re-export from loaded config
        export AWS_REGION AWS_ACCOUNT_ID PROJECT_NAME ECR_REPOSITORY ECR_URI
        export ECS_CLUSTER_NAME ECS_SERVICE_NAME ALB_NAME CD_APP_NAME
        export ECS_TASK_ROLE ECS_EXECUTION_ROLE CODEDEPLOY_ROLE
        export DEFAULT_VPC_ID SUBNET_ID_1 SUBNET_ID_2 ALB_SG_ID ECS_SG_ID
        export ALB_ARN TG_BLUE_ARN TG_GREEN_ARN LISTENER_ARN
        log "   Using saved configuration: PROJECT_NAME=$PROJECT_NAME"
    fi
    
    # STEP 1: Push Docker image to ECR
    # Creates ECR repository and builds/pushes Next.js Docker image
    if [[ $START_STEP -le 1 ]]; then
        create_ecr_and_build_frontend
    else
        log "   Skipping Step 1 (ECR + Docker build) - resuming from step $START_STEP"
    fi
    
    # STEP 2: Create VPC infrastructure and ALB
    # Sets up security groups, ALB, and two target groups (blue/green)
    if [[ $START_STEP -le 2 ]]; then
        create_vpc_infrastructure
    else
        log "   Skipping Step 2 (VPC + ALB) - resuming from step $START_STEP"
    fi
    
    # STEP 3: Create IAM roles
    # Creates ECSTaskExecutionRole, ECSTaskRole, and CodeDeployRole
    if [[ $START_STEP -le 3 ]]; then
        create_iam_roles
    else
        log "   Skipping Step 3 (IAM Roles) - resuming from step $START_STEP"
    fi
    
    # STEP 4: Set up ECS cluster and service
    # Creates Fargate cluster, task definition, and service attached to blue TG
    if [[ $START_STEP -le 4 ]]; then
        create_ecs_cluster_and_service
    else
        log "   Skipping Step 4 (ECS Cluster + Service) - resuming from step $START_STEP"
    fi
    
    # STEP 5: Configure CodeDeploy for ECS blue-green
    # Creates CodeDeploy application and deployment group with auto-rollback
    if [[ $START_STEP -le 5 ]]; then
        create_codedeploy_application
    else
        log "   Skipping Step 5 (CodeDeploy) - resuming from step $START_STEP"
    fi
    
    # STEP 6: Create CloudWatch alarms for rollback triggers
    # Adds 5XX error rate and high latency alarms linked to SNS
    if [[ $START_STEP -le 6 ]]; then
        create_cloudwatch_alarms
    fi
    
    # Wait for ECS service to stabilize
    wait_for_services
    
    # Test the deployment
    test_deployment
    
    # Display deployment summary with access URLs and next steps
    display_summary
    
    log "=== Deployment completed successfully! ==="
}

# Execute main function with all command line arguments
main "$@"
