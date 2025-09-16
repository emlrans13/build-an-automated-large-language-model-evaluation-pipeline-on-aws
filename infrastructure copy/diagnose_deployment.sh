#!/bin/bash

echo "=== CloudFormation Deployment Diagnostics ==="

REGION=${AWS_DEFAULT_REGION:-us-east-1}
STACK_NAME="llm-evaluation-stack"

# Check current stack status
echo "Checking stack status..."
STACK_STATUS=$(aws cloudformation describe-stacks --stack-name $STACK_NAME --region $REGION --query 'Stacks[0].StackStatus' --output text 2>/dev/null || echo "DOES_NOT_EXIST")
echo "Current stack status: $STACK_STATUS"

if [ "$STACK_STATUS" != "DOES_NOT_EXIST" ]; then
    echo ""
    echo "=== Failed Resources ==="
    aws cloudformation describe-stack-events --stack-name $STACK_NAME --region $REGION \
        --query 'StackEvents[?ResourceStatus==`CREATE_FAILED`].{Time:Timestamp,Resource:LogicalResourceId,Type:ResourceType,Reason:ResourceStatusReason}' \
        --output table

    echo ""
    echo "=== Recent Stack Events (Last 10) ==="
    aws cloudformation describe-stack-events --stack-name $STACK_NAME --region $REGION \
        --query 'StackEvents[:10].{Time:Timestamp,Resource:LogicalResourceId,Status:ResourceStatus,Reason:ResourceStatusReason}' \
        --output table
fi

echo ""
echo "=== Checking Prerequisites ==="

# Check if required services are available in region
echo "Checking service availability in $REGION..."

# Check Bedrock
if aws bedrock list-foundation-models --region $REGION >/dev/null 2>&1; then
    echo "✅ Bedrock: Available"
else
    echo "❌ Bedrock: Not available or no permissions"
fi

# Check OpenSearch Serverless
if aws opensearchserverless list-collections --region $REGION >/dev/null 2>&1; then
    echo "✅ OpenSearch Serverless: Available"
else
    echo "❌ OpenSearch Serverless: Not available or no permissions"
fi

# Check SageMaker
if aws sagemaker list-domains --region $REGION >/dev/null 2>&1; then
    echo "✅ SageMaker: Available"
else
    echo "❌ SageMaker: Not available or no permissions"
fi

# Check Step Functions
if aws stepfunctions list-state-machines --region $REGION >/dev/null 2>&1; then
    echo "✅ Step Functions: Available"
else
    echo "❌ Step Functions: Not available or no permissions"
fi

echo ""
echo "=== Checking Resource Limits ==="

# Check VPC limits
VPC_COUNT=$(aws ec2 describe-vpcs --region $REGION --query 'length(Vpcs)' --output text)
echo "Current VPCs: $VPC_COUNT/5 (default limit)"

# Check IAM role limits
ROLE_COUNT=$(aws iam list-roles --query 'length(Roles)' --output text)
echo "Current IAM roles: $ROLE_COUNT/1000 (default limit)"

echo ""
echo "=== Common Issues and Solutions ==="
echo "1. Service not available in region: Try us-east-1 or us-west-2"
echo "2. Missing permissions: Ensure you have admin access or required service permissions"
echo "3. Resource limits: Check if you've hit AWS service limits"
echo "4. Bedrock model access: Ensure you have access to required foundation models"
echo "5. OpenSearch Serverless: This is a newer service, ensure it's available in your region"

echo ""
echo "=== Recommended Actions ==="
if [ "$STACK_STATUS" = "ROLLBACK_COMPLETE" ] || [ "$STACK_STATUS" = "CREATE_FAILED" ]; then
    echo "1. Delete the failed stack:"
    echo "   aws cloudformation delete-stack --stack-name $STACK_NAME --region $REGION"
    echo ""
    echo "2. Wait for deletion:"
    echo "   aws cloudformation wait stack-delete-complete --stack-name $STACK_NAME --region $REGION"
    echo ""
    echo "3. Check the failed resources above and resolve issues"
    echo ""
    echo "4. Try deploying again with the setup script"
fi