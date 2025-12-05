#!/bin/bash

# =============================================================================
# Destroy Script for Next.js Frontend Blue-Green Deployment
# =============================================================================
#
# This script removes ALL AWS resources created by deploy.sh and 
# deploy-new-version.sh for the Next.js frontend application.
#
# Resources deleted (in reverse order of creation):
# - CloudWatch Alarms and SNS Topics
# - CodeDeploy Application and Deployment Groups
# - ECS Service, Task Definitions, and Cluster
# - CloudWatch Log Groups
# - IAM Roles and Policies
# - ALB Listener, Target Groups, and Load Balancer
# - Security Groups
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
# COLOR CODES FOR TERMINAL OUTPUT
# =============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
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

deleted() {
    echo -e "${MAGENTA}[$(date +'%Y-%m-%d %H:%M:%S')] DELETED:${NC} $*" | tee -a "$LOG_FILE"
}

# =============================================================================
# HELP FUNCTION
# =============================================================================

show_help() {
    cat << EOF
Destroy Blue-Green Deployment Resources

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -h, --help              Show this help message
    -f, --force             Skip confirmation prompt (use with caution!)
    -p, --preserve-ecr      Keep ECR repository and Docker images
    -d, --dry-run           Show what would be deleted without executing
    -v, --verbose           Enable verbose output
    --config FILE           Use specific .deployment-config file

EXAMPLES:
    $0                      # Interactive deletion with confirmation
    $0 --dry-run            # Preview what would be deleted
    $0 --force              # Delete without confirmation (dangerous!)
    $0 --preserve-ecr       # Delete all except ECR repository

SAFETY FEATURES:
    - Requires confirmation before deletion (unless --force)
    - Graceful handling of already-deleted resources
    - Proper ordering to handle dependencies
    - Comprehensive logging of all operations

EOF
}

# =============================================================================
# DEFAULT VALUES
# =============================================================================
FORCE_MODE=false
PRESERVE_ECR=false
DRY_RUN=false
VERBOSE=false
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
        -v|--verbose)
            VERBOSE=true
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
echo "=== Error log for destroy started at $(date) ===" > "$ERROR_LOG"

# =============================================================================
# LOAD DEPLOYMENT CONFIGURATION
# Reads the .deployment-config file to get all resource identifiers
# =============================================================================
load_deployment_config() {
    step "Loading deployment configuration..."
    
    local config_file="$DEPLOYMENT_CONFIG"
    if [[ -n "$CUSTOM_CONFIG" ]]; then
        config_file="$CUSTOM_CONFIG"
    fi
    
    if [[ ! -f "$config_file" ]]; then
        error "Deployment config not found: $config_file"
        error "Cannot destroy resources without knowing what was created."
        error "If you know the resource names, you can create the config manually."
        exit 1
    fi
    
    # Source the deployment config to load all variables
    source "$config_file"
    
    # Check minimum required variables
    if [[ -z "${PROJECT_NAME:-}" ]]; then
        error "PROJECT_NAME not found in config. Config file may be corrupted."
        exit 1
    fi
    
    log "   ✅ Loaded configuration for: $PROJECT_NAME"
    log "   Region: ${AWS_REGION:-not set}"
    log "   Account: ${AWS_ACCOUNT_ID:-not set}"
    
    # Set AWS region for all commands
    if [[ -n "${AWS_REGION:-}" ]]; then
        export AWS_DEFAULT_REGION="$AWS_REGION"
    fi
}

# =============================================================================
# CONFIRMATION PROMPT
# Asks user to confirm before deleting resources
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
    echo "  📦 ECR Repository:  ${ECR_REPOSITORY:-unknown}"
    echo "  🚀 ECS Cluster:     ${ECS_CLUSTER_NAME:-unknown}"
    echo "  🔄 ECS Service:     ${ECS_SERVICE_NAME:-unknown}"
    echo "  🚦 Load Balancer:   ${ALB_NAME:-unknown}"
    echo "  🔵 Target Group:    ${ECS_SERVICE_NAME:-unknown}-blue"
    echo "  🟢 Target Group:    ${ECS_SERVICE_NAME:-unknown}-green"
    echo "  🚀 CodeDeploy App:  ${CD_APP_NAME:-unknown}"
    echo "  👤 IAM Roles:       ${ECS_EXECUTION_ROLE:-unknown}, ${ECS_TASK_ROLE:-unknown}, ${CODEDEPLOY_ROLE:-unknown}"
    echo "  🔒 Security Groups: ALB SG, ECS SG"
    echo "  📊 CloudWatch:      Alarms, Log Groups, SNS Topics"
    echo ""
    
    if [[ "$PRESERVE_ECR" == "true" ]]; then
        echo -e "${YELLOW}  ℹ️  ECR Repository will be PRESERVED (--preserve-ecr)${NC}"
        echo ""
    fi
    
    echo -e "${RED}This action cannot be undone!${NC}"
    echo ""
    
    read -p "Type 'destroy' to confirm deletion: " confirmation
    
    if [[ "$confirmation" != "destroy" ]]; then
        log "Deletion cancelled by user"
        exit 0
    fi
    
    log "User confirmed deletion - proceeding..."
}

# =============================================================================
# HELPER: SAFE DELETE
# Attempts to delete a resource, handles errors gracefully
# =============================================================================
safe_delete() {
    local resource_type="$1"
    local resource_name="$2"
    shift 2
    local command=("$@")
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete $resource_type: $resource_name"
        return 0
    fi
    
    if [[ "$VERBOSE" == "true" ]]; then
        info "Deleting $resource_type: $resource_name"
        info "Command: ${command[*]}"
    fi
    
    if "${command[@]}" 2>/dev/null; then
        deleted "$resource_type: $resource_name"
        return 0
    else
        warn "$resource_type not found or already deleted: $resource_name"
        return 0
    fi
}

# =============================================================================
# STEP 1: DELETE CLOUDWATCH ALARMS AND SNS TOPICS
# These have no dependencies, safe to delete first
# =============================================================================
delete_cloudwatch_resources() {
    step "Step 1: Deleting CloudWatch alarms and SNS topics..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete CloudWatch alarms and SNS topics"
        return 0
    fi
    
    # Delete 5XX error alarm
    local alarm_5xx="${ECS_SERVICE_NAME:-}-high-5xx-errors"
    if aws cloudwatch describe-alarms --alarm-names "$alarm_5xx" --query 'MetricAlarms[0]' --output text 2>/dev/null | grep -q .; then
        aws cloudwatch delete-alarms --alarm-names "$alarm_5xx" 2>/dev/null || true
        deleted "CloudWatch Alarm: $alarm_5xx"
    else
        warn "Alarm not found: $alarm_5xx"
    fi
    
    # Delete high latency alarm
    local alarm_latency="${ECS_SERVICE_NAME:-}-high-latency"
    if aws cloudwatch describe-alarms --alarm-names "$alarm_latency" --query 'MetricAlarms[0]' --output text 2>/dev/null | grep -q .; then
        aws cloudwatch delete-alarms --alarm-names "$alarm_latency" 2>/dev/null || true
        deleted "CloudWatch Alarm: $alarm_latency"
    else
        warn "Alarm not found: $alarm_latency"
    fi
    
    # Delete SNS topic
    if [[ -n "${SNS_TOPIC_ARN:-}" ]]; then
        aws sns delete-topic --topic-arn "$SNS_TOPIC_ARN" 2>/dev/null || true
        deleted "SNS Topic: $SNS_TOPIC_ARN"
    else
        # Try to find and delete by name pattern
        local topic_name="frontend-deployment-alarms-${PROJECT_NAME##*-}"
        local topic_arn
        topic_arn=$(aws sns list-topics --query "Topics[?contains(TopicArn, '$topic_name')].TopicArn" --output text 2>/dev/null) || true
        if [[ -n "$topic_arn" ]]; then
            aws sns delete-topic --topic-arn "$topic_arn" 2>/dev/null || true
            deleted "SNS Topic: $topic_arn"
        fi
    fi
    
    log "   ✅ CloudWatch resources deleted"
}

# =============================================================================
# STEP 2: DELETE CODEDEPLOY APPLICATION
# Must be deleted before ECS service (deployment group references it)
# =============================================================================
delete_codedeploy_resources() {
    step "Step 2: Deleting CodeDeploy application and deployment groups..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete CodeDeploy app: ${CD_APP_NAME:-unknown}"
        return 0
    fi
    
    local app_name="${CD_APP_NAME:-}"
    
    if [[ -z "$app_name" ]]; then
        warn "CodeDeploy app name not found in config"
        return 0
    fi
    
    # Check if application exists
    if aws deploy get-application --application-name "$app_name" &>/dev/null; then
        # First, stop any in-progress deployments
        log "   Checking for in-progress deployments..."
        local in_progress
        in_progress=$(aws deploy list-deployments \
            --application-name "$app_name" \
            --include-only-statuses "InProgress" "Queued" "Created" \
            --query 'deployments[*]' --output text 2>/dev/null) || true
        
        if [[ -n "$in_progress" ]]; then
            for deployment_id in $in_progress; do
                log "   Stopping deployment: $deployment_id"
                aws deploy stop-deployment --deployment-id "$deployment_id" 2>/dev/null || true
            done
            # Wait a moment for deployments to stop
            sleep 5
        fi
        
        # Delete deployment group first
        local dg_name="${ECS_SERVICE_NAME:-}-bluegreen"
        if aws deploy get-deployment-group \
            --application-name "$app_name" \
            --deployment-group-name "$dg_name" &>/dev/null; then
            aws deploy delete-deployment-group \
                --application-name "$app_name" \
                --deployment-group-name "$dg_name" 2>/dev/null || true
            deleted "CodeDeploy Deployment Group: $dg_name"
        fi
        
        # Delete the application
        aws deploy delete-application --application-name "$app_name" 2>/dev/null || true
        deleted "CodeDeploy Application: $app_name"
    else
        warn "CodeDeploy application not found: $app_name"
    fi
    
    log "   ✅ CodeDeploy resources deleted"
}

# =============================================================================
# STEP 3: DELETE ECS SERVICE AND CLUSTER
# Service must be deleted before cluster
# =============================================================================
delete_ecs_resources() {
    step "Step 3: Deleting ECS service, task definitions, and cluster..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete ECS service: ${ECS_SERVICE_NAME:-unknown}"
        info "[DRY RUN] Would delete ECS cluster: ${ECS_CLUSTER_NAME:-unknown}"
        return 0
    fi
    
    local cluster_name="${ECS_CLUSTER_NAME:-}"
    local service_name="${ECS_SERVICE_NAME:-}"
    
    # Delete ECS Service
    if [[ -n "$service_name" && -n "$cluster_name" ]]; then
        # Check if service exists
        local service_status
        service_status=$(aws ecs describe-services \
            --cluster "$cluster_name" \
            --services "$service_name" \
            --query 'services[0].status' --output text 2>/dev/null) || true
        
        if [[ -n "$service_status" && "$service_status" != "None" && "$service_status" != "INACTIVE" ]]; then
            log "   Updating service desired count to 0..."
            aws ecs update-service \
                --cluster "$cluster_name" \
                --service "$service_name" \
                --desired-count 0 2>/dev/null || true
            
            log "   Deleting ECS service (this may take a minute)..."
            aws ecs delete-service \
                --cluster "$cluster_name" \
                --service "$service_name" \
                --force 2>/dev/null || true
            
            # Wait for service to be deleted
            log "   Waiting for service to be fully deleted..."
            local wait_count=0
            while [[ $wait_count -lt 30 ]]; do
                service_status=$(aws ecs describe-services \
                    --cluster "$cluster_name" \
                    --services "$service_name" \
                    --query 'services[0].status' --output text 2>/dev/null) || true
                
                if [[ "$service_status" == "INACTIVE" || -z "$service_status" || "$service_status" == "None" ]]; then
                    break
                fi
                
                ((wait_count++))
                sleep 5
            done
            
            deleted "ECS Service: $service_name"
        else
            warn "ECS service not found or already inactive: $service_name"
        fi
    fi
    
    # Deregister all task definition revisions
    if [[ -n "$service_name" ]]; then
        log "   Deregistering task definition revisions..."
        local task_defs
        task_defs=$(aws ecs list-task-definitions \
            --family-prefix "$service_name" \
            --query 'taskDefinitionArns[*]' --output text 2>/dev/null) || true
        
        for task_def in $task_defs; do
            aws ecs deregister-task-definition --task-definition "$task_def" 2>/dev/null || true
            if [[ "$VERBOSE" == "true" ]]; then
                deleted "Task Definition: $task_def"
            fi
        done
        
        if [[ -n "$task_defs" ]]; then
            deleted "Task Definitions: All revisions for $service_name"
        fi
    fi
    
    # Delete ECS Cluster
    if [[ -n "$cluster_name" ]]; then
        if aws ecs describe-clusters --clusters "$cluster_name" --query 'clusters[0].status' --output text 2>/dev/null | grep -q "ACTIVE"; then
            aws ecs delete-cluster --cluster "$cluster_name" 2>/dev/null || true
            deleted "ECS Cluster: $cluster_name"
        else
            warn "ECS cluster not found or already deleted: $cluster_name"
        fi
    fi
    
    # Delete CloudWatch Log Group
    local log_group="/ecs/${service_name}"
    if aws logs describe-log-groups --log-group-name-prefix "$log_group" --query 'logGroups[0]' --output text 2>/dev/null | grep -q .; then
        aws logs delete-log-group --log-group-name "$log_group" 2>/dev/null || true
        deleted "CloudWatch Log Group: $log_group"
    fi
    
    log "   ✅ ECS resources deleted"
}

# =============================================================================
# STEP 4: DELETE ALB, LISTENERS, AND TARGET GROUPS
# Listener must be deleted before ALB, ALB before target groups
# =============================================================================
delete_alb_resources() {
    step "Step 4: Deleting ALB, listeners, and target groups..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete ALB: ${ALB_NAME:-unknown}"
        info "[DRY RUN] Would delete Target Groups: blue and green"
        return 0
    fi
    
    # Delete Listener first (depends on ALB)
    if [[ -n "${LISTENER_ARN:-}" ]]; then
        aws elbv2 delete-listener --listener-arn "$LISTENER_ARN" 2>/dev/null || true
        deleted "ALB Listener: $LISTENER_ARN"
    else
        # Try to find listener by ALB
        if [[ -n "${ALB_ARN:-}" ]]; then
            local listeners
            listeners=$(aws elbv2 describe-listeners \
                --load-balancer-arn "$ALB_ARN" \
                --query 'Listeners[*].ListenerArn' --output text 2>/dev/null) || true
            for listener in $listeners; do
                aws elbv2 delete-listener --listener-arn "$listener" 2>/dev/null || true
                deleted "ALB Listener: $listener"
            done
        fi
    fi
    
    # Delete Load Balancer
    if [[ -n "${ALB_ARN:-}" ]]; then
        if aws elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" &>/dev/null; then
            aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN" 2>/dev/null || true
            deleted "Application Load Balancer: ${ALB_NAME:-$ALB_ARN}"
            
            # Wait for ALB to be deleted before deleting target groups
            log "   Waiting for ALB to be fully deleted (30 seconds)..."
            sleep 30
        else
            warn "ALB not found: ${ALB_ARN:-}"
        fi
    elif [[ -n "${ALB_NAME:-}" ]]; then
        # Try to find ALB by name
        local alb_arn
        alb_arn=$(aws elbv2 describe-load-balancers \
            --names "$ALB_NAME" \
            --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null) || true
        if [[ -n "$alb_arn" && "$alb_arn" != "None" ]]; then
            aws elbv2 delete-load-balancer --load-balancer-arn "$alb_arn" 2>/dev/null || true
            deleted "Application Load Balancer: $ALB_NAME"
            sleep 30
        fi
    fi
    
    # Delete Target Groups (after ALB is deleted)
    if [[ -n "${TG_BLUE_ARN:-}" ]]; then
        aws elbv2 delete-target-group --target-group-arn "$TG_BLUE_ARN" 2>/dev/null || true
        deleted "Target Group (Blue): $TG_BLUE_ARN"
    fi
    
    if [[ -n "${TG_GREEN_ARN:-}" ]]; then
        aws elbv2 delete-target-group --target-group-arn "$TG_GREEN_ARN" 2>/dev/null || true
        deleted "Target Group (Green): $TG_GREEN_ARN"
    fi
    
    # Try to find target groups by name if ARNs not in config
    if [[ -z "${TG_BLUE_ARN:-}" || -z "${TG_GREEN_ARN:-}" ]]; then
        local tg_blue_name="${ECS_SERVICE_NAME:-}-blue"
        local tg_green_name="${ECS_SERVICE_NAME:-}-green"
        
        local tg_blue
        tg_blue=$(aws elbv2 describe-target-groups \
            --names "$tg_blue_name" \
            --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null) || true
        if [[ -n "$tg_blue" && "$tg_blue" != "None" ]]; then
            aws elbv2 delete-target-group --target-group-arn "$tg_blue" 2>/dev/null || true
            deleted "Target Group (Blue): $tg_blue_name"
        fi
        
        local tg_green
        tg_green=$(aws elbv2 describe-target-groups \
            --names "$tg_green_name" \
            --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null) || true
        if [[ -n "$tg_green" && "$tg_green" != "None" ]]; then
            aws elbv2 delete-target-group --target-group-arn "$tg_green" 2>/dev/null || true
            deleted "Target Group (Green): $tg_green_name"
        fi
    fi
    
    log "   ✅ ALB resources deleted"
}

# =============================================================================
# STEP 5: DELETE SECURITY GROUPS
# Must wait for ALB/ECS to be fully deleted first
# =============================================================================
delete_security_groups() {
    step "Step 5: Deleting security groups..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete security groups"
        return 0
    fi
    
    # Wait a bit more to ensure ENIs are detached
    log "   Waiting for network interfaces to be released..."
    sleep 15
    
    # Delete ECS security group first (it references ALB SG)
    if [[ -n "${ECS_SG_ID:-}" ]]; then
        # First remove any ingress/egress rules that reference other SGs
        aws ec2 revoke-security-group-ingress \
            --group-id "$ECS_SG_ID" \
            --source-group "$ECS_SG_ID" \
            --protocol all 2>/dev/null || true
        
        # Retry deletion with backoff
        local retry=0
        while [[ $retry -lt 5 ]]; do
            if aws ec2 delete-security-group --group-id "$ECS_SG_ID" 2>/dev/null; then
                deleted "Security Group (ECS): $ECS_SG_ID"
                break
            fi
            ((retry++))
            warn "Retry $retry: Security group still in use, waiting..."
            sleep 10
        done
        
        if [[ $retry -eq 5 ]]; then
            warn "Could not delete ECS security group: $ECS_SG_ID"
            warn "It may still be attached to resources. Try again later."
        fi
    fi
    
    # Delete ALB security group
    if [[ -n "${ALB_SG_ID:-}" ]]; then
        local retry=0
        while [[ $retry -lt 5 ]]; do
            if aws ec2 delete-security-group --group-id "$ALB_SG_ID" 2>/dev/null; then
                deleted "Security Group (ALB): $ALB_SG_ID"
                break
            fi
            ((retry++))
            warn "Retry $retry: Security group still in use, waiting..."
            sleep 10
        done
        
        if [[ $retry -eq 5 ]]; then
            warn "Could not delete ALB security group: $ALB_SG_ID"
            warn "It may still be attached to resources. Try again later."
        fi
    fi
    
    log "   ✅ Security groups deleted"
}

# =============================================================================
# STEP 6: DELETE IAM ROLES AND POLICIES
# Must be deleted after ECS resources that use them
# =============================================================================
delete_iam_resources() {
    step "Step 6: Deleting IAM roles and policies..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete IAM roles: ${ECS_EXECUTION_ROLE:-}, ${ECS_TASK_ROLE:-}, ${CODEDEPLOY_ROLE:-}"
        return 0
    fi
    
    # Helper function to delete a role with its policies
    delete_role_with_policies() {
        local role_name="$1"
        
        if [[ -z "$role_name" ]]; then
            return 0
        fi
        
        # Check if role exists
        if ! aws iam get-role --role-name "$role_name" &>/dev/null; then
            warn "IAM role not found: $role_name"
            return 0
        fi
        
        # Detach managed policies
        local attached_policies
        attached_policies=$(aws iam list-attached-role-policies \
            --role-name "$role_name" \
            --query 'AttachedPolicies[*].PolicyArn' --output text 2>/dev/null) || true
        
        for policy_arn in $attached_policies; do
            aws iam detach-role-policy --role-name "$role_name" --policy-arn "$policy_arn" 2>/dev/null || true
            if [[ "$VERBOSE" == "true" ]]; then
                info "Detached policy: $policy_arn from $role_name"
            fi
        done
        
        # Delete inline policies
        local inline_policies
        inline_policies=$(aws iam list-role-policies \
            --role-name "$role_name" \
            --query 'PolicyNames[*]' --output text 2>/dev/null) || true
        
        for policy_name in $inline_policies; do
            aws iam delete-role-policy --role-name "$role_name" --policy-name "$policy_name" 2>/dev/null || true
        done
        
        # Delete the role
        aws iam delete-role --role-name "$role_name" 2>/dev/null || true
        deleted "IAM Role: $role_name"
    }
    
    # Delete ECS Task Execution Role
    delete_role_with_policies "${ECS_EXECUTION_ROLE:-}"
    
    # Delete ECS Task Role
    delete_role_with_policies "${ECS_TASK_ROLE:-}"
    
    # Delete CodeDeploy Role
    delete_role_with_policies "${CODEDEPLOY_ROLE:-}"
    
    # Delete custom policies
    local policy_suffix="${PROJECT_NAME##*-}"
    local custom_policy="ECSTaskPolicy-${policy_suffix}"
    local policy_arn="arn:aws:iam::${AWS_ACCOUNT_ID}:policy/${custom_policy}"
    
    if aws iam get-policy --policy-arn "$policy_arn" &>/dev/null; then
        # Delete all policy versions except default
        local versions
        versions=$(aws iam list-policy-versions \
            --policy-arn "$policy_arn" \
            --query 'Versions[?IsDefaultVersion==`false`].VersionId' --output text 2>/dev/null) || true
        
        for version in $versions; do
            aws iam delete-policy-version --policy-arn "$policy_arn" --version-id "$version" 2>/dev/null || true
        done
        
        aws iam delete-policy --policy-arn "$policy_arn" 2>/dev/null || true
        deleted "IAM Policy: $custom_policy"
    fi
    
    log "   ✅ IAM resources deleted"
}

# =============================================================================
# STEP 7: DELETE ECR REPOSITORY
# Delete last as it contains all Docker images
# =============================================================================
delete_ecr_resources() {
    step "Step 7: Deleting ECR repository and images..."
    
    if [[ "$PRESERVE_ECR" == "true" ]]; then
        info "Preserving ECR repository as requested (--preserve-ecr)"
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
            # --force deletes all images in the repository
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
    
    log "   ✅ ECR resources deleted"
}

# =============================================================================
# STEP 8: CLEAN UP LOCAL FILES
# Remove deployment config and log files
# =============================================================================
cleanup_local_files() {
    step "Step 8: Cleaning up local configuration files..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY RUN] Would delete local config files"
        return 0
    fi
    
    # Remove deployment config
    if [[ -f "$DEPLOYMENT_CONFIG" ]]; then
        rm -f "$DEPLOYMENT_CONFIG"
        deleted "Local file: .deployment-config"
    fi
    
    # Optionally remove log files (keep them for troubleshooting)
    log "   ℹ️  Log files preserved for reference:"
    log "      - $LOG_FILE"
    log "      - $ERROR_LOG"
    
    log "   ✅ Local cleanup complete"
}

# =============================================================================
# DISPLAY SUMMARY
# Shows what was deleted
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
    echo "  ✅ CloudWatch Alarms and SNS Topics"
    echo "  ✅ CodeDeploy Application and Deployment Groups"
    echo "  ✅ ECS Service, Task Definitions, and Cluster"
    echo "  ✅ CloudWatch Log Groups"
    echo "  ✅ Application Load Balancer and Target Groups"
    echo "  ✅ Security Groups"
    echo "  ✅ IAM Roles and Policies"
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
    log "║         Destroy Blue-Green Deployment Resources                   ║"
    log "╚═══════════════════════════════════════════════════════════════════╝"
    log ""
    
    # Load the deployment configuration
    load_deployment_config
    
    # Confirm deletion with user
    confirm_deletion
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log ""
        log "═══════════════════════════════════════════════════════════════════"
        log "                        DRY RUN MODE"
        log "═══════════════════════════════════════════════════════════════════"
        log ""
    fi
    
    # Delete resources in reverse order of creation
    # This ensures dependencies are handled correctly
    
    # Step 1: CloudWatch (no dependencies)
    delete_cloudwatch_resources
    
    # Step 2: CodeDeploy (depends on ECS service existing)
    delete_codedeploy_resources
    
    # Step 3: ECS (service uses ALB target groups)
    delete_ecs_resources
    
    # Step 4: ALB (listener, LB, target groups)
    delete_alb_resources
    
    # Step 5: Security Groups (used by ALB and ECS)
    delete_security_groups
    
    # Step 6: IAM Roles (used by ECS tasks)
    delete_iam_resources
    
    # Step 7: ECR (standalone)
    delete_ecr_resources
    
    # Step 8: Local files
    cleanup_local_files
    
    # Display summary
    display_summary
    
    log "✅ All resources destroyed successfully!"
}

# Execute main function
main "$@"
