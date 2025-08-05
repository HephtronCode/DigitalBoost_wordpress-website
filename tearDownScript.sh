#!/bin/bash

# A script to tear down the DigitalBoost WordPress project infrastructure.
# WARNING: This is a DESTRUCTIVE script.

# Stop on any error
set -e

# =======================================================================
#   CONFIGURATION - FILL THESE IN FROM YOUR DOCUMENTATION
# =======================================================================
REGION="eu-north-1"
VPC_ID="vpc-00824cf4db0ef301f"

# Component Names
ASG_NAME="DigitalBoost-WordPress-ASG"
ALB_NAME="DigitalBoost-ALB"
LAUNCH_TEMPLATE_NAME="DigitalBoost-WordPress-Template"
IAM_ROLE_NAME="DigitalBoost-EC2-Role"
DB_INSTANCE_IDENTIFIER="digitalboost-db"

# Component Unique IDs/ARNs
ALB_SG_ID="sg-0da052f681133e433"
WEBAPP_SG_ID="sg-04edcc95a5c1b4248"
DB_SG_ID="sg-09afe4d997ab568ee" # <-- PASTE YOUR DB_SG_ID HERE
EFS_ID="fs-0ecb113741173613d"
TARGET_GROUP_ARN="arn:aws:..." # <-- PASTE YOUR TARGET_GROUP_ARN HERE

# =======================================================================
#   SAFETY PROMPT
# =======================================================================
echo "🛑🛑🛑 WARNING: This script is DESTRUCTIVE. 🛑🛑🛑"
echo "It will attempt to delete the entire DigitalBoost WordPress infrastructure."
read -p "Are you absolutely sure? (Type the VPC ID '$VPC_ID' to confirm): " CONFIRMATION

if [ "$CONFIRMATION" != "$VPC_ID" ]; then
    echo "Aborting. Confirmation did not match VPC ID."
    exit 1
fi

echo "✅ Confirmation received. Proceeding with teardown..."

# =======================================================================
#   TEARDOWN LOGIC (IN STRICT REVERSE ORDER OF CREATION)
# =======================================================================

# --- 1. Delete Auto Scaling Group (ASG) and EC2 Instances ---
echo "INFO: Deleting Auto Scaling Group '$ASG_NAME'..."
# Update the ASG to have 0 instances and force deletion
aws autoscaling update-auto-scaling-group --auto-scaling-group-name $ASG_NAME --min-size 0 --max-size 0 --desired-capacity 0 --region $REGION
# Wait for instances to terminate. A longer sleep might be needed for more instances.
echo "--> Waiting for instances to terminate..."
sleep 60
aws autoscaling delete-auto-scaling-group --auto-scaling-group-name $ASG_NAME --force-delete --region $REGION || echo "ASG already deleted."
echo "SUCCESS: ASG deleted."

# --- 2. Delete Application Load Balancer (ALB) and Target Group ---
echo "INFO: Deleting Application Load Balancer '$ALB_NAME'..."
ALB_ARN=$(aws elbv2 describe-load-balancers --names $ALB_NAME --query "LoadBalancers[].LoadBalancerArn" --output text --region $REGION 2>/dev/null)
if [ -n "$ALB_ARN" ]; then
    aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN --region $REGION
    echo "--> Waiting for ALB to be deleted..."
    aws elbv2 wait load-balancers-deleted --load-balancer-arns $ALB_ARN --region $REGION
    echo "SUCCESS: ALB deleted."
else
    echo "INFO: ALB '$ALB_NAME' not found."
fi

echo "INFO: Deleting Target Group..."
aws elbv2 delete-target-group --target-group-arn $TARGET_GROUP_ARN --region $REGION || echo "Target Group already deleted."
echo "SUCCESS: Target Group deleted."

# --- 3. Delete RDS Database ---
echo "INFO: Deleting RDS instance '$DB_INSTANCE_IDENTIFIER'..."
aws rds delete-db-instance \
    --db-instance-identifier "$DB_INSTANCE_IDENTIFIER" \
    --skip-final-snapshot \
    --delete-automated-backups \
    --region $REGION
echo "--> Waiting for RDS instance to be deleted..."
aws rds wait db-instance-deleted --db-instance-identifier "$DB_INSTANCE_IDENTIFIER" --region $REGION
echo "SUCCESS: RDS instance deleted."

# --- 4. Delete EFS File System and Mount Targets ---
echo "INFO: Deleting EFS Mount Targets for $EFS_ID..."
MOUNT_TARGET_IDS=$(aws efs describe-mount-targets --file-system-id $EFS_ID --query "MountTargets[].MountTargetId" --output text --region $REGION 2>/dev/null)
if [ -n "$MOUNT_TARGET_IDS" ]; then
    for MT_ID in $MOUNT_TARGET_IDS; do
        echo "--> Deleting EFS Mount Target: $MT_ID"
        aws efs delete-mount-target --mount-target-id $MT_ID --region $REGION
    done
    echo "--> Waiting for mount targets to be deleted..."
    # Poll until the list of mount targets is empty.
    while true; do
        REMAINING_MTS=$(aws efs describe-mount-targets --file-system-id $EFS_ID --query "MountTargets[].MountTargetId" --output text --region $REGION 2>/dev/null)
        if [ -z "$REMAINING_MTS" ]; then break; fi
        echo "--> Still waiting..."
        sleep 15
    done
fi
echo "INFO: Deleting EFS File System $EFS_ID..."
aws efs delete-file-system --file-system-id $EFS_ID --region $REGION || echo "EFS already deleted."
echo "SUCCESS: EFS file system deleted."

# --- 5. Delete EC2 Launch Template ---
echo "INFO: Deleting Launch Template '$LAUNCH_TEMPLATE_NAME'..."
aws ec2 delete-launch-template --launch-template-name $LAUNCH_TEMPLATE_NAME --region $REGION || echo "Launch Template already deleted."
echo "SUCCESS: Launch Template deleted."

# --- 6. Delete IAM Role, Instance Profile, and Policies ---
echo "INFO: Detaching policies from IAM Role '$IAM_ROLE_NAME'..."
ATTACHED_POLICIES_ARNS=$(aws iam list-attached-role-policies --role-name $IAM_ROLE_NAME --query 'AttachedPolicies[].PolicyArn' --output text --region $REGION)
for POLICY_ARN in $ATTACHED_POLICIES_ARNS; do
    aws iam detach-role-policy --role-name $IAM_ROLE_NAME --policy-arn $POLICY_ARN --region $REGION
done
echo "INFO: Deleting IAM Role and Instance Profile..."
aws iam remove-role-from-instance-profile --instance-profile-name $IAM_ROLE_NAME --role-name $IAM_ROLE_NAME --region $REGION || true
aws iam delete-instance-profile --instance-profile-name $IAM_ROLE_NAME --region $REGION || true
aws iam delete-role --role-name $IAM_ROLE_NAME --region $REGION || true
echo "SUCCESS: IAM resources deleted."

# --- 7. Delete Security Groups ---
echo "INFO: Deleting project Security Groups..."
aws ec2 delete-security-group --group-id "$DB_SG_ID" --region $REGION || true
aws ec2 delete-security-group --group-id "$WEBAPP_SG_ID" --region $REGION || true
aws ec2 delete-security-group --group-id "$ALB_SG_ID" --region $REGION || true
echo "SUCCESS: Security Groups deleted."

# --- 8. Delete Network Components ---
echo "INFO: Deleting NAT Gateways in VPC $VPC_ID..."
NAT_GATEWAY_IDS=$(aws ec2 describe-nat-gateways --filter "Name=vpc-id,Values=$VPC_ID" --query "NatGateways[].NatGatewayId" --output text --region $REGION)
if [ -n "$NAT_GATEWAY_IDS" ]; then
    for NAT_ID in $NAT_GATEWAY_IDS; do
        aws ec2 delete-nat-gateway --nat-gateway-id $NAT_ID --region $REGION
        echo "--> Waiting for NAT Gateway $NAT_ID to be deleted..."
        aws ec2 wait nat-gateway-deleted --nat-gateway-ids $NAT_ID --region $REGION
    done
fi

echo "INFO: Releasing Elastic IPs from NAT Gateways..."
EIP_ALLOCATION_IDS=$(aws ec2 describe-addresses --filters "Name=domain,Values=vpc" "Name=tag:aws:cloudformation:stack-name,Values=*DigitalBoost-VPC*" --query "Addresses[].AllocationId" --output text --region $REGION)
if [ -n "$EIP_ALLOCATION_IDS" ]; then
    for EIP_ID in $EIP_ALLOCATION_IDS; do
        aws ec2 release-address --allocation-id $EIP_ID --region $REGION
    done
fi

echo "INFO: Detaching and deleting Internet Gateway..."
IGW_ID=$(aws ec2 describe-internet-gateways --filters "Name=attachment.vpc-id,Values=$VPC_ID" --query "InternetGateways[].InternetGatewayId" --output text --region $REGION)
if [ -n "$IGW_ID" ]; then
    aws ec2 detach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID --region $REGION
    aws ec2 delete-internet-gateway --internet-gateway-id $IGW_ID --region $REGION
fi

# --- 9. Delete the VPC ---
echo "INFO: Deleting VPC $VPC_ID..."
aws ec2 delete-vpc --vpc-id $VPC_ID --region $REGION
echo "✅✅✅ Teardown script finished. All resources for VPC $VPC_ID have been targeted for deletion. ✅✅✅"
