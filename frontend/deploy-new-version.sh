#!/bin/bash

# =============================================================================
# Deploy New Version Script for Next.js Frontend
# =============================================================================
#
# This script deploys a NEW VERSION of the Next.js frontend application
# using the existing blue-green infrastructure set up by deploy.sh
#
# What this script does:
# 1. Builds a new Docker image with incremented version tag
# 2. Pushes the image to ECR
# 3. Registers a new ECS task definition
# 4. Creates an AppSpec file for CodeDeploy
# 5. Triggers a CodeDeploy blue-green deployment
# 6. Monitors the deployment progress
#
# Prerequisites:
# - Initial deployment completed with deploy.sh
# - .deployment-config file exists (created by deploy.sh)
# - Docker running and AWS CLI configured
# =============================================================================

set -euo pipefail

# =============================================================================
# CONFIGURATION
# =============================================================================

# Get the directory where this script is located (frontend folder)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOYMENT_CONFIG="${SCRIPT_DIR}/.deployment-config"
LOG_FILE="${SCRIPT_DIR}/deploy-version.log"
ERROR_LOG="${SCRIPT_DIR}/deploy-version-errors.log"
ENV_FILE="${SCRIPT_DIR}/.env"

# Next.js configuration
FRONTEND_PORT=3000
HEALTH_CHECK_PATH="/api/health"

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
# ERROR HANDLING
# =============================================================================

cleanup_on_error() {
    error "New version deployment failed. Check logs: $ERROR_LOG"
    error "The previous version is still running (blue-green rollback available)"
    exit 1
}

trap cleanup_on_error ERR

# =============================================================================
# HELP FUNCTION
# =============================================================================

show_help() {
    cat << EOF
Deploy New Version - Blue-Green Deployment Script

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -h, --help              Show this help message
    -v, --version VERSION   Version tag for the new image (e.g., 2.0.0)
                            If not provided, auto-increments from current version
    -m, --message MESSAGE   Deployment description message
    -s, --skip-build        Skip Docker build, use existing image with specified version
    -w, --wait              Wait for deployment to complete (default: true)
    -n, --no-wait           Don't wait for deployment, return immediately
    -d, --dry-run           Show what would be deployed without executing
    -e, --env-file FILE     Path to .env file (default: .env in script directory)

    --rollback              Rollback to previous deployment

EXAMPLES:
    $0                              # Auto-increment version and deploy
    $0 -v 2.0.0                     # Deploy version 2.0.0
    $0 -v 2.1.0 -m "Bug fixes"      # Deploy with description
    $0 --skip-build -v 2.0.0        # Deploy existing image
    $0 --rollback                   # Rollback to previous version
    $0 --dry-run                    # Preview deployment
    $0 -e /path/to/.env            # Specify custom .env file

PREREQUISITES:
    - Run deploy.sh first to create the infrastructure
    - .deployment-config file must exist
    - Docker running and AWS CLI configured

EOF
}

# =============================================================================
# DEFAULT VALUES
# =============================================================================
VERSION=""
MESSAGE="Automated deployment"
SKIP_BUILD=false
WAIT_FOR_DEPLOYMENT=true
DRY_RUN=false
ROLLBACK=false
VERBOSE=true

# =============================================================================
# PARSE COMMAND LINE ARGUMENTS
# =============================================================================
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            exit 0
            ;;
        -v|--version)
            VERSION="$2"
            shift 2
            ;;
        -m|--message)
            MESSAGE="$2"
            shift 2
            ;;
        -s|--skip-build)
            SKIP_BUILD=true
            shift
            ;;
        -w|--wait)
            WAIT_FOR_DEPLOYMENT=true
            shift
            ;;
        -n|--no-wait)
            WAIT_FOR_DEPLOYMENT=false
            shift
            ;;
        -d|--dry-run)
            DRY_RUN=true
            shift
            ;;
        --rollback)
            ROLLBACK=true
            shift
            ;;
        -e|--env-file)
            ENV_FILE="$2"
            shift 2
            ;;
        *)
            error "Unknown option: $1"
            show_help
            exit 1
            ;;
    esac
done

# =============================================================================
# INITIALIZE LOGGING
# =============================================================================
echo "=== New version deployment started at $(date) ===" >> "$LOG_FILE"

# =============================================================================
# LOAD DEPLOYMENT CONFIGURATION
# Reads the .deployment-config file created by deploy.sh
# This contains all resource ARNs and names from initial deployment
# =============================================================================
load_deployment_config() {
    step "Loading deployment configuration..."
    
    # Check if deployment config exists
    if [[ ! -f "$DEPLOYMENT_CONFIG" ]]; then
        error "Deployment config not found: $DEPLOYMENT_CONFIG"
        error "Please run deploy.sh first to create the infrastructure"
        exit 1
    fi
    
    # Source the deployment config to load all variables
    # This includes: ECR_URI, ECS_CLUSTER_NAME, ECS_SERVICE_NAME, etc.
    source "$DEPLOYMENT_CONFIG"
    
    # Validate required variables are present
    local required_vars=(
        "AWS_REGION"
        "AWS_ACCOUNT_ID"
        "ECR_URI"
        "ECS_CLUSTER_NAME"
        "ECS_SERVICE_NAME"
        "CD_APP_NAME"
        "ECS_EXECUTION_ROLE_ARN"
        "ECS_TASK_ROLE_ARN"
        "TG_BLUE_ARN"
        "TG_GREEN_ARN"
        "LISTENER_ARN"
    )
    
    for var in "${required_vars[@]}"; do
        if [[ -z "${!var:-}" ]]; then
            error "Missing required config variable: $var"
            error "The .deployment-config may be incomplete. Re-run deploy.sh"
            exit 1
        fi
    done
    
    log "   ✅ Loaded configuration for: $PROJECT_NAME"
    log "   Region: $AWS_REGION"
    log "   ECR: $ECR_URI"
    log "   ECS Cluster: $ECS_CLUSTER_NAME"
    log "   CodeDeploy App: $CD_APP_NAME"
}

# =============================================================================
# LOAD ENVIRONMENT VARIABLES
# Reads .env file for Next.js build arguments
# =============================================================================
load_env_file() {
    step "Loading environment variables from .env file..."
    
    if [[ -f "$ENV_FILE" ]]; then
        # Export all variables from .env file
        set -a
        source "$ENV_FILE"
        set +a
        log "   ✅ Loaded environment variables"
    else
        warn "No .env file found at $ENV_FILE"
        warn "Docker build will use existing build args in Dockerfile"
    fi
}

# =============================================================================
# GET CURRENT VERSION
# Retrieves the latest image tag from ECR or task definition
# =============================================================================
get_current_version() {
    step "Getting current deployed version..."
    
    # Get the current task definition to find the image tag
    local current_task_def
    current_task_def=$(aws ecs describe-services \
        --cluster "$ECS_CLUSTER_NAME" \
        --services "$ECS_SERVICE_NAME" \
        --query "services[0].taskDefinition" \
        --output text 2>/dev/null) || true
    
    if [[ -n "$current_task_def" && "$current_task_def" != "None" ]]; then
        # Extract image tag from current task definition
        local current_image
        current_image=$(aws ecs describe-task-definition \
            --task-definition "$current_task_def" \
            --query "taskDefinition.containerDefinitions[0].image" \
            --output text 2>/dev/null) || true
        
        if [[ -n "$current_image" ]]; then
            CURRENT_VERSION=$(echo "$current_image" | cut -d: -f2)
            log "   Current version: $CURRENT_VERSION"
            return 0
        fi
    fi
    
    # Fallback: check ECR for latest tag
    local latest_tag
    latest_tag=$(aws ecr describe-images \
        --repository-name "${ECR_URI##*/}" \
        --query 'sort_by(imageDetails,& imagePushedAt)[-1].imageTags[0]' \
        --output text 2>/dev/null) || true
    
    if [[ -n "$latest_tag" && "$latest_tag" != "None" ]]; then
        CURRENT_VERSION="$latest_tag"
        log "   Current version (from ECR): $CURRENT_VERSION"
    else
        CURRENT_VERSION="1.0.0"
        log "   No existing version found, starting from 1.0.0"
    fi
}

# =============================================================================
# INCREMENT VERSION
# Automatically increments the patch version number
# =============================================================================
increment_version() {
    local version="$1"
    
    # Parse semantic version (major.minor.patch)
    local major minor patch
    IFS='.' read -r major minor patch <<< "$version"
    
    # Handle non-numeric versions
    if ! [[ "$patch" =~ ^[0-9]+$ ]]; then
        patch=0
    fi
    
    # Increment patch version
    patch=$((patch + 1))
    
    echo "${major}.${minor}.${patch}"
}

# =============================================================================
# DETERMINE NEW VERSION
# Sets the VERSION variable based on user input or auto-increment
# =============================================================================
determine_new_version() {
    step "Determining new version..."
    
    get_current_version
    
    if [[ -z "$VERSION" ]]; then
        # Auto-increment version
        VERSION=$(increment_version "$CURRENT_VERSION")
        log "   Auto-incremented version: $CURRENT_VERSION -> $VERSION"
    else
        log "   Using specified version: $VERSION"
    fi
    
    # Validate version format
    if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        warn "Version '$VERSION' doesn't follow semantic versioning (x.y.z)"
        warn "Continuing anyway..."
    fi
    
    export NEW_VERSION="$VERSION"
    export NEW_IMAGE="${ECR_URI}:${VERSION}"
    
    log "   New image will be: $NEW_IMAGE"
}

# =============================================================================
# BUILD AND PUSH DOCKER IMAGE
# Builds the Next.js frontend and pushes to ECR
# =============================================================================
build_and_push_image() {
    step "Building and pushing Docker image..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would build: $NEW_IMAGE"
        info "[DRY RUN] Would push to ECR: $ECR_URI"
        return 0
    fi
    
    if [[ "$SKIP_BUILD" == "true" ]]; then
        log "   Skipping build (--skip-build specified)"
        log "   Assuming image exists: $NEW_IMAGE"
        
        # Verify image exists in ECR
        if ! aws ecr describe-images \
            --repository-name "${ECR_URI##*/}" \
            --image-ids imageTag="$VERSION" &>/dev/null; then
            error "Image not found in ECR: $NEW_IMAGE"
            error "Either build the image or use a different version"
            exit 1
        fi
        
        log "   ✅ Verified image exists in ECR"
        return 0
    fi
    
    # Authenticate Docker with ECR
    log "   Authenticating Docker with ECR..."
    aws ecr get-login-password --region "$AWS_REGION" | \
        docker login --username AWS --password-stdin "$ECR_URI"
    
    # Build the Docker image with build arguments
    log "   Building Docker image: $NEW_IMAGE"
    log "   This may take a few minutes..."
    
    cd "$SCRIPT_DIR"
    
    docker build \
        --platform linux/amd64 \
        --build-arg NEXT_PUBLIC_SUPABASE_URL="${NEXT_PUBLIC_SUPABASE_URL:-}" \
        --build-arg NEXT_PUBLIC_SUPABASE_ANON_KEY="${NEXT_PUBLIC_SUPABASE_ANON_KEY:-}" \
        --build-arg NEXT_PUBLIC_BACKEND_URL="${NEXT_PUBLIC_BACKEND_URL:-}" \
        --build-arg LATEX_ONLINE_URL="${LATEX_ONLINE_URL:-}" \
        --build-arg APP_VERSION="$VERSION" \
        -t "$NEW_IMAGE" \
        -t "${ECR_URI}:latest" \
        .
    
    # Push the image to ECR
    log "   Pushing image to ECR..."
    docker push "$NEW_IMAGE"
    docker push "${ECR_URI}:latest"
    
    log "   ✅ Image built and pushed: $NEW_IMAGE"
}

# =============================================================================
# REGISTER NEW TASK DEFINITION
# Creates a new ECS task definition revision with the new image
# =============================================================================
register_new_task_definition() {
    step "Registering new ECS task definition..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would register new task definition with image: $NEW_IMAGE"
        return 0
    fi
    
    local temp_dir
    temp_dir=$(mktemp -d)
    
    # Create new task definition JSON
    # This mirrors the original task definition but with the new image tag
    cat > "$temp_dir/task-definition.json" << EOF
{
  "family": "${ECS_SERVICE_NAME}",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "512",
  "memory": "1024",
  "executionRoleArn": "${ECS_EXECUTION_ROLE_ARN}",
  "taskRoleArn": "${ECS_TASK_ROLE_ARN}",
  "containerDefinitions": [
    {
      "name": "frontend",
      "image": "${NEW_IMAGE}",
      "portMappings": [
        {
          "containerPort": ${FRONTEND_PORT},
          "protocol": "tcp",
          "appProtocol": "http"
        }
      ],
      "environment": [
        { "name": "NODE_ENV", "value": "production" },
        { "name": "PORT", "value": "${FRONTEND_PORT}" },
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
        "command": ["CMD-SHELL", "curl -f http://localhost:${FRONTEND_PORT}${HEALTH_CHECK_PATH} || exit 1"],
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
    
    # Register the new task definition
    local task_def_output
    task_def_output=$(aws ecs register-task-definition \
        --cli-input-json file://"$temp_dir/task-definition.json")
    
    # Extract the new task definition ARN and revision
    NEW_TASK_DEF_ARN=$(echo "$task_def_output" | jq -r '.taskDefinition.taskDefinitionArn')
    NEW_TASK_DEF_REVISION=$(echo "$task_def_output" | jq -r '.taskDefinition.revision')
    
    log "   ✅ Registered task definition revision: $NEW_TASK_DEF_REVISION"
    log "   ARN: $NEW_TASK_DEF_ARN"
    
    # Cleanup
    rm -rf "$temp_dir"
}

# =============================================================================
# CREATE APPSPEC FILE
# Creates the CodeDeploy AppSpec file for ECS blue-green deployment
# =============================================================================
create_appspec() {
    step "Creating AppSpec file for CodeDeploy..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would create AppSpec for task definition: $NEW_TASK_DEF_ARN"
        return 0
    fi
    
    local temp_dir
    temp_dir=$(mktemp -d)
    
    # AppSpec defines how CodeDeploy should deploy to ECS
    # It specifies the new task definition and container/port mapping
    cat > "$temp_dir/appspec.yaml" << EOF
version: 0.0
Resources:
  - TargetService:
      Type: AWS::ECS::Service
      Properties:
        TaskDefinition: "${NEW_TASK_DEF_ARN}"
        LoadBalancerInfo:
          ContainerName: "frontend"
          ContainerPort: ${FRONTEND_PORT}
EOF
    
    # Store path for later use
    APPSPEC_FILE="$temp_dir/appspec.yaml"
    APPSPEC_CONTENT=$(cat "$APPSPEC_FILE")
    
    log "   ✅ Created AppSpec file"
    
    if [[ "$VERBOSE" == "true" ]]; then
        info "AppSpec content:"
        echo "$APPSPEC_CONTENT"
    fi
}

# =============================================================================
# TRIGGER CODEDEPLOY DEPLOYMENT
# Initiates the blue-green deployment via CodeDeploy
# =============================================================================
trigger_deployment() {
    step "Triggering CodeDeploy blue-green deployment..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would trigger deployment to: $CD_APP_NAME"
        info "[DRY RUN] Deployment group: ${ECS_SERVICE_NAME}-bluegreen"
        return 0
    fi
    
    # Create deployment with CodeDeploy
    # This initiates the blue-green swap process
    local deployment_output
    deployment_output=$(aws deploy create-deployment \
        --application-name "$CD_APP_NAME" \
        --deployment-group-name "${ECS_SERVICE_NAME}-bluegreen" \
        --revision "revisionType=AppSpecContent,appSpecContent={content='$APPSPEC_CONTENT'}" \
        --description "$MESSAGE - Version $VERSION" \
        --output json)
    
    # Extract deployment ID for tracking
    DEPLOYMENT_ID=$(echo "$deployment_output" | jq -r '.deploymentId')
    
    if [[ -z "$DEPLOYMENT_ID" || "$DEPLOYMENT_ID" == "null" ]]; then
        error "Failed to create deployment"
        error "Response: $deployment_output"
        exit 1
    fi
    
    log "   ✅ Deployment created: $DEPLOYMENT_ID"
    log ""
    log "   📊 Track deployment in AWS Console:"
    log "   https://${AWS_REGION}.console.aws.amazon.com/codesuite/codedeploy/deployments/${DEPLOYMENT_ID}"
}

# =============================================================================
# MONITOR DEPLOYMENT
# Waits for deployment to complete and reports status
# =============================================================================
monitor_deployment() {
    step "Monitoring deployment progress..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would monitor deployment until complete"
        return 0
    fi
    
    if [[ "$WAIT_FOR_DEPLOYMENT" == "false" ]]; then
        log "   Deployment started. Use --wait to monitor progress."
        log "   Check status: aws deploy get-deployment --deployment-id $DEPLOYMENT_ID"
        return 0
    fi
    
    log "   Waiting for deployment to complete..."
    log "   This typically takes 5-10 minutes for blue-green deployments"
    log ""
    
    local status="InProgress"
    local last_status=""
    local start_time=$(date +%s)
    local timeout=1800  # 30 minute timeout
    
    while [[ "$status" == "InProgress" || "$status" == "Created" || "$status" == "Queued" || "$status" == "Ready" ]]; do
        # Get current deployment status
        local deployment_info
        deployment_info=$(aws deploy get-deployment \
            --deployment-id "$DEPLOYMENT_ID" \
            --output json)
        
        status=$(echo "$deployment_info" | jq -r '.deploymentInfo.status')
        
        # Only log when status changes
        if [[ "$status" != "$last_status" ]]; then
            log "   Status: $status"
            last_status="$status"
        fi
        
        # Check for timeout
        local current_time=$(date +%s)
        local elapsed=$((current_time - start_time))
        
        if [[ $elapsed -gt $timeout ]]; then
            error "Deployment timed out after 30 minutes"
            error "Check AWS Console for details"
            exit 1
        fi
        
        # Show progress indicator
        echo -n "." >&2
        sleep 10
    done
    
    echo "" >&2  # New line after progress dots
    
    # Check final status
    case "$status" in
        "Succeeded")
            log ""
            log "   🎉 Deployment succeeded!"
            log ""
            ;;
        "Failed")
            error "Deployment failed!"
            local error_info=$(echo "$deployment_info" | jq -r '.deploymentInfo.errorInformation // empty')
            if [[ -n "$error_info" ]]; then
                error "Error: $error_info"
            fi
            exit 1
            ;;
        "Stopped")
            warn "Deployment was stopped"
            exit 1
            ;;
        *)
            error "Unexpected deployment status: $status"
            exit 1
            ;;
    esac
}

# =============================================================================
# ROLLBACK DEPLOYMENT
# Stops current deployment and reverts to previous version
# =============================================================================
rollback_deployment() {
    step "Rolling back to previous deployment..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would rollback to previous deployment"
        return 0
    fi
    
    # Get the last successful deployment
    local deployments
    deployments=$(aws deploy list-deployments \
        --application-name "$CD_APP_NAME" \
        --deployment-group-name "${ECS_SERVICE_NAME}-bluegreen" \
        --include-only-statuses "Succeeded" \
        --query 'deployments[0:2]' \
        --output json)
    
    local prev_deployment
    prev_deployment=$(echo "$deployments" | jq -r '.[1] // empty')
    
    if [[ -z "$prev_deployment" ]]; then
        error "No previous successful deployment found to rollback to"
        exit 1
    fi
    
    log "   Found previous deployment: $prev_deployment"
    
    # Stop any in-progress deployment
    local current_status
    current_status=$(aws deploy list-deployments \
        --application-name "$CD_APP_NAME" \
        --deployment-group-name "${ECS_SERVICE_NAME}-bluegreen" \
        --include-only-statuses "InProgress" \
        --query 'deployments[0]' \
        --output text 2>/dev/null) || true
    
    if [[ -n "$current_status" && "$current_status" != "None" ]]; then
        log "   Stopping in-progress deployment: $current_status"
        aws deploy stop-deployment \
            --deployment-id "$current_status" \
            --auto-rollback-enabled 2>/dev/null || true
    fi
    
    # Get the task definition from previous deployment
    local prev_deployment_info
    prev_deployment_info=$(aws deploy get-deployment \
        --deployment-id "$prev_deployment" \
        --output json)
    
    # Create a new deployment that reverts to previous task definition
    log "   Creating rollback deployment..."
    
    # Get previous task definition from ECS service history
    local prev_task_def
    prev_task_def=$(aws ecs describe-task-definition \
        --task-definition "${ECS_SERVICE_NAME}" \
        --query 'taskDefinition.taskDefinitionArn' \
        --output text)
    
    # Trigger rollback by redeploying previous version
    APPSPEC_CONTENT="version: 0.0
Resources:
  - TargetService:
      Type: AWS::ECS::Service
      Properties:
        TaskDefinition: \"${prev_task_def}\"
        LoadBalancerInfo:
          ContainerName: \"frontend\"
          ContainerPort: ${FRONTEND_PORT}"
    
    local rollback_output
    rollback_output=$(aws deploy create-deployment \
        --application-name "$CD_APP_NAME" \
        --deployment-group-name "${ECS_SERVICE_NAME}-bluegreen" \
        --revision "revisionType=AppSpecContent,appSpecContent={content='$APPSPEC_CONTENT'}" \
        --description "Rollback deployment" \
        --output json)
    
    DEPLOYMENT_ID=$(echo "$rollback_output" | jq -r '.deploymentId')
    
    log "   ✅ Rollback deployment created: $DEPLOYMENT_ID"
    
    # Monitor the rollback
    monitor_deployment
}

# =============================================================================
# TEST NEW VERSION
# Verifies the new deployment is responding correctly
# =============================================================================
test_new_version() {
    step "Testing new version deployment..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would test health endpoint"
        return 0
    fi
    
    log "   Testing health endpoint: http://${ALB_DNS}${HEALTH_CHECK_PATH}"
    
    local retry_count=0
    local max_retries=6
    
    while [[ $retry_count -lt $max_retries ]]; do
        local response
        response=$(curl -sf "http://${ALB_DNS}${HEALTH_CHECK_PATH}" 2>/dev/null) || true
        
        if [[ -n "$response" ]]; then
            log "   Health response: $response"
            
            # Check if version in response matches new version
            local deployed_version
            deployed_version=$(echo "$response" | jq -r '.version // empty' 2>/dev/null) || true
            
            if [[ "$deployed_version" == "$VERSION" ]]; then
                log "   ✅ New version $VERSION is responding correctly!"
                return 0
            else
                log "   Version in response: $deployed_version (expected: $VERSION)"
            fi
        fi
        
        ((retry_count++))
        log "   Attempt $retry_count/$max_retries - waiting 10 seconds..."
        sleep 10
    done
    
    warn "Could not verify new version in health response"
    warn "The deployment may still be successful - check manually"
}

# =============================================================================
# DISPLAY SUMMARY
# Shows deployment results and useful information
# =============================================================================
display_summary() {
    log ""
    log "═══════════════════════════════════════════════════════════════════"
    log "                   DEPLOYMENT COMPLETE"
    log "═══════════════════════════════════════════════════════════════════"
    log ""
    log "   Version:        $VERSION"
    log "   Image:          $NEW_IMAGE"
    log "   Deployment ID:  $DEPLOYMENT_ID"
    log ""
    log "   🌐 Application:  http://${ALB_DNS}"
    log "   ❤️  Health Check: http://${ALB_DNS}${HEALTH_CHECK_PATH}"
    log ""
    log "═══════════════════════════════════════════════════════════════════"
    log ""
    log "   To rollback this deployment:"
    log "   $0 --rollback"
    log ""
    log "   To deploy another version:"
    log "   $0 -v X.Y.Z"
    log ""
    log "═══════════════════════════════════════════════════════════════════"
}

# =============================================================================
# MAIN EXECUTION
# =============================================================================
main() {
    log "╔═══════════════════════════════════════════════════════════════════╗"
    log "║           Deploy New Version - Blue-Green Deployment             ║"
    log "╚═══════════════════════════════════════════════════════════════════╝"
    log ""
    
    # Load existing deployment configuration
    load_deployment_config
    
    # Load environment variables for build
    load_env_file
    
    # Handle rollback if requested
    if [[ "$ROLLBACK" == "true" ]]; then
        rollback_deployment
        log "✅ Rollback completed successfully!"
        exit 0
    fi
    
    # Determine the new version number
    determine_new_version
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log ""
        log "═══════════════════════════════════════════════════════════════════"
        log "                        DRY RUN MODE"
        log "═══════════════════════════════════════════════════════════════════"
        log ""
    fi
    
    # Step 1: Build and push new Docker image
    build_and_push_image
    
    # Step 2: Register new ECS task definition
    register_new_task_definition
    
    # Step 3: Create AppSpec file for CodeDeploy
    create_appspec
    
    # Step 4: Trigger the blue-green deployment
    trigger_deployment
    
    # Step 5: Monitor deployment progress
    monitor_deployment
    
    # Step 6: Test the new version
    test_new_version
    
    # Display summary
    display_summary
    
    log "✅ Version $VERSION deployed successfully!"
}

# Execute main function
main "$@"
