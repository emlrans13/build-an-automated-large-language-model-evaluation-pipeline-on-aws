#!/bin/bash

# Enhanced setup script with better error handling and permission checks

set -e  # Exit on any error

echo "=== LLM Evaluation Pipeline Setup ==="

# Check if region parameter is passed
if [ -n "$AWS_DEFAULT_REGION" ]; then
  echo "AWS_DEFAULT_REGION is set, using $AWS_DEFAULT_REGION for the AWS region"
  REGION=$AWS_DEFAULT_REGION
else
  REGION=$(aws configure get region)
  echo "AWS_DEFAULT_REGION is not set, use $REGION for the aws region"
fi

# Get account ID and region
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
echo "Account ID: $ACCOUNT_ID"
echo "Region: $REGION"

# Function to check if user has required permissions
check_permissions() {
    echo "Checking required permissions..."
    
    # Check Bedrock Agent permissions
    if aws bedrock-agent list-knowledge-bases --region $REGION >/dev/null 2>&1; then
        echo "✅ Bedrock Agent permissions: OK"
        BEDROCK_AGENT_PERMS=true
    else
        echo "❌ Bedrock Agent permissions: MISSING"
        echo "   You need bedrock-agent:* permissions"
        BEDROCK_AGENT_PERMS=false
    fi
    
    # Check S3 permissions
    if aws s3 ls >/dev/null 2>&1; then
        echo "✅ S3 permissions: OK"
    else
        echo "❌ S3 permissions: MISSING"
        exit 1
    fi
    
    # Check CloudFormation permissions
    if aws cloudformation list-stacks --region $REGION >/dev/null 2>&1; then
        echo "✅ CloudFormation permissions: OK"
    else
        echo "❌ CloudFormation permissions: MISSING"
        exit 1
    fi
}

# Check permissions before proceeding
check_permissions

# Bucket name
BUCKET="eval-$ACCOUNT_ID-$REGION"

# Check if bucket exists
if ! aws s3api head-bucket --bucket $BUCKET --region $REGION 1>/dev/null 2>/dev/null; then
  # Bucket does not exist, create it
  echo "Creating bucket $BUCKET..."
  aws s3 mb s3://$BUCKET --region $REGION
else
  echo "Bucket $BUCKET already exists, using the bucket"
fi

echo "=== Building Lambda Packages ==="

# Build custom resource package
cd custom_resource
echo "Building custom resource package..."
pip install -r requirements.txt -t package
cd package
cp ../lambda_function.py .
zip -r ../lambda_function.zip .
cd ..
rm -rf package
echo "Lambda function package created: custom_resource/lambda_function.zip"
aws s3 cp lambda_function.zip s3://$BUCKET/custom_resource/lambda_function.zip
rm lambda_function.zip
cd ..

# Build llmeter sample package
cd llmetersample
echo "Building llmeter sample package..."
pip install -r requirements.txt -t package
cd package
cp ../lambda_function.py .
zip -r ../lambda_function.zip .
cd ..
rm -rf package
echo "Lambda function package created: llmetersample/lambda_function.zip"
aws s3 cp lambda_function.zip s3://$BUCKET/llmetersample/lambda_function.zip
rm lambda_function.zip
cd ..

# Export bucket name as environment variable
export EVAL_PIPELINE_BUCKET=$BUCKET

# Build main lambda package
echo "Building main lambda package..."
zip_file_name="lambda_extra_package.zip"
if [ -f "$zip_file_name" ]; then
    echo "$zip_file_name already exists, skipping the zip command"
else
    mkdir packages
    pip install --platform manylinux2014_x86_64 --target ./packages -r requirements_lambda.txt --only-binary=:all:
    cd packages
    zip -r ../$zip_file_name .
    cd ..
    rm -rf packages
fi

echo "uploading lambda extra package to s3..."
aws s3 cp $zip_file_name s3://$BUCKET/$zip_file_name --region $REGION
rm -rf $zip_file_name

echo "=== SAM Deployment ==="

# sam build
echo "sam build..."
sam build

# sam package
echo "sam package..."
sam package --s3-bucket $BUCKET --output-template-file packaged.yaml --region $REGION

# Check if stack exists and is in ROLLBACK_COMPLETE state
STACK_STATUS=$(aws cloudformation describe-stacks --stack-name llm-evaluation-stack --region $REGION --query 'Stacks[0].StackStatus' --output text 2>/dev/null || echo "DOES_NOT_EXIST")

if [ "$STACK_STATUS" = "ROLLBACK_COMPLETE" ]; then
    echo "⚠️  Stack is in ROLLBACK_COMPLETE state. Deleting and recreating..."
    aws cloudformation delete-stack --stack-name llm-evaluation-stack --region $REGION
    echo "Waiting for stack deletion to complete..."
    aws cloudformation wait stack-delete-complete --stack-name llm-evaluation-stack --region $REGION
    echo "✅ Stack deleted successfully"
elif [ "$STACK_STATUS" != "DOES_NOT_EXIST" ] && [ "$STACK_STATUS" != "CREATE_COMPLETE" ] && [ "$STACK_STATUS" != "UPDATE_COMPLETE" ]; then
    echo "❌ Stack is in $STACK_STATUS state. Please check the CloudFormation console and resolve any issues."
    exit 1
fi

# sam deploy
echo "sam deploy..."
sam deploy --template-file packaged.yaml --stack-name llm-evaluation-stack --capabilities CAPABILITY_NAMED_IAM --parameter-overrides TrainingURL=763104351884.dkr.ecr.$REGION.amazonaws.com/pytorch-training:2.1.0-cpu-py310 --region $REGION

echo "=== Post-Deployment Configuration ==="

# get the cloudformation output values KnowledgeBaseWithAoss and KnowledgeBaseDataSource
echo "getting the cloudformation output values..."
KNOWLEDGE_BASE_WITH_AOSS=$(aws cloudformation describe-stacks --stack-name llm-evaluation-stack --query 'Stacks[0].Outputs[?OutputKey==`KnowledgeBaseWithAoss`].OutputValue' --output text --region $REGION)
echo "KnowledgeBaseWithAoss: $KNOWLEDGE_BASE_WITH_AOSS"
KNOWLEDGE_BASE_DATA_SOURCE=$(aws cloudformation describe-stacks --stack-name llm-evaluation-stack --query 'Stacks[0].Outputs[?OutputKey==`KnowledgeBaseDataSource`].OutputValue' --output text --region $REGION)
echo "KnowledgeBaseDataSource: $KNOWLEDGE_BASE_DATA_SOURCE"

# Get the approximate number of items in the table
ITEM_COUNT=$(aws dynamodb describe-table --table-name SolutionTableDDB --region $REGION | jq .Table.ItemCount)

# Check if table is empty
if [ "$ITEM_COUNT" -eq "0" ]; then
  echo "Table SolutionTableDDB is empty... ingesting data"
  aws dynamodb batch-write-item --request-items file://solutionddb-data.json --region $REGION
else
  echo "Table SolutionTableDDB already contains $ITEM_COUNT items"
fi

# put the sample document to knowledge base
echo "putting sample document to knowledge base..."
aws s3 cp ../evaluation_artifacts/Amazon_SageMaker_Developer_Guide.pdf s3://bedrock-kb-$ACCOUNT_ID-$REGION/knowledgesource/

echo "=== Knowledge Base Ingestion ==="

# Check if we have Bedrock Agent permissions before attempting ingestion
if [ "$BEDROCK_AGENT_PERMS" = true ]; then
    echo "Starting knowledge base ingestion job..."
    INGESTION_JOB_ID=$(aws bedrock-agent start-ingestion-job \
        --knowledge-base-id $KNOWLEDGE_BASE_WITH_AOSS \
        --data-source-id $KNOWLEDGE_BASE_DATA_SOURCE \
        --region $REGION \
        --query 'ingestionJob.ingestionJobId' \
        --output text)
    
    echo "✅ Ingestion job started successfully!"
    echo "   Job ID: $INGESTION_JOB_ID"
    echo "   You can monitor the job in the AWS Bedrock Console"
else
    echo "⚠️  Skipping automatic ingestion job due to missing permissions"
    echo ""
    echo "To manually start the ingestion job:"
    echo "1. Go to Amazon Bedrock Console → Knowledge bases"
    echo "2. Find the 'KnowledgeBase' knowledge base"
    echo "3. Go to Data sources tab"
    echo "4. Click on 'KnowledgeBaseDataSource'"
    echo "5. Click 'Sync' to start ingestion"
    echo ""
    echo "Or run this command after adding bedrock-agent permissions:"
    echo "aws bedrock-agent start-ingestion-job \\"
    echo "  --knowledge-base-id $KNOWLEDGE_BASE_WITH_AOSS \\"
    echo "  --data-source-id $KNOWLEDGE_BASE_DATA_SOURCE \\"
    echo "  --region $REGION"
fi

echo ""
echo "=== Deployment Complete ==="
echo "✅ LLM Evaluation Pipeline deployed successfully!"
echo ""
echo "Resources created:"
echo "- Knowledge Base ID: $KNOWLEDGE_BASE_WITH_AOSS"
echo "- Data Source ID: $KNOWLEDGE_BASE_DATA_SOURCE"
echo "- S3 Bucket: bedrock-kb-$ACCOUNT_ID-$REGION"
echo "- Evaluation Bucket: $BUCKET"
echo "- DynamoDB Table: SolutionTableDDB"
echo ""
echo "Next steps:"
echo "1. Wait for knowledge base ingestion to complete (if started)"
echo "2. Go to Step Functions console to run the evaluation pipelines"
echo "3. Check the README for usage instructions"