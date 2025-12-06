#!/bin/bash

# =============================================================================
# Deploy All - Master Deployment Script
# =============================================================================
#
# This script orchestrates the deployment of both backend and frontend,
# handling the circular dependency of URLs between services.
#
# Deployment Order:
# 1. Deploy Backend (EC2) → Get BACKEND_URL
# 2. Update Frontend .env with BACKEND_URL
# 3. Deploy Frontend (ECS Blue-Green) → Get FRONTEND_URL
# 4. Update Backend with FRONTEND_URL (for CORS)
#
# Also supports:
# - Updating frontend only (via deploy-new-version.sh)
# - Updating backend only
# - Full redeployment
#
# Prerequisites:
# - AWS CLI configured
# - Docker running
# - .env files in both backend/ and frontend/
# =============================================================================

set -euo pipefail

# =============================================================================
# CONFIGURATION
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="${SCRIPT_DIR}/backend"
FRONTEND_DIR="${SCRIPT_DIR}/frontend"
MASTER_CONFIG="${SCRIPT_DIR}/.master-deployment-config"
LOG_FILE="${SCRIPT_DIR}/deploy-all.log"

# =============================================================================
# COLOR CODES
# =============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m'

# =============================================================================
# LOGGING FUNCTIONS
# =============================================================================

log() { echo -e "${GREEN}[$(date +'%H:%M:%S')]${NC} $*" | tee -a "$LOG_FILE"; }
warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] ⚠️ ${NC} $*" | tee -a "$LOG_FILE"; }
error() { echo -e "${RED}[$(date +'%H:%M:%S')] ❌${NC} $*" | tee -a "$LOG_FILE"; }
info() { echo -e "${BLUE}[$(date +'%H:%M:%S')] ℹ️ ${NC} $*" | tee -a "$LOG_FILE"; }
step() { echo -e "${CYAN}[$(date +'%H:%M:%S')] 🚀${NC} $*" | tee -a "$LOG_FILE"; }
success() { echo -e "${MAGENTA}[$(date +'%H:%M:%S')] ✅${NC} $*" | tee -a "$LOG_FILE"; }

# =============================================================================
# HELP FUNCTION
# =============================================================================

show_help() {
    cat << EOF
Deploy All - Master Deployment Script

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -h, --help                  Show this help message
    -r, --region REGION         AWS region (default: us-east-1)
    
    DEPLOYMENT MODES:
    --all                       Deploy both backend and frontend (default)
    --backend-only              Deploy only backend (EC2)
    --frontend-only             Deploy only frontend (ECS) - requires backend URL
    --update-frontend           Update frontend using deploy-new-version.sh
    --update-backend            Update backend using update.sh
    
    URL CONFIGURATION:
    --backend-url URL           Use existing backend URL (for --frontend-only)
    --frontend-url URL          Update backend CORS with this frontend URL
    
    BUILD OPTIONS:
    --skip-build                Skip Docker builds (use existing images)
    --frontend-version VER      Version for frontend update (default: auto-increment)
    
    RESUME OPTIONS:
    --step N                    Resume from step N (passed to backend/frontend deploy.sh)
                                Backend: 1-7, Frontend: 1-6
    
    OTHER:
    -d, --dry-run               Preview without executing
    -k, --key-file FILE         SSH key for backend EC2 access

EXAMPLES:
    $0                                      # Deploy everything
    $0 --backend-only                       # Deploy only backend
    $0 --backend-only --step=3              # Resume backend from step 3
    $0 --frontend-only --backend-url http://1.2.3.4:8000
    $0 --frontend-only --step=4             # Resume frontend from step 4
    $0 --update-frontend                    # Update frontend (blue-green)
    $0 --update-frontend --frontend-version 2.0.0
    $0 --update-backend                     # Update backend container
    $0 --update-backend --frontend-url http://my-alb.com
    $0 --dry-run                            # Preview all actions

WORKFLOW:
    First deployment:   $0 --all
    Update frontend:    $0 --update-frontend
    Update backend:     $0 --update-backend
    Full redeploy:      $0 --all

EOF
}

# =============================================================================
# DEFAULT VALUES
# =============================================================================
AWS_REGION="us-east-1"
DEPLOY_MODE="all"
EXISTING_BACKEND_URL=""
EXISTING_FRONTEND_URL=""
SKIP_BUILD=false
DRY_RUN=false
KEY_FILE=""
FRONTEND_VERSION=""
START_STEP=""

# =============================================================================
# PARSE ARGUMENTS
# =============================================================================
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help) show_help; exit 0 ;;
        -r|--region) AWS_REGION="$2"; shift 2 ;;
        --all) DEPLOY_MODE="all"; shift ;;
        --backend-only) DEPLOY_MODE="backend-only"; shift ;;
        --frontend-only) DEPLOY_MODE="frontend-only"; shift ;;
        --update-frontend) DEPLOY_MODE="update-frontend"; shift ;;
        --update-backend) DEPLOY_MODE="update-backend"; shift ;;
        --backend-url) EXISTING_BACKEND_URL="$2"; shift 2 ;;
        --frontend-url) EXISTING_FRONTEND_URL="$2"; shift 2 ;;
        --skip-build) SKIP_BUILD=true; shift ;;
        --frontend-version) FRONTEND_VERSION="$2"; shift 2 ;;
        -k|--key-file) KEY_FILE="$2"; shift 2 ;;
        -d|--dry-run) DRY_RUN=true; shift ;;
        --step=*) START_STEP="${1#*=}"; shift ;;
        --step) START_STEP="$2"; shift 2 ;;
        *) error "Unknown option: $1"; show_help; exit 1 ;;
    esac
done

# =============================================================================
# INITIALIZE LOGGING
# =============================================================================
mkdir -p "$(dirname "$LOG_FILE")"
echo "=== Deploy All started at $(date) ===" > "$LOG_FILE"

# =============================================================================
# VALIDATE PREREQUISITES
# =============================================================================
validate_prerequisites() {
    step "Validating prerequisites..."
    
    local errors=0
    
    # Check directories
    if [[ ! -d "$BACKEND_DIR" ]]; then
        error "Backend directory not found: $BACKEND_DIR"
        ((errors++))
    fi
    
    if [[ ! -d "$FRONTEND_DIR" ]]; then
        error "Frontend directory not found: $FRONTEND_DIR"
        ((errors++))
    fi
    
    # Check scripts based on mode
    case "$DEPLOY_MODE" in
        "all"|"backend-only")
            if [[ ! -f "$BACKEND_DIR/deploy.sh" ]]; then
                error "Backend deploy.sh not found"
                ((errors++))
            fi
            ;;  # Fall through
        "all"|"frontend-only")
            if [[ ! -f "$FRONTEND_DIR/deploy.sh" ]]; then
                error "Frontend deploy.sh not found"
                ((errors++))
            fi
            ;;
        "update-frontend")
            if [[ ! -f "$FRONTEND_DIR/deploy-new-version.sh" ]]; then
                error "Frontend deploy-new-version.sh not found"
                ((errors++))
            fi
            ;;
        "update-backend")
            if [[ ! -f "$BACKEND_DIR/update.sh" ]]; then
                error "Backend update.sh not found"
                ((errors++))
            fi
            ;;
    esac
    
    # Check tools
    for cmd in aws docker jq; do
        if ! command -v $cmd &> /dev/null; then
            error "$cmd is required but not installed"
            ((errors++))
        fi
    done
    
    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        error "AWS credentials not configured"
        ((errors++))
    fi
    
    if [[ $errors -gt 0 ]]; then
        error "Prerequisites check failed with $errors error(s)"
        exit 1
    fi
    
    success "Prerequisites validated"
}

# =============================================================================
# LOAD EXISTING CONFIGURATIONS
# =============================================================================
load_existing_config() {
    step "Loading existing configurations..."
    
    # Load master config if exists
    if [[ -f "$MASTER_CONFIG" ]]; then
        source "$MASTER_CONFIG"
        log "   Loaded master config"
    fi
    
    # Load backend config if exists
    if [[ -f "$BACKEND_DIR/.deployment-config" ]]; then
        source "$BACKEND_DIR/.deployment-config"
        if [[ -z "$EXISTING_BACKEND_URL" && -n "${PUBLIC_IP:-}" ]]; then
            EXISTING_BACKEND_URL="http://${PUBLIC_IP}:${BACKEND_PORT:-8000}"
            log "   Found backend URL: $EXISTING_BACKEND_URL"
        fi
    fi
    
    # Load frontend config if exists
    if [[ -f "$FRONTEND_DIR/.deployment-config" ]]; then
        source "$FRONTEND_DIR/.deployment-config"
        if [[ -z "$EXISTING_FRONTEND_URL" && -n "${ALB_DNS:-}" ]]; then
            EXISTING_FRONTEND_URL="http://${ALB_DNS}"
            log "   Found frontend URL: $EXISTING_FRONTEND_URL"
        fi
    fi
}

# =============================================================================
# UPDATE FRONTEND .env WITH BACKEND URL
# =============================================================================
update_frontend_env() {
    local backend_url="$1"
    
    step "Updating frontend .env with backend URL..."
    
    if [[ -z "$backend_url" ]]; then
        error "Backend URL is required"
        return 1
    fi
    
    local env_file="$FRONTEND_DIR/.env"
    
    # Update NEXT_PUBLIC_BACKEND_URL
    if grep -q "^NEXT_PUBLIC_BACKEND_URL=" "$env_file"; then
        if [[ "$OSTYPE" == "darwin"* ]]; then
            sed -i '' "s|^NEXT_PUBLIC_BACKEND_URL=.*|NEXT_PUBLIC_BACKEND_URL=$backend_url|" "$env_file"
        else
            sed -i "s|^NEXT_PUBLIC_BACKEND_URL=.*|NEXT_PUBLIC_BACKEND_URL=$backend_url|" "$env_file"
        fi
    else
        echo "NEXT_PUBLIC_BACKEND_URL=$backend_url" >> "$env_file"
    fi
    
    log "   ✅ Set NEXT_PUBLIC_BACKEND_URL=$backend_url"
}

# =============================================================================
# UPDATE BACKEND .env WITH FRONTEND URL
# =============================================================================
update_backend_env() {
    local frontend_url="$1"
    
    step "Updating backend .env with frontend URL..."
    
    if [[ -z "$frontend_url" ]]; then
        error "Frontend URL is required"
        return 1
    fi
    
    local env_file="$BACKEND_DIR/.env"
    
    
    
    # Update FRONTEND_URL
    if grep -q "^FRONTEND_URL=" "$env_file"; then
        if [[ "$OSTYPE" == "darwin"* ]]; then
            sed -i '' "s|^FRONTEND_URL=.*|FRONTEND_URL=$frontend_url|" "$env_file"
        else
            sed -i "s|^FRONTEND_URL=.*|FRONTEND_URL=$frontend_url|" "$env_file"
        fi
    else
        echo "FRONTEND_URL=$frontend_url" >> "$env_file"
    fi
    
    log "   ✅ Set FRONTEND_URL=$frontend_url"
}

# =============================================================================
# DEPLOY BACKEND
# =============================================================================
deploy_backend() {
    step "═══════════════════════════════════════════════════════════════"
    step "  Deploying Backend to EC2"
    step "═══════════════════════════════════════════════════════════════"
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would deploy backend to EC2"
        BACKEND_URL="http://DRY_RUN_BACKEND_IP:8000"
        return 0
    fi
    
    cd "$BACKEND_DIR"
    
    # Build command
    local cmd="./deploy.sh -r $AWS_REGION"
    [[ "$SKIP_BUILD" == "true" ]] && cmd+=" --skip-build"
    [[ -n "$KEY_FILE" ]] && cmd+=" -k $KEY_FILE"
    [[ -n "$START_STEP" ]] && cmd+=" --step=$START_STEP"
    
    chmod +x deploy.sh
    log "   Running: $cmd"
    eval "$cmd"
    
    # Get backend URL
    if [[ -f ".deployment-config" ]]; then
        source .deployment-config
        BACKEND_URL="http://${PUBLIC_IP}:${BACKEND_PORT:-8000}"
        log "   ✅ Backend deployed: $BACKEND_URL"
        
        # Save to master config
        cat > "$MASTER_CONFIG" << EOF
# Master Deployment Config - $(date)
BACKEND_URL=$BACKEND_URL
BACKEND_IP=$PUBLIC_IP
BACKEND_INSTANCE_ID=$INSTANCE_ID
EOF
    fi
    
    cd "$SCRIPT_DIR"
}

# =============================================================================
# DEPLOY FRONTEND (FULL)
# =============================================================================
deploy_frontend() {
    step "═══════════════════════════════════════════════════════════════"
    step "  Deploying Frontend to ECS (Blue-Green)"
    step "═══════════════════════════════════════════════════════════════"
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would deploy frontend to ECS"
        FRONTEND_URL="http://DRY_RUN_ALB_DNS"
        return 0
    fi
    
    cd "$FRONTEND_DIR"
    
    # Build command
    local cmd="./deploy.sh -r $AWS_REGION"
    [[ "$SKIP_BUILD" == "true" ]] && cmd+=" --skip-build"
    [[ -n "$START_STEP" ]] && cmd+=" --step=$START_STEP"
    
    chmod +x deploy.sh
    log "   Running: $cmd"
    eval "$cmd"
    
    # Get frontend URL
    if [[ -f ".deployment-config" ]]; then
        source .deployment-config
        FRONTEND_URL="http://${ALB_DNS}"
        log "   ✅ Frontend deployed: $FRONTEND_URL"
        
        # Update master config
        cat >> "$MASTER_CONFIG" << EOF
FRONTEND_URL=$FRONTEND_URL
FRONTEND_ALB_DNS=$ALB_DNS
EOF
    fi
    
    cd "$SCRIPT_DIR"
}

# =============================================================================
# UPDATE FRONTEND (BLUE-GREEN)
# =============================================================================
update_frontend() {
    step "═══════════════════════════════════════════════════════════════"
    step "  Updating Frontend (Blue-Green Deployment)"
    step "═══════════════════════════════════════════════════════════════"
    
    # Check if frontend was previously deployed
    if [[ ! -f "$FRONTEND_DIR/.deployment-config" ]]; then
        error "Frontend not deployed yet. Run: $0 --frontend-only"
        exit 1
    fi
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would update frontend via deploy-new-version.sh"
        return 0
    fi
    
    cd "$FRONTEND_DIR"
    
    # Build command
    local cmd="./deploy-new-version.sh"
    [[ -n "$FRONTEND_VERSION" ]] && cmd+=" -v $FRONTEND_VERSION"
    [[ "$SKIP_BUILD" == "true" ]] && cmd+=" --skip-build"
    
    chmod +x deploy-new-version.sh
    log "   Running: $cmd"
    eval "$cmd"
    
    # Get updated frontend URL
    if [[ -f ".deployment-config" ]]; then
        source .deployment-config
        FRONTEND_URL="http://${ALB_DNS}"
        log "   ✅ Frontend updated: $FRONTEND_URL"
    fi
    
    cd "$SCRIPT_DIR"
}

# =============================================================================
# UPDATE BACKEND
# =============================================================================
update_backend() {
    step "═══════════════════════════════════════════════════════════════"
    step "  Updating Backend Container"
    step "═══════════════════════════════════════════════════════════════"
    
    # Check if backend was previously deployed
    if [[ ! -f "$BACKEND_DIR/.deployment-config" ]]; then
        error "Backend not deployed yet. Run: $0 --backend-only"
        exit 1
    fi
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would update backend via update.sh"
        return 0
    fi
    
    cd "$BACKEND_DIR"
    
    # Build command
    local cmd="./update.sh"
    [[ "$SKIP_BUILD" == "true" ]] && cmd+=" --skip-build"
    [[ -n "$KEY_FILE" ]] && cmd+=" -k $KEY_FILE"
    [[ -n "$EXISTING_FRONTEND_URL" ]] && cmd+=" -f $EXISTING_FRONTEND_URL"
    
    chmod +x update.sh
    log "   Running: $cmd"
    eval "$cmd"
    
    cd "$SCRIPT_DIR"
}

# =============================================================================
# UPDATE BACKEND CORS
# =============================================================================
update_backend_cors() {
    local frontend_url="$1"
    
    step "Updating backend CORS with frontend URL..."
    
    if [[ -z "$frontend_url" ]]; then
        warn "No frontend URL to update"
        return 0
    fi
    
    # Update backend .env
    update_backend_env "$frontend_url"
    
    # If backend is deployed, update the running container
    if [[ -f "$BACKEND_DIR/.deployment-config" ]]; then
        log "   Restarting backend with new CORS settings..."
        
        if [[ "$DRY_RUN" == "true" ]]; then
            info "[DRY RUN] Would restart backend with FRONTEND_URL=$frontend_url"
            return 0
        fi
        
        cd "$BACKEND_DIR"
        
        local cmd="./update.sh --env-only -f $frontend_url"
        [[ -n "$KEY_FILE" ]] && cmd+=" -k $KEY_FILE"
        
        if [[ -f "update.sh" ]]; then
            chmod +x update.sh
            eval "$cmd" || warn "Could not update backend container. Manual update may be required."
        fi
        
        cd "$SCRIPT_DIR"
    fi
}

# =============================================================================
# DISPLAY SUMMARY
# =============================================================================
display_summary() {
    echo ""
    echo -e "${MAGENTA}╔═══════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║                    🎉 DEPLOYMENT COMPLETE 🎉                       ║${NC}"
    echo -e "${MAGENTA}╚═══════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    cat << EOF
┌─────────────────────────────────────────────────────────────────────────────┐
│                           DEPLOYED SERVICES                                 │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  🔧 BACKEND (FastAPI on EC2)                                                │
│     ├── API:      ${BACKEND_URL:-Not deployed / Unknown}
│     └── Docs:     ${BACKEND_URL:-}/docs
│                                                                             │
│  🌐 FRONTEND (Next.js on ECS)                                               │
│     └── App:      ${FRONTEND_URL:-Not deployed / Unknown}
│                                                                             │
├─────────────────────────────────────────────────────────────────────────────┤
│                              QUICK COMMANDS                                 │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  Update frontend (new version):                                             │
│     ./deploy-all.sh --update-frontend                                       │
│                                                                             │
│  Update backend:                                                            │
│     ./deploy-all.sh --update-backend                                        │
│                                                                             │
│  Full redeployment:                                                         │
│     ./deploy-all.sh --all                                                   │
│                                                                             │
│  Destroy everything:                                                        │
│     cd backend && ./destroy.sh                                              │
│     cd frontend && ./destroyv2.sh                                           │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘

Configuration saved to: $MASTER_CONFIG

EOF

    if [[ "$DRY_RUN" == "true" ]]; then
        echo -e "${YELLOW}This was a DRY RUN - no resources were actually deployed.${NC}"
        echo ""
    fi
}

# =============================================================================
# MAIN EXECUTION
# =============================================================================
main() {
    echo ""
    echo -e "${CYAN}╔═══════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║         AI Cover Letter Generator - Deployment Manager            ║${NC}"
    echo -e "${CYAN}╚═══════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    log "Mode: $DEPLOY_MODE"
    log "Region: $AWS_REGION"
    
    # Validate prerequisites
    validate_prerequisites
    
    # Load existing configurations
    load_existing_config
    
    if [[ "$DRY_RUN" == "true" ]]; then
        echo ""
        warn "═══════════════════════════════════════════════════════════════"
        warn "                        DRY RUN MODE                           "
        warn "═══════════════════════════════════════════════════════════════"
        echo ""
    fi
    
    # Execute based on mode
    case "$DEPLOY_MODE" in
        "all")
            # Full deployment
            deploy_backend
            update_frontend_env "$BACKEND_URL"
            deploy_frontend
            update_backend_cors "$FRONTEND_URL"
            ;;
            
        "backend-only")
            deploy_backend
            # Update frontend .env if frontend URL is known
            if [[ -n "$EXISTING_FRONTEND_URL" ]]; then
                update_backend_cors "$EXISTING_FRONTEND_URL"
            fi
            ;;
            
        "frontend-only")
            if [[ -z "$EXISTING_BACKEND_URL" ]]; then
                error "Backend URL required. Use --backend-url or deploy backend first."
                exit 1
            fi
            BACKEND_URL="$EXISTING_BACKEND_URL"
            update_frontend_env "$BACKEND_URL"
            deploy_frontend
            update_backend_cors "$FRONTEND_URL"
            ;;
            
        "update-frontend")
            update_frontend
            ;;
            
        "update-backend")
            update_backend
            ;;
            
        *)
            error "Unknown deploy mode: $DEPLOY_MODE"
            exit 1
            ;;
    esac
    
    # Display summary
    display_summary
    
    success "Deployment completed successfully! 🚀"
}

# Run main
main "$@"
