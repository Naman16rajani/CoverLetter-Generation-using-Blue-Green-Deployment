#!/bin/bash

# =============================================================================
# EC2 Deployment Script for FastAPI Backend
# =============================================================================
#
# This script deploys the FastAPI backend application to AWS EC2.
# It creates a simple, cost-effective deployment suitable for development
# or small-scale production workloads.
#
# What this script does:
# 1. Creates ECR repository and pushes Docker image
# 2. Creates VPC infrastructure (Security Group)
# 3. Creates IAM role for EC2 instance
# 4. Launches EC2 instance with Docker
# 5. Pulls and runs the Docker container
# 6. Sets up CloudWatch logging
#
# Prerequisites:
# - AWS CLI v2 installed and configured
# - Docker installed and running
# - .env file with required environment variables
# =============================================================================

set -euo pipefail

# =============================================================================
# CONFIGURATION
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${SCRIPT_DIR}/deploy.log"
ERROR_LOG="${SCRIPT_DIR}/deploy-errors.log"
ENV_FILE="${SCRIPT_DIR}/.env"

# Backend configuration
BACKEND_PORT=8000
HEALTH_CHECK_PATH="/docs"

# EC2 configuration
INSTANCE_TYPE="t3.micro"  # Free tier eligible, adjust as needed
AMI_TYPE="amazon-linux-2023"  # Will be resolved to actual AMI ID

# =============================================================================
# COLOR CODES FOR TERMINAL OUTPUT
# =============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# =============================================================================
# LOGGING FUNCTIONS
# =============================================================================

log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $*" | tee -a "$LOG_FILE"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING:${NC} $*" | tee -a "$LOG_FILE"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR:${NC} $*" | tee -a "$ERROR_LOG"
}

info() {
    echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] INFO:${NC} $*" | tee -a "$LOG_FILE"
}

step() {
    echo -e "${CYAN}[$(date +'%Y-%m-%d %H:%M:%S')] STEP:${NC} $*" | tee -a "$LOG_FILE"
}

# =============================================================================
# DOCKER PUSH WITH RETRY
# Handles network failures (EOF, broken pipe) by retrying with exponential backoff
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
            warn "   Push failed (EOF/network error). Retrying in ${wait_time}s..."
            sleep $wait_time
            # Exponential backoff: 5s, 10s, 20s, 40s
            wait_time=$((wait_time * 2))
            
            # Re-authenticate before retry (ECR tokens can expire)
            log "   Re-authenticating with ECR... with code :  aws ecr get-login-password --region "$AWS_REGION" | \
                docker login --username AWS --password-stdin "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com""
            aws ecr get-login-password --region "$AWS_REGION" | \
                docker login --username AWS --password-stdin "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
        fi
    done
    
    error "Failed to push $image after $max_retries attempts"
    return 1
}

# =============================================================================
# ERROR HANDLING
# =============================================================================

cleanup_on_error() {
    error "Deployment failed. Check logs: $ERROR_LOG"
    exit 1
}

trap cleanup_on_error ERR

# =============================================================================
# HELP FUNCTION
# =============================================================================

show_help() {
    cat << EOF
EC2 Deployment Script for FastAPI Backend

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -h, --help              Show this help message
    -r, --region REGION     AWS region (default: from AWS CLI config)
    -p, --project PROJECT   Project name prefix (default: coverletter-backend)
    -t, --instance-type     EC2 instance type (default: t3.micro)
    -s, --skip-build        Skip Docker image build
    -d, --dry-run           Show what would be deployed without executing
    -e, --env-file FILE     Path to .env file (default: .env)
    --step N                Start from step N (1-8), resumes from saved config

STEPS:
    1. Create ECR repository and build Docker image
    2. Create SSH key pair (auto-generated and saved locally)
    3. Create security group (with SSH access)
    4. Create IAM role for EC2
    5. Find latest Amazon Linux 2023 AMI
    6. Create EC2 user data script
    7. Launch EC2 instance
    8. Wait for backend to be ready

EXAMPLES:
    $0                                  # Deploy with defaults
    $0 -r us-west-2                     # Deploy to specific region
    $0 -t t3.small -k my-keypair        # Use larger instance with SSH access
    $0 --dry-run                        # Preview deployment
    $0 --step=3                         # Resume from step 3 (IAM role)

EOF
}

# =============================================================================
# DEFAULT VALUES
# =============================================================================
AWS_REGION=""
PROJECT_NAME=""
SKIP_BUILD=false
DRY_RUN=false
KEY_NAME=""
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
        -t|--instance-type)
            INSTANCE_TYPE="$2"
            shift 2
            ;;
        -s|--skip-build)
            SKIP_BUILD=true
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
if ! [[ "$START_STEP" =~ ^[1-8]$ ]]; then
    error "Invalid step: $START_STEP. Must be between 1 and 8."
    exit 1
fi

# =============================================================================
# INITIALIZE LOGGING
# =============================================================================
mkdir -p "$(dirname "$LOG_FILE")"
echo "=== Deployment started at $(date) ===" > "$LOG_FILE"
echo "=== Error log started at $(date) ===" > "$ERROR_LOG"

log "Starting FastAPI Backend EC2 Deployment..."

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
# LOAD ENVIRONMENT VARIABLES
# =============================================================================
load_env_file() {
    step "Loading environment variables from .env file..."
    
    if [[ -f "$ENV_FILE" ]]; then
        # Export variables from .env file
        set -a
        source "$ENV_FILE"
        set +a
        log "   ✅ Loaded environment variables from $ENV_FILE"
    else
        warn "No .env file found at $ENV_FILE"
        warn "Environment variables will need to be set on EC2 instance"
    fi
}

# =============================================================================
# CHECK PREREQUISITES
# =============================================================================
check_prerequisites() {
    step "Checking prerequisites..."
    
    # Check AWS CLI
    if ! command -v aws &> /dev/null; then
        error "AWS CLI not found. Please install AWS CLI v2."
        exit 1
    fi
    
    # Check Docker
    if ! command -v docker &> /dev/null; then
        error "Docker not found. Please install Docker."
        exit 1
    fi
    
    # Check Docker daemon
    if ! docker info &> /dev/null; then
        error "Docker daemon not running. Please start Docker."
        exit 1
    fi
    
    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        error "AWS credentials not configured. Run 'aws configure'."
        exit 1
    fi
    
    # Check jq
    if ! command -v jq &> /dev/null; then
        error "jq not found. Please install jq."
        exit 1
    fi
    
    # Check Dockerfile exists
    if [[ ! -f "${SCRIPT_DIR}/Dockerfile" ]]; then
        error "Dockerfile not found in ${SCRIPT_DIR}"
        exit 1
    fi
    
    log "   ✅ Prerequisites check passed"
}

# =============================================================================
# SETUP ENVIRONMENT
# =============================================================================
setup_environment() {
    step "Setting up environment..."
    
    # Set AWS region
    if [[ -z "$AWS_REGION" ]]; then
        AWS_REGION=$(aws configure get region 2>/dev/null || echo "us-east-1")
    fi
    export AWS_REGION
    export AWS_DEFAULT_REGION="$AWS_REGION"
    
    # Get AWS account ID
    export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
    
    # Generate unique project suffix
    if [[ -z "$PROJECT_NAME" ]]; then
        local random_suffix=$(openssl rand -hex 3)
        PROJECT_NAME="coverletter-backend-${random_suffix}"
    fi
    
    # Export resource names
    export PROJECT_NAME
    export ECR_REPOSITORY="backend-${PROJECT_NAME##*-}"
    export EC2_NAME="backend-ec2-${PROJECT_NAME##*-}"
    export SG_NAME="backend-sg-${PROJECT_NAME##*-}"
    export IAM_ROLE_NAME="BackendEC2Role-${PROJECT_NAME##*-}"
    export IAM_INSTANCE_PROFILE="BackendEC2Profile-${PROJECT_NAME##*-}"
    
    # Save configuration
    cat > "${SCRIPT_DIR}/.deployment-config" << EOF
# Backend Deployment Configuration - Generated at $(date)
AWS_REGION=$AWS_REGION
AWS_ACCOUNT_ID=$AWS_ACCOUNT_ID
PROJECT_NAME=$PROJECT_NAME
ECR_REPOSITORY=$ECR_REPOSITORY
EC2_NAME=$EC2_NAME
SG_NAME=$SG_NAME
IAM_ROLE_NAME=$IAM_ROLE_NAME
IAM_INSTANCE_PROFILE=$IAM_INSTANCE_PROFILE
BACKEND_PORT=$BACKEND_PORT
INSTANCE_TYPE=$INSTANCE_TYPE
EOF
    
    log "   ✅ Environment configured"
    log "   Project: $PROJECT_NAME"
    log "   Region: $AWS_REGION"
}

# =============================================================================
# STEP 1: CREATE ECR REPOSITORY AND BUILD DOCKER IMAGE
# =============================================================================
create_ecr_and_build() {
    step "Step 1: Creating ECR repository and building Docker image..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create ECR repository: $ECR_REPOSITORY"
        info "[DRY RUN] Would build and push Docker image"
        return 0
    fi
    
    # Create ECR repository
    log "   Creating ECR repository: $ECR_REPOSITORY"
    aws ecr create-repository \
        --repository-name "$ECR_REPOSITORY" \
        --image-scanning-configuration scanOnPush=true \
        --encryption-configuration encryptionType=AES256 \
        --tags Key=Name,Value="$ECR_REPOSITORY" Key=Project,Value="$PROJECT_NAME" \
        2>/dev/null || warn "ECR repository may already exist"
    
    # Get ECR URI
    export ECR_URI="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${ECR_REPOSITORY}"
    echo "ECR_URI=$ECR_URI" >> "${SCRIPT_DIR}/.deployment-config"
    
    if [[ "$SKIP_BUILD" == "false" ]]; then
        # Authenticate with ECR
        log "   Authenticating with ECR..."
        aws ecr get-login-password --region "$AWS_REGION" | \
            docker login --username AWS --password-stdin "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
        
        # Build Docker image
        log "   Building Docker image (this may take a few minutes)..."
        cd "$SCRIPT_DIR"
        docker build --platform linux/amd64 -t "$ECR_URI:latest" -t "$ECR_URI:1.0.0" .
        
        # Push to ECR with retry logic for network failures
        log "   Pushing image to ECR..."
        push_with_retry "$ECR_URI:latest"
        push_with_retry "$ECR_URI:1.0.0"
        
        log "   ✅ Docker image pushed: $ECR_URI:latest"
    else
        log "   Skipping Docker build (--skip-build)"
    fi
}

# =============================================================================
# STEP 2: CREATE SSH KEY PAIR
# =============================================================================
create_ssh_key_pair() {
    step "Step 2: Creating SSH key pair..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create SSH key pair: backend-key-${PROJECT_NAME##*-}"
        return 0
    fi
    
    # Generate key pair name based on project
    export KEY_NAME="backend-key-${PROJECT_NAME##*-}"
    export KEY_FILE="${SCRIPT_DIR}/${KEY_NAME}.pem"
    
    # Check if key pair already exists in AWS
    if aws ec2 describe-key-pairs --key-names "$KEY_NAME" &>/dev/null; then
        log "   Key pair already exists in AWS: $KEY_NAME"
        if [[ -f "$KEY_FILE" ]]; then
            log "   Local key file exists: $KEY_FILE"
        else
            warn "   Local key file missing! You may need to recreate the key pair."
            warn "   Deleting existing key pair and creating new one..."
            aws ec2 delete-key-pair --key-name "$KEY_NAME" 2>/dev/null || true
            
            # Create new key pair
            log "   Creating new SSH key pair: $KEY_NAME"
            aws ec2 create-key-pair \
                --key-name "$KEY_NAME" \
                --query 'KeyMaterial' \
                --output text > "$KEY_FILE"
            
            chmod 400 "$KEY_FILE"
            log "   ✅ SSH key saved to: $KEY_FILE"
        fi
    else
        # Create new key pair
        log "   Creating SSH key pair: $KEY_NAME"
        aws ec2 create-key-pair \
            --key-name "$KEY_NAME" \
            --key-type rsa \
            --query 'KeyMaterial' \
            --output text > "$KEY_FILE"
        
        chmod 400 "$KEY_FILE"
        log "   ✅ SSH key pair created and saved to: $KEY_FILE"
    fi
    
    # Save to config
    echo "KEY_NAME=$KEY_NAME" >> "${SCRIPT_DIR}/.deployment-config"
    echo "KEY_FILE=$KEY_FILE" >> "${SCRIPT_DIR}/.deployment-config"
}

# =============================================================================
# STEP 3: CREATE SECURITY GROUP
# =============================================================================
create_security_group() {
    step "Step 3: Creating security group..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create security group: $SG_NAME"
        return 0
    fi
    
    # Get default VPC
    export VPC_ID=$(aws ec2 describe-vpcs \
        --filters "Name=isDefault,Values=true" \
        --query 'Vpcs[0].VpcId' --output text)
    
    if [[ "$VPC_ID" == "None" || -z "$VPC_ID" ]]; then
        error "No default VPC found. Please create one or specify a VPC."
        exit 1
    fi
    
    log "   Using VPC: $VPC_ID"
    
    # Check if security group already exists
    local existing_sg
    existing_sg=$(aws ec2 describe-security-groups \
        --filters "Name=group-name,Values=$SG_NAME" "Name=vpc-id,Values=$VPC_ID" \
        --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null) || true
    
    if [[ -n "$existing_sg" && "$existing_sg" != "None" ]]; then
        export SG_ID="$existing_sg"
        log "   Using existing security group: $SG_ID"
    else
        # Create security group
        log "   Creating security group: $SG_NAME"
        export SG_ID=$(aws ec2 create-security-group \
            --group-name "$SG_NAME" \
            --description "Security group for FastAPI backend EC2" \
            --vpc-id "$VPC_ID" \
            --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$SG_NAME},{Key=Project,Value=$PROJECT_NAME}]" \
            --query 'GroupId' --output text)
        
        # Allow HTTP on backend port (8000)
        aws ec2 authorize-security-group-ingress \
            --group-id "$SG_ID" \
            --protocol tcp --port "$BACKEND_PORT" --cidr 0.0.0.0/0
        
        # Allow SSH access (key pair is always created now)
        aws ec2 authorize-security-group-ingress \
            --group-id "$SG_ID" \
            --protocol tcp --port 22 --cidr 0.0.0.0/0
        log "   SSH access enabled (port 22)"
        
        # Allow HTTPS (443) for future SSL
        aws ec2 authorize-security-group-ingress \
            --group-id "$SG_ID" \
            --protocol tcp --port 443 --cidr 0.0.0.0/0
        
        log "   ✅ Security group created: $SG_ID"
    fi
    
    echo "VPC_ID=$VPC_ID" >> "${SCRIPT_DIR}/.deployment-config"
    echo "SG_ID=$SG_ID" >> "${SCRIPT_DIR}/.deployment-config"
}

# =============================================================================
# STEP 4: CREATE IAM ROLE FOR EC2
# =============================================================================
create_iam_role() {
    step "Step 4: Creating IAM role for EC2..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create IAM role: $IAM_ROLE_NAME"
        return 0
    fi
    
    local temp_dir
    temp_dir=$(mktemp -d)
    
    # Check if role already exists
    if aws iam get-role --role-name "$IAM_ROLE_NAME" &>/dev/null; then
        log "   Using existing IAM role: $IAM_ROLE_NAME"
    else
        # Trust policy for EC2
        cat > "$temp_dir/trust-policy.json" << 'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Service": "ec2.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
EOF
        
        # Create IAM role
        log "   Creating IAM role: $IAM_ROLE_NAME"
        aws iam create-role \
            --role-name "$IAM_ROLE_NAME" \
            --assume-role-policy-document file://"$temp_dir/trust-policy.json" \
            --tags Key=Name,Value="$IAM_ROLE_NAME" Key=Project,Value="$PROJECT_NAME"
        
        # Attach policies for ECR access and CloudWatch
        aws iam attach-role-policy \
            --role-name "$IAM_ROLE_NAME" \
            --policy-arn arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly
        
        aws iam attach-role-policy \
            --role-name "$IAM_ROLE_NAME" \
            --policy-arn arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy
        
        log "   ✅ IAM role created with ECR and CloudWatch access"
    fi
    
    # Check if instance profile exists
    if aws iam get-instance-profile --instance-profile-name "$IAM_INSTANCE_PROFILE" &>/dev/null; then
        log "   Using existing instance profile: $IAM_INSTANCE_PROFILE"
    else
        # Create instance profile
        log "   Creating instance profile: $IAM_INSTANCE_PROFILE"
        aws iam create-instance-profile \
            --instance-profile-name "$IAM_INSTANCE_PROFILE" \
            --tags Key=Name,Value="$IAM_INSTANCE_PROFILE" Key=Project,Value="$PROJECT_NAME"
        
        # Add role to instance profile
        aws iam add-role-to-instance-profile \
            --instance-profile-name "$IAM_INSTANCE_PROFILE" \
            --role-name "$IAM_ROLE_NAME"
        
        # Wait for instance profile to be ready
        log "   Waiting for instance profile to propagate..."
        sleep 10
    fi
    
    rm -rf "$temp_dir"
    
    echo "IAM_ROLE_NAME=$IAM_ROLE_NAME" >> "${SCRIPT_DIR}/.deployment-config"
    echo "IAM_INSTANCE_PROFILE=$IAM_INSTANCE_PROFILE" >> "${SCRIPT_DIR}/.deployment-config"
}

# =============================================================================
# STEP 5: GET LATEST AMI
# =============================================================================
get_latest_ami() {
    step "Step 5: Finding latest Amazon Linux 2023 AMI..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would find latest Amazon Linux 2023 AMI"
        return 0
    fi
    
    # Get latest Amazon Linux 2023 AMI
    export AMI_ID=$(aws ec2 describe-images \
        --owners amazon \
        --filters \
            "Name=name,Values=al2023-ami-2023*-x86_64" \
            "Name=state,Values=available" \
            "Name=architecture,Values=x86_64" \
        --query 'sort_by(Images, &CreationDate)[-1].ImageId' \
        --output text)
    
    if [[ -z "$AMI_ID" || "$AMI_ID" == "None" ]]; then
        error "Could not find Amazon Linux 2023 AMI"
        exit 1
    fi
    
    log "   ✅ Using AMI: $AMI_ID"
    echo "AMI_ID=$AMI_ID" >> "${SCRIPT_DIR}/.deployment-config"
}

# =============================================================================
# STEP 6: CREATE USER DATA SCRIPT
# =============================================================================
create_user_data() {
    step "Step 6: Creating EC2 user data script..."
    
    # Create user data script that will run on EC2 startup
    # This installs Docker, authenticates with ECR, and runs the container
    
    export USER_DATA=$(cat << EOF
#!/bin/bash
set -ex

# Log everything to a file
exec > >(tee /var/log/user-data.log) 2>&1

echo "=== Starting Backend Deployment ==="

# Update system
dnf update -y

# Install Docker
dnf install -y docker
systemctl enable docker
systemctl start docker

# Add ec2-user to docker group
usermod -aG docker ec2-user

# Install AWS CLI (already included in AL2023)
# Configure AWS region
aws configure set default.region ${AWS_REGION}

# Authenticate with ECR
aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${ECR_URI}

# Pull the Docker image
docker pull ${ECR_URI}:latest

# Stop any existing container
docker stop backend-api 2>/dev/null || true
docker rm backend-api 2>/dev/null || true

# Run the container with environment variables
docker run -d \
    --name backend-api \
    --restart unless-stopped \
    -p ${BACKEND_PORT}:${BACKEND_PORT} \
    -e SUPABASE_URL="${SUPABASE_URL:-}" \
    -e SUPABASE_SERVICE_KEY="${SUPABASE_SERVICE_KEY:-}" \
    -e FRONTEND_URL="${FRONTEND_URL:-}" \
    ${ECR_URI}:latest

# Verify container is running
sleep 10
if docker ps | grep -q backend-api; then
    echo "=== Backend container started successfully ==="
else
    echo "=== ERROR: Container failed to start ==="
    docker logs backend-api
    exit 1
fi

# Create a simple update script
cat > /home/ec2-user/update-backend.sh << 'SCRIPT'
#!/bin/bash
aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${ECR_URI}
docker pull ${ECR_URI}:latest
docker stop backend-api
docker rm backend-api
docker run -d --name backend-api --restart unless-stopped -p ${BACKEND_PORT}:${BACKEND_PORT} ${ECR_URI}:latest
SCRIPT
chmod +x /home/ec2-user/update-backend.sh

echo "=== Deployment Complete ==="
EOF
)
    
    log "   ✅ User data script created"
}

# =============================================================================
# STEP 7: LAUNCH EC2 INSTANCE
# =============================================================================
launch_ec2_instance() {
    step "Step 7: Launching EC2 instance..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would launch EC2 instance: $EC2_NAME"
        info "[DRY RUN] Instance type: $INSTANCE_TYPE"
        return 0
    fi
    
    # Get a subnet from an AZ that supports the instance type
    # t3.micro is not supported in us-east-1e, so we filter for supported AZs
    log "   Finding subnet in AZ that supports $INSTANCE_TYPE..."
    
    local supported_azs
    supported_azs=$(aws ec2 describe-instance-type-offerings \
        --location-type availability-zone \
        --filters "Name=instance-type,Values=$INSTANCE_TYPE" \
        --query 'InstanceTypeOfferings[*].Location' --output text)
    
    local subnet_id=""
    for az in $supported_azs; do
        subnet_id=$(aws ec2 describe-subnets \
            --filters "Name=vpc-id,Values=$VPC_ID" "Name=availability-zone,Values=$az" \
            --query 'Subnets[0].SubnetId' --output text 2>/dev/null) || continue
        
        if [[ -n "$subnet_id" && "$subnet_id" != "None" ]]; then
            log "   Found subnet $subnet_id in $az"
            break
        fi
    done
    
    if [[ -z "$subnet_id" || "$subnet_id" == "None" ]]; then
        error "No subnet found in AZs that support $INSTANCE_TYPE"
        exit 1
    fi
    
    # Build instance launch command
    local launch_args=(
        --image-id "$AMI_ID"
        --instance-type "$INSTANCE_TYPE"
        --security-group-ids "$SG_ID"
        --subnet-id "$subnet_id"
        --iam-instance-profile "Name=$IAM_INSTANCE_PROFILE"
        --user-data "$USER_DATA"
        --associate-public-ip-address
        --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$EC2_NAME},{Key=Project,Value=$PROJECT_NAME}]"
        --metadata-options "HttpTokens=required,HttpEndpoint=enabled"
    )
    
    # Add key pair (always created now)
    launch_args+=(--key-name "$KEY_NAME")
    
    # Launch instance
    log "   Launching EC2 instance: $EC2_NAME"
    local launch_result
    launch_result=$(aws ec2 run-instances \
        "${launch_args[@]}" \
        --query 'Instances[0].InstanceId' --output text 2>&1) || {
        error "Failed to launch EC2 instance: $launch_result"
        exit 1
    }
    
    export INSTANCE_ID="$launch_result"
    
    if [[ -z "$INSTANCE_ID" || "$INSTANCE_ID" == "None" ]]; then
        error "Failed to get instance ID from launch"
        exit 1
    fi
    
    log "   Instance ID: $INSTANCE_ID"
    
    # Wait for instance to be running
    log "   Waiting for instance to be running..."
    aws ec2 wait instance-running --instance-ids "$INSTANCE_ID"
    
    # Get public IP
    export PUBLIC_IP=$(aws ec2 describe-instances \
        --instance-ids "$INSTANCE_ID" \
        --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
    
    export PUBLIC_DNS=$(aws ec2 describe-instances \
        --instance-ids "$INSTANCE_ID" \
        --query 'Reservations[0].Instances[0].PublicDnsName' --output text)
    
    # Save to config
    cat >> "${SCRIPT_DIR}/.deployment-config" << EOF
INSTANCE_ID=$INSTANCE_ID
PUBLIC_IP=$PUBLIC_IP
PUBLIC_DNS=$PUBLIC_DNS
SUBNET_ID=$subnet_id
EOF
    
    log "   ✅ EC2 instance launched"
    log "   Instance ID: $INSTANCE_ID"
    log "   Public IP: $PUBLIC_IP"
}

# =============================================================================
# STEP 8: WAIT FOR BACKEND TO BE READY
# =============================================================================
wait_for_backend() {
    step "Step 8: Waiting for backend to be ready..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would wait for backend health check"
        return 0
    fi
    
    log "   Instance is starting Docker and pulling image..."
    log "   This may take 2-5 minutes on first deployment..."
    
    local retry_count=0
    local max_retries=30
    
    while [[ $retry_count -lt $max_retries ]]; do
        if curl -sf "http://${PUBLIC_IP}:${BACKEND_PORT}${HEALTH_CHECK_PATH}" > /dev/null 2>&1; then
            log "   ✅ Backend is responding!"
            return 0
        fi
        
        ((retry_count++))
        log "   Attempt $retry_count/$max_retries - waiting 10 seconds..."
        sleep 10
    done
    
    warn "Backend health check timed out after $max_retries attempts"
    warn "The instance may still be initializing. Check EC2 console."
    warn "SSH into instance and check: sudo cat /var/log/user-data.log"
}

# =============================================================================
# DISPLAY SUMMARY
# =============================================================================
display_summary() {
    log ""
    cat << EOF

===============================================================================
                     BACKEND DEPLOYMENT SUMMARY
===============================================================================

Project Name:     $PROJECT_NAME
AWS Region:       $AWS_REGION
AWS Account:      $AWS_ACCOUNT_ID

-------------------------------------------------------------------------------
                     DEPLOYED RESOURCES
-------------------------------------------------------------------------------

ECR Repository:   $ECR_URI
EC2 Instance:     $INSTANCE_ID
Instance Type:    $INSTANCE_TYPE
Security Group:   $SG_ID
IAM Role:         $IAM_ROLE_NAME
SSH Key Pair:     $KEY_NAME

-------------------------------------------------------------------------------
                     ACCESS URLS
-------------------------------------------------------------------------------

🌐 Backend API:    http://${PUBLIC_IP}:${BACKEND_PORT}
📚 API Docs:       http://${PUBLIC_IP}:${BACKEND_PORT}/docs
🔄 Redoc:          http://${PUBLIC_IP}:${BACKEND_PORT}/redoc

🔐 SSH Access:     ssh -i "${KEY_FILE}" ec2-user@${PUBLIC_IP}

-------------------------------------------------------------------------------
                     UPDATING THE BACKEND
-------------------------------------------------------------------------------

To deploy a new version:

1. Build and push new Docker image:
   docker build -t $ECR_URI:latest .
   aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $ECR_URI
   docker push $ECR_URI:latest

2. SSH into EC2 and run update script:
   ssh -i "${KEY_FILE}" ec2-user@$PUBLIC_IP
   ./update-backend.sh

Or restart the instance to pull the latest image automatically.

-------------------------------------------------------------------------------
                     USEFUL COMMANDS
-------------------------------------------------------------------------------

# Check instance status
aws ec2 describe-instances --instance-ids $INSTANCE_ID --query 'Reservations[0].Instances[0].State.Name'

# View container logs (SSH into instance first)
docker logs -f backend-api

# Restart container
docker restart backend-api

# Stop instance (to save costs)
aws ec2 stop-instances --instance-ids $INSTANCE_ID

# Start instance
aws ec2 start-instances --instance-ids $INSTANCE_ID

-------------------------------------------------------------------------------
                     CONFIGURATION FILES
-------------------------------------------------------------------------------

Deployment config: ${SCRIPT_DIR}/.deployment-config
Logs:              $LOG_FILE

===============================================================================

EOF
}

# =============================================================================
# MAIN EXECUTION
# =============================================================================
main() {
    log "╔═══════════════════════════════════════════════════════════════════╗"
    log "║           FastAPI Backend EC2 Deployment                          ║"
    log "╚═══════════════════════════════════════════════════════════════════╝"
    log ""
    
    # If resuming from a later step, load saved config first
    if [[ $START_STEP -gt 1 ]]; then
        log "Resuming deployment from Step $START_STEP..."
        if ! load_deployment_config; then
            error "Cannot resume: No saved deployment config found at ${SCRIPT_DIR}/.deployment-config"
            error "Please run a full deployment first (without --step) to create the config."
            exit 1
        fi
    fi
    
    # Load environment
    load_env_file
    
    # Check prerequisites
    check_prerequisites
    
    # Setup environment variables (only if starting from step 1)
    if [[ $START_STEP -le 1 ]]; then
        setup_environment
    else
        # Re-export from loaded config
        export AWS_REGION AWS_ACCOUNT_ID PROJECT_NAME ECR_REPOSITORY
        export EC2_NAME SG_NAME IAM_ROLE_NAME IAM_INSTANCE_PROFILE
        export ECR_URI VPC_ID SG_ID AMI_ID KEY_NAME KEY_FILE
        log "   Using saved configuration: PROJECT_NAME=$PROJECT_NAME"
    fi
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log ""
        log "═══════════════════════════════════════════════════════════════════"
        log "                        DRY RUN MODE"
        log "═══════════════════════════════════════════════════════════════════"
        log ""
    fi
    
    # Step 1: Create ECR and build Docker image
    if [[ $START_STEP -le 1 ]]; then
        create_ecr_and_build
    else
        log "   Skipping Step 1 (ECR + Docker build) - resuming from step $START_STEP"
    fi
    
    # Step 2: Create SSH key pair
    if [[ $START_STEP -le 2 ]]; then
        create_ssh_key_pair
    else
        log "   Skipping Step 2 (SSH Key Pair) - resuming from step $START_STEP"
    fi
    
    # Step 3: Create security group
    if [[ $START_STEP -le 3 ]]; then
        create_security_group
    else
        log "   Skipping Step 3 (Security Group) - resuming from step $START_STEP"
    fi
    
    # Step 4: Create IAM role
    if [[ $START_STEP -le 4 ]]; then
        create_iam_role
    else
        log "   Skipping Step 4 (IAM Role) - resuming from step $START_STEP"
    fi
    
    # Step 5: Get latest AMI
    if [[ $START_STEP -le 5 ]]; then
        get_latest_ami
    else
        log "   Skipping Step 5 (AMI lookup) - resuming from step $START_STEP"
    fi
    
    # Step 6: Create user data script
    if [[ $START_STEP -le 6 ]]; then
        create_user_data
    else
        log "   Skipping Step 6 (User data) - resuming from step $START_STEP"
    fi
    
    # Step 7: Launch EC2 instance
    if [[ $START_STEP -le 7 ]]; then
        launch_ec2_instance
    else
        log "   Skipping Step 7 (EC2 launch) - resuming from step $START_STEP"
    fi
    
    # Step 8: Wait for backend to be ready
    if [[ $START_STEP -le 8 ]]; then
        wait_for_backend
    fi
    
    # Display summary
    display_summary
    
    log "✅ Backend deployment completed successfully!"
}

# Execute main
main "$@"
