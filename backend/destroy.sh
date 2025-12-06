#!/bin/bash

# =============================================================================
# Destroy Script for FastAPI Backend EC2 Deployment
# =============================================================================
#
# This script removes ALL AWS resources created by deploy.sh for the 
# FastAPI backend application.
#
# Resources deleted:
# - EC2 Instance
# - Security Group
# - IAM Role and Instance Profile
# - ECR Repository and Images
# - Local configuration files
#
# Prerequisites:
# - .deployment-config file exists (created by deploy.sh)
# - AWS CLI configured with appropriate permissions
# =============================================================================

set -euo pipefail

# =============================================================================
# CONFIGURATION
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOYMENT_CONFIG="${SCRIPT_DIR}/.deployment-config"
LOG_FILE="${SCRIPT_DIR}/destroy.log"
ERROR_LOG="${SCRIPT_DIR}/destroy-errors.log"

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

deleted() {
    echo -e "${MAGENTA}[$(date +'%Y-%m-%d %H:%M:%S')] DELETED:${NC} $*" | tee -a "$LOG_FILE"
}

# =============================================================================
# HELP FUNCTION
# =============================================================================

show_help() {
    cat << EOF
Destroy Backend EC2 Deployment Resources

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -h, --help              Show this help message
    -f, --force             Skip confirmation prompt
    -p, --preserve-ecr      Keep ECR repository and Docker images
    -d, --dry-run           Show what would be deleted without executing
    --config FILE           Use specific .deployment-config file

EXAMPLES:
    $0                      # Interactive deletion
    $0 --dry-run            # Preview what would be deleted
    $0 --force              # Delete without confirmation
    $0 --preserve-ecr       # Keep ECR repository

EOF
}

# =============================================================================
# DEFAULT VALUES
# =============================================================================
FORCE_MODE=false
PRESERVE_ECR=false
DRY_RUN=false
CUSTOM_CONFIG=""

# =============================================================================
# PARSE COMMAND LINE ARGUMENTS
# =============================================================================
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            exit 0
            ;;
        -f|--force)
            FORCE_MODE=true
            shift
            ;;
        -p|--preserve-ecr)
            PRESERVE_ECR=true
            shift
            ;;
        -d|--dry-run)
            DRY_RUN=true
            shift
            ;;
        --config)
            CUSTOM_CONFIG="$2"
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
mkdir -p "$(dirname "$LOG_FILE")"
echo "=== Destroy started at $(date) ===" > "$LOG_FILE"
echo "=== Error log started at $(date) ===" > "$ERROR_LOG"

# =============================================================================
# LOAD DEPLOYMENT CONFIGURATION
# =============================================================================
load_deployment_config() {
    step "Loading deployment configuration..."
    
    local config_file="$DEPLOYMENT_CONFIG"
    if [[ -n "$CUSTOM_CONFIG" ]]; then
        config_file="$CUSTOM_CONFIG"
    fi
    
    if [[ ! -f "$config_file" ]]; then
        error "Deployment config not found: $config_file"
        error "Cannot destroy resources without config file."
        exit 1
    fi
    
    source "$config_file"
    
    if [[ -z "${PROJECT_NAME:-}" ]]; then
        error "PROJECT_NAME not found in config."
        exit 1
    fi
    
    # Set AWS region
    if [[ -n "${AWS_REGION:-}" ]]; then
        export AWS_DEFAULT_REGION="$AWS_REGION"
    fi
    
    log "   ✅ Loaded configuration for: $PROJECT_NAME"
    log "   Region: ${AWS_REGION:-not set}"
}

# =============================================================================
# CONFIRMATION PROMPT
# =============================================================================
confirm_deletion() {
    if [[ "$FORCE_MODE" == "true" ]]; then
        warn "Force mode enabled - skipping confirmation"
        return 0
    fi
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "Dry run mode - no resources will be deleted"
        return 0
    fi
    
    echo ""
    echo -e "${RED}╔═══════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${RED}║                    ⚠️  WARNING: DESTRUCTIVE ACTION ⚠️               ║${NC}"
    echo -e "${RED}╚═══════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo "This will PERMANENTLY DELETE the following resources:"
    echo ""
    echo "  Project:           ${PROJECT_NAME:-unknown}"
    echo ""
    echo "  🖥️  EC2 Instance:    ${INSTANCE_ID:-unknown}"
    echo "  🔑 SSH Key Pair:    ${KEY_NAME:-unknown}"
    echo "  📦 ECR Repository:  ${ECR_REPOSITORY:-unknown}"
    echo "  🔒 Security Group:  ${SG_NAME:-unknown}"
    echo "  👤 IAM Role:        ${IAM_ROLE_NAME:-unknown}"
    echo "  👤 Instance Profile: ${IAM_INSTANCE_PROFILE:-unknown}"
    echo ""
    
    if [[ "$PRESERVE_ECR" == "true" ]]; then
        echo -e "${YELLOW}  ℹ️  ECR Repository will be PRESERVED${NC}"
        echo ""
    fi
    
    echo -e "${RED}This action cannot be undone!${NC}"
    echo ""
    
    read -p "Type 'destroy' to confirm: " confirmation
    
    if [[ "$confirmation" != "destroy" ]]; then
        log "Deletion cancelled by user"
        exit 0
    fi
    
    log "User confirmed deletion"
}

# =============================================================================
# STEP 1: TERMINATE EC2 INSTANCE
# =============================================================================
delete_ec2_instance() {
    step "Step 1: Terminating EC2 instance..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would terminate EC2 instance: ${INSTANCE_ID:-unknown}"
        return 0
    fi
    
    local instance_id="${INSTANCE_ID:-}"
    
    if [[ -z "$instance_id" ]]; then
        # Try to find by name
        instance_id=$(aws ec2 describe-instances \
            --filters "Name=tag:Name,Values=${EC2_NAME:-}" "Name=instance-state-name,Values=running,stopped,pending" \
            --query 'Reservations[0].Instances[0].InstanceId' --output text 2>/dev/null) || true
    fi
    
    if [[ -n "$instance_id" && "$instance_id" != "None" ]]; then
        # Check instance state
        local state
        state=$(aws ec2 describe-instances \
            --instance-ids "$instance_id" \
            --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null) || true
        
        if [[ "$state" != "terminated" ]]; then
            log "   Terminating instance: $instance_id"
            aws ec2 terminate-instances --instance-ids "$instance_id" 2>/dev/null || true
            
            log "   Waiting for instance to terminate..."
            aws ec2 wait instance-terminated --instance-ids "$instance_id" 2>/dev/null || true
            
            deleted "EC2 Instance: $instance_id"
        else
            warn "Instance already terminated: $instance_id"
        fi
    else
        warn "EC2 instance not found"
    fi
}

# =============================================================================
# STEP 2: DELETE SSH KEY PAIR
# =============================================================================
delete_ssh_key_pair() {
    step "Step 2: Deleting SSH key pair..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete SSH key pair: ${KEY_NAME:-unknown}"
        info "[DRY RUN] Would delete local key file: ${KEY_FILE:-unknown}"
        return 0
    fi
    
    local key_name="${KEY_NAME:-}"
    local key_file="${KEY_FILE:-}"
    
    # Try to construct key name from project name if not set
    if [[ -z "$key_name" && -n "${PROJECT_NAME:-}" ]]; then
        key_name="backend-key-${PROJECT_NAME##*-}"
    fi
    
    # Delete key pair from AWS
    if [[ -n "$key_name" ]]; then
        if aws ec2 describe-key-pairs --key-names "$key_name" &>/dev/null; then
            aws ec2 delete-key-pair --key-name "$key_name" 2>/dev/null || true
            deleted "SSH Key Pair: $key_name"
        else
            warn "SSH key pair not found in AWS: $key_name"
        fi
    else
        warn "SSH key pair name not found in config"
    fi
    
    # Delete local key file
    if [[ -z "$key_file" && -n "$key_name" ]]; then
        key_file="${SCRIPT_DIR}/${key_name}.pem"
    fi
    
    if [[ -n "$key_file" && -f "$key_file" ]]; then
        rm -f "$key_file"
        deleted "Local key file: $key_file"
    elif [[ -n "$key_file" ]]; then
        warn "Local key file not found: $key_file"
    fi
}

# =============================================================================
# STEP 3: DELETE SECURITY GROUP
# =============================================================================
delete_security_group() {
    step "Step 3: Deleting security group..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete security group: ${SG_ID:-unknown}"
        return 0
    fi
    
    local sg_id="${SG_ID:-}"
    
    if [[ -z "$sg_id" ]]; then
        # Try to find by name
        sg_id=$(aws ec2 describe-security-groups \
            --filters "Name=group-name,Values=${SG_NAME:-}" \
            --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null) || true
    fi
    
    if [[ -n "$sg_id" && "$sg_id" != "None" ]]; then
        # Wait a bit for instance ENIs to be released
        log "   Waiting for network interfaces to be released..."
        sleep 15
        
        local retry=0
        while [[ $retry -lt 5 ]]; do
            if aws ec2 delete-security-group --group-id "$sg_id" 2>/dev/null; then
                deleted "Security Group: $sg_id"
                break
            fi
            ((retry++))
            warn "Retry $retry: Security group still in use, waiting..."
            sleep 10
        done
        
        if [[ $retry -eq 5 ]]; then
            warn "Could not delete security group. It may still be attached to resources."
        fi
    else
        warn "Security group not found"
    fi
}

# =============================================================================
# STEP 4: DELETE IAM ROLE AND INSTANCE PROFILE
# =============================================================================
delete_iam_resources() {
    step "Step 4: Deleting IAM role and instance profile..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete IAM role: ${IAM_ROLE_NAME:-unknown}"
        info "[DRY RUN] Would delete instance profile: ${IAM_INSTANCE_PROFILE:-unknown}"
        return 0
    fi
    
    local role_name="${IAM_ROLE_NAME:-}"
    local profile_name="${IAM_INSTANCE_PROFILE:-}"
    
    # Remove role from instance profile first
    if [[ -n "$profile_name" && -n "$role_name" ]]; then
        if aws iam get-instance-profile --instance-profile-name "$profile_name" &>/dev/null; then
            aws iam remove-role-from-instance-profile \
                --instance-profile-name "$profile_name" \
                --role-name "$role_name" 2>/dev/null || true
        fi
    fi
    
    # Delete instance profile
    if [[ -n "$profile_name" ]]; then
        if aws iam get-instance-profile --instance-profile-name "$profile_name" &>/dev/null; then
            aws iam delete-instance-profile --instance-profile-name "$profile_name" 2>/dev/null || true
            deleted "IAM Instance Profile: $profile_name"
        else
            warn "Instance profile not found: $profile_name"
        fi
    fi
    
    # Delete IAM role
    if [[ -n "$role_name" ]]; then
        if aws iam get-role --role-name "$role_name" &>/dev/null; then
            # Detach policies
            local policies
            policies=$(aws iam list-attached-role-policies \
                --role-name "$role_name" \
                --query 'AttachedPolicies[*].PolicyArn' --output text 2>/dev/null) || true
            
            for policy_arn in $policies; do
                aws iam detach-role-policy --role-name "$role_name" --policy-arn "$policy_arn" 2>/dev/null || true
            done
            
            # Delete inline policies
            local inline_policies
            inline_policies=$(aws iam list-role-policies \
                --role-name "$role_name" \
                --query 'PolicyNames[*]' --output text 2>/dev/null) || true
            
            for policy_name in $inline_policies; do
                aws iam delete-role-policy --role-name "$role_name" --policy-name "$policy_name" 2>/dev/null || true
            done
            
            # Delete role
            aws iam delete-role --role-name "$role_name" 2>/dev/null || true
            deleted "IAM Role: $role_name"
        else
            warn "IAM role not found: $role_name"
        fi
    fi
}

# =============================================================================
# STEP 5: DELETE ECR REPOSITORY
# =============================================================================
delete_ecr_repository() {
    step "Step 5: Deleting ECR repository..."
    
    if [[ "$PRESERVE_ECR" == "true" ]]; then
        info "Preserving ECR repository as requested"
        return 0
    fi
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete ECR repository: ${ECR_REPOSITORY:-unknown}"
        return 0
    fi
    
    local repo_name="${ECR_REPOSITORY:-}"
    
    if [[ -z "$repo_name" ]]; then
        # Try to extract from ECR_URI
        if [[ -n "${ECR_URI:-}" ]]; then
            repo_name="${ECR_URI##*/}"
            repo_name="${repo_name%%:*}"
        fi
    fi
    
    if [[ -n "$repo_name" ]]; then
        if aws ecr describe-repositories --repository-names "$repo_name" &>/dev/null; then
            aws ecr delete-repository \
                --repository-name "$repo_name" \
                --force 2>/dev/null || true
            deleted "ECR Repository: $repo_name (including all images)"
        else
            warn "ECR repository not found: $repo_name"
        fi
    else
        warn "ECR repository name not found in config"
    fi
}

# =============================================================================
# STEP 6: CLEAN UP LOCAL FILES
# =============================================================================
cleanup_local_files() {
    step "Step 6: Cleaning up local files..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete local config files"
        return 0
    fi
    
    if [[ -f "$DEPLOYMENT_CONFIG" ]]; then
        rm -f "$DEPLOYMENT_CONFIG"
        deleted "Local file: .deployment-config"
    fi
    
    log "   ℹ️  Log files preserved for reference:"
    log "      - $LOG_FILE"
    log "      - $ERROR_LOG"
}

# =============================================================================
# DISPLAY SUMMARY
# =============================================================================
display_summary() {
    echo ""
    echo -e "${GREEN}╔═══════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║                    DESTRUCTION COMPLETE                           ║${NC}"
    echo -e "${GREEN}╚═══════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo "Project: ${PROJECT_NAME:-unknown}"
    echo "Region:  ${AWS_REGION:-unknown}"
    echo ""
    echo "Resources deleted:"
    echo "  ✅ EC2 Instance"
    echo "  ✅ SSH Key Pair"
    echo "  ✅ Security Group"
    echo "  ✅ IAM Role and Instance Profile"
    if [[ "$PRESERVE_ECR" == "true" ]]; then
        echo "  ⏭️  ECR Repository (preserved)"
    else
        echo "  ✅ ECR Repository and Images"
    fi
    echo "  ✅ Local Configuration Files"
    echo ""
    echo "Logs saved to:"
    echo "  - $LOG_FILE"
    echo "  - $ERROR_LOG"
    echo ""
    
    if [[ "$DRY_RUN" == "true" ]]; then
        echo -e "${YELLOW}This was a DRY RUN - no resources were actually deleted.${NC}"
        echo ""
    fi
}

# =============================================================================
# MAIN EXECUTION
# =============================================================================
main() {
    log "╔═══════════════════════════════════════════════════════════════════╗"
    log "║           Destroy Backend EC2 Deployment                          ║"
    log "╚═══════════════════════════════════════════════════════════════════╝"
    log ""
    
    # Load configuration
    load_deployment_config
    
    # Confirm deletion
    confirm_deletion
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log ""
        log "═══════════════════════════════════════════════════════════════════"
        log "                        DRY RUN MODE"
        log "═══════════════════════════════════════════════════════════════════"
        log ""
    fi
    
    # Delete resources in reverse order
    delete_ec2_instance
    delete_ssh_key_pair
    delete_security_group
    delete_iam_resources
    delete_ecr_repository
    cleanup_local_files
    
    # Display summary
    display_summary
    
    log "✅ All backend resources destroyed!"
}

# Execute main
main "$@"
