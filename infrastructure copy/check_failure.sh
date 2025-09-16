#!/bin/bash

REGION=${AWS_DEFAULT_REGION:-us-east-1}
STACK_NAME="llm-evaluation-stack"

echo "=== CloudFormation Failure Analysis ==="
echo "Region: $REGION"
echo "Stack: $STACK_NAME"
echo ""

# Get CREATE_FAILED events (the actual failures, not rollback deletions)
echo "=== Resources that FAILED to CREATE ==="
aws cloudformation describe-stack-events --stack-name $STACK_NAME --region $REGION \
  --query 'StackEvents[?ResourceStatus==`CREATE_FAILED`].{Time:Timestamp,Resource:LogicalResourceId,Type:ResourceType,Reason:ResourceStatusReason}' \
  --output table

echo ""
echo "=== All Stack Events (Most Recent First) ==="
aws cloudformation describe-stack-events --stack-name $STACK_NAME --region $REGION \
  --query 'StackEvents[:20].{Time:Timestamp,Resource:LogicalResourceId,Status:ResourceStatus,Reason:ResourceStatusReason}' \
  --output table

echo ""
echo "=== Checking Bedrock Model Access ==="
TITAN_MODELS=$(aws bedrock list-foundation-models --region $REGION --query 'modelSummaries[?contains(modelId, `titan-embed`)].modelId' --output text 2>/dev/null || echo "ERROR")
CLAUDE_MODELS=$(aws bedrock list-foundation-models --region $REGION --query 'modelSummaries[?contains(modelId, `claude`)].modelId' --output text 2>/dev/null || echo "ERROR")

if [ "$TITAN_MODELS" = "ERROR" ]; then
    echo "❌ Cannot access Bedrock models - check permissions or region"
elif [ -z "$TITAN_MODELS" ]; then
    echo "❌ No Titan embedding models available - request access in Bedrock console"
else
    echo "✅ Titan models available: $TITAN_MODELS"
fi

if [ "$CLAUDE_MODELS" = "ERROR" ]; then
    echo "❌ Cannot access Bedrock models - check permissions or region"
elif [ -z "$CLAUDE_MODELS" ]; then
    echo "❌ No Claude models available - request access in Bedrock console"
else
    echo "✅ Claude models available: $CLAUDE_MODELS"
fi

echo ""
echo "=== Checking OpenSearch Serverless ==="
COLLECTIONS=$(aws opensearchserverless list-collections --region $REGION --query 'collectionSummaries[?name==`knowledgebasecollection`].name' --output text 2>/dev/null || echo "ERROR")

if [ "$COLLECTIONS" = "ERROR" ]; then
    echo "❌ Cannot access OpenSearch Serverless - check permissions or region"
elif [ -n "$COLLECTIONS" ]; then
    echo "⚠️  Collection 'knowledgebasecollection' already exists - this might cause conflicts"
else
    echo "✅ OpenSearch Serverless accessible, no naming conflicts"
fi

echo ""
echo "=== Recommended Actions ==="
echo "1. Check the CREATE_FAILED resources above for specific error messages"
echo "2. If Bedrock models are missing, go to Bedrock Console → Model Access"
echo "3. If OpenSearch collection exists, delete it or change the name in template"
echo "4. Try deploying in us-west-2 region for better service availability"
echo "5. Ensure you have admin permissions or all required service permissions"