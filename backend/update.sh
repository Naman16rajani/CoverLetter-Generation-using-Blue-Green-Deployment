#!/bin/bash

# =============================================================================
# Update Backend Script
# =============================================================================
#
# This script updates the running backend on EC2 with a new Docker image
# or updated environment variables without full redeployment.
#
# What this script does:
# 1. Builds and pushes new Docker image to ECR (optional)
# 2. SSHs into EC2 instance
# 3. Pulls the latest image and restarts the container
#
# Prerequisites:
# - Initial deployment completed with deploy.sh
# - .deployment-config file exists
# - SSH key available (if using SSH method)
# =============================================================================

set -euo pipefail

# =============================================================================
# CONFIGURATION
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOYMENT_CONFIG="${SCRIPT_DIR}/.deployment-config"
ENV_FILE="${SCRIPT_DIR}/.env"
LOG_FILE="${SCRIPT_DIR}/update.log"

# =============================================================================
# COLOR CODES
# =============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# =============================================================================
# LOGGING FUNCTIONS
# =============================================================================

log() { echo -e "${GREEN}[$(date +'%H:%M:%S')]${NC} $*" | tee -a "$LOG_FILE"; }
warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] ⚠️ ${NC} $*" | tee -a "$LOG_FILE"; }
error() { echo -e "${RED}[$(date +'%H:%M:%S')] ❌${NC} $*" | tee -a "$LOG_FILE"; }
info() { echo -e "${BLUE}[$(date +'%H:%M:%S')] ℹ️ ${NC} $*" | tee -a "$LOG_FILE"; }
step() { echo -e "${CYAN}[$(date +'%H:%M:%S')] 🚀${NC} $*" | tee -a "$LOG_FILE"; }

# =============================================================================
# HELP FUNCTION
# =============================================================================

show_help() {
    cat << EOF
Update Backend Script

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -h, --help              Show this help message
    -v, --version VERSION   Version tag for new image (default: latest)
    -s, --skip-build        Skip Docker build, just restart container
    -e, --env-only          Only update environment variables, no image pull
    -k, --key-file FILE     SSH private key file path
    -f, --frontend-url URL  Update FRONTEND_URL for CORS
    -r, --restart-only      Just restart the existing container
    -d, --dry-run           Show what would happen without executing

EXAMPLES:
    $0                              # Build, push, and deploy latest
    $0 -v 2.0.0                     # Deploy specific version
    $0 --skip-build                 # Pull latest image and restart
    $0 --restart-only               # Just restart current container
    $0 -f http://my-frontend.com    # Update CORS and restart
    $0 -k ~/.ssh/my-key.pem         # Use specific SSH key

EOF
}

# =============================================================================
# DEFAULT VALUES
# =============================================================================
VERSION="latest"
SKIP_BUILD=false
ENV_ONLY=false
RESTART_ONLY=false
DRY_RUN=false
KEY_FILE=""
NEW_FRONTEND_URL=""

# =============================================================================
# PARSE ARGUMENTS
# =============================================================================
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help) show_help; exit 0 ;;
        -v|--version) VERSION="$2"; shift 2 ;;
        -s|--skip-build) SKIP_BUILD=true; shift ;;
        -e|--env-only) ENV_ONLY=true; shift ;;
        -r|--restart-only) RESTART_ONLY=true; shift ;;
        -k|--key-file) KEY_FILE="$2"; shift 2 ;;
        -f|--frontend-url) NEW_FRONTEND_URL="$2"; shift 2 ;;
        -d|--dry-run) DRY_RUN=true; shift ;;
        *) error "Unknown option: $1"; show_help; exit 1 ;;
    esac
done

# =============================================================================
# INITIALIZE
# =============================================================================
echo "=== Backend update started at $(date) ===" >> "$LOG_FILE"

log "╔═══════════════════════════════════════════════════════════════════╗"
log "║              Backend Update Script                                ║"
log "╚═══════════════════════════════════════════════════════════════════╝"

# =============================================================================
# LOAD CONFIGURATION
# =============================================================================
load_config() {
    step "Loading deployment configuration..."
    
    if [[ ! -f "$DEPLOYMENT_CONFIG" ]]; then
        error "Deployment config not found: $DEPLOYMENT_CONFIG"
        error "Run deploy.sh first to create initial deployment"
        exit 1
    fi
    
    source "$DEPLOYMENT_CONFIG"
    
    # Validate required variables
    if [[ -z "${PUBLIC_IP:-}" ]]; then
        error "PUBLIC_IP not found in config"
        exit 1
    fi
    
    if [[ -z "${ECR_URI:-}" ]]; then
        error "ECR_URI not found in config"
        exit 1
    fi
    
    log "   Instance: $PUBLIC_IP"
    log "   ECR: $ECR_URI"
}

# =============================================================================
# LOAD ENVIRONMENT VARIABLES
# =============================================================================
load_env() {
    step "Loading environment variables..."
    
    if [[ -f "$ENV_FILE" ]]; then
        set -a
        source "$ENV_FILE"
        set +a
        log "   ✅ Environment loaded from $ENV_FILE"
    else
        warn "No .env file found"
    fi
    
    # Override FRONTEND_URL if specified
    if [[ -n "$NEW_FRONTEND_URL" ]]; then
        FRONTEND_URL="$NEW_FRONTEND_URL"
        log "   Using FRONTEND_URL: $FRONTEND_URL"
    fi
}

# =============================================================================
# BUILD AND PUSH DOCKER IMAGE
# =============================================================================
build_and_push() {
    if [[ "$SKIP_BUILD" == "true" || "$ENV_ONLY" == "true" || "$RESTART_ONLY" == "true" ]]; then
        log "   Skipping Docker build"
        return 0
    fi
    
    step "Building and pushing Docker image..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would build and push: $ECR_URI:$VERSION"
        return 0
    fi
    
    # Authenticate with ECR
    log "   Authenticating with ECR..."
    aws ecr get-login-password --region "$AWS_REGION" | \
        docker login --username AWS --password-stdin "${ECR_URI%%:*}"
    
    # Build image
    log "   Building Docker image..."
    cd "$SCRIPT_DIR"
    docker build --platform linux/amd64 -t "$ECR_URI:$VERSION" .
    
    if [[ "$VERSION" != "latest" ]]; then
        docker tag "$ECR_URI:$VERSION" "$ECR_URI:latest"
    fi
    
    # Push image
    log "   Pushing to ECR..."
    docker push "$ECR_URI:$VERSION"
    if [[ "$VERSION" != "latest" ]]; then
        docker push "$ECR_URI:latest"
    fi
    
    log "   ✅ Image pushed: $ECR_URI:$VERSION"
}

# =============================================================================
# UPDATE EC2 INSTANCE
# =============================================================================
update_ec2() {
    step "Updating EC2 instance..."
    
    # Build the remote update script
    local remote_script=""
    
    if [[ "$RESTART_ONLY" == "true" ]]; then
        remote_script="docker restart backend-api && echo 'Container restarted'"
    elif [[ "$ENV_ONLY" == "true" ]]; then
        # Stop and restart with new environment variables
        remote_script=$(cat << EOF
docker stop backend-api 2>/dev/null || true
docker rm backend-api 2>/dev/null || true

docker run -d \\
    --name backend-api \\
    --restart unless-stopped \\
    -p ${BACKEND_PORT:-8000}:${BACKEND_PORT:-8000} \\
    -e SUPABASE_URL="${SUPABASE_URL:-}" \\
    -e SUPABASE_SERVICE_KEY="${SUPABASE_SERVICE_KEY:-}" \\
    -e SUPABASE_SERVICE_ROLE_KEY="${SUPABASE_SERVICE_ROLE_KEY:-}" \\
    -e FRONTEND_URL="${FRONTEND_URL:-}" \\
    -e LANGCHAIN_TRACING_V2="${LANGCHAIN_TRACING_V2:-false}" \\
    -e LANGCHAIN_API_KEY="${LANGCHAIN_API_KEY:-}" \\
    \$(docker images --format "{{.Repository}}:{{.Tag}}" | grep -E "^[0-9]+.*backend" | head -1)

echo "Container restarted with updated environment"
EOF
)
    else
        # Full update: pull new image and restart
        remote_script=$(cat << EOF
echo "=== Updating Backend ==="

# Authenticate with ECR
aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${ECR_URI%%:*}

# Pull latest image
echo "Pulling image: ${ECR_URI}:${VERSION}"
docker pull ${ECR_URI}:${VERSION}

# Stop current container
docker stop backend-api 2>/dev/null || true
docker rm backend-api 2>/dev/null || true

# Start new container
docker run -d \\
    --name backend-api \\
    --restart unless-stopped \\
    -p ${BACKEND_PORT:-8000}:${BACKEND_PORT:-8000} \\
    -e SUPABASE_URL="${SUPABASE_URL:-}" \\
    -e SUPABASE_SERVICE_KEY="${SUPABASE_SERVICE_KEY:-}" \\
    -e SUPABASE_SERVICE_ROLE_KEY="${SUPABASE_SERVICE_ROLE_KEY:-}" \\
    -e FRONTEND_URL="${FRONTEND_URL:-}" \\
    -e LANGCHAIN_TRACING_V2="${LANGCHAIN_TRACING_V2:-false}" \\
    -e LANGCHAIN_API_KEY="${LANGCHAIN_API_KEY:-}" \\
    ${ECR_URI}:${VERSION}

# Verify
sleep 5
if docker ps | grep -q backend-api; then
    echo "✅ Backend updated successfully!"
    docker logs --tail 10 backend-api
else
    echo "❌ Container failed to start"
    docker logs backend-api
    exit 1
fi
EOF
)
    fi
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would execute on EC2:"
        echo "$remote_script"
        return 0
    fi
    
    # Determine SSH method
    local ssh_opts="-o StrictHostKeyChecking=no -o ConnectTimeout=10"
    
    if [[ -n "$KEY_FILE" ]]; then
        ssh_opts+=" -i $KEY_FILE"
    elif [[ -n "${KEY_NAME:-}" && -f "${KEY_NAME}.pem" ]]; then
        ssh_opts+=" -i ${KEY_NAME}.pem"
    elif [[ -n "${KEY_NAME:-}" && -f "$HOME/.ssh/${KEY_NAME}.pem" ]]; then
        ssh_opts+=" -i $HOME/.ssh/${KEY_NAME}.pem"
    fi
    
    log "   Connecting to EC2: $PUBLIC_IP"
    
    # Try SSH first
    if ssh $ssh_opts "ec2-user@${PUBLIC_IP}" "echo 'SSH connected'" 2>/dev/null; then
        log "   Executing update via SSH..."
        echo "$remote_script" | ssh $ssh_opts "ec2-user@${PUBLIC_IP}" 'bash -s'
    else
        # Fallback: Use SSM if available
        if aws ssm describe-instance-information --filters "Key=InstanceIds,Values=${INSTANCE_ID}" --query 'InstanceInformationList[0]' --output text 2>/dev/null | grep -q .; then
            log "   Using AWS SSM to execute update..."
            aws ssm send-command \
                --instance-ids "$INSTANCE_ID" \
                --document-name "AWS-RunShellScript" \
                --parameters "commands=[\"$remote_script\"]" \
                --output text
        else
            error "Cannot connect to EC2 instance"
            error ""
            error "Options:"
            error "1. Provide SSH key: $0 -k /path/to/key.pem"
            error "2. Enable SSM on the instance"
            error "3. SSH manually and run:"
            echo ""
            echo "$remote_script"
            exit 1
        fi
    fi
    
    log "   ✅ EC2 instance updated"
}

# =============================================================================
# VERIFY UPDATE
# =============================================================================
verify_update() {
    step "Verifying backend is responding..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would verify: http://${PUBLIC_IP}:${BACKEND_PORT:-8000}/docs"
        return 0
    fi
    
    local url="http://${PUBLIC_IP}:${BACKEND_PORT:-8000}/docs"
    local retries=6
    
    for ((i=1; i<=retries; i++)); do
        if curl -sf "$url" > /dev/null 2>&1; then
            log "   ✅ Backend is responding at $url"
            return 0
        fi
        log "   Attempt $i/$retries - waiting..."
        sleep 5
    done
    
    warn "Backend health check failed after $retries attempts"
    warn "Check container logs: ssh ec2-user@$PUBLIC_IP 'docker logs backend-api'"
}

# =============================================================================
# DISPLAY SUMMARY
# =============================================================================
display_summary() {
    echo ""
    log "═══════════════════════════════════════════════════════════════════"
    log "                    UPDATE COMPLETE"
    log "═══════════════════════════════════════════════════════════════════"
    echo ""
    log "   🔧 Backend API: http://${PUBLIC_IP}:${BACKEND_PORT:-8000}"
    log "   📚 API Docs:    http://${PUBLIC_IP}:${BACKEND_PORT:-8000}/docs"
    echo ""
    
    if [[ -n "$NEW_FRONTEND_URL" ]]; then
        log "   🔗 CORS Updated: $NEW_FRONTEND_URL"
    fi
    
    log "═══════════════════════════════════════════════════════════════════"
}

# =============================================================================
# MAIN
# =============================================================================
main() {
    load_config
    load_env
    build_and_push
    update_ec2
    verify_update
    display_summary
    
    log "✅ Backend update completed!"
}

main "$@"
