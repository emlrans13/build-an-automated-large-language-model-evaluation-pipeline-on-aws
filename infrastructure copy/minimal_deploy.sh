#!/bin/bash

echo "=== Minimal LLM Evaluation Deployment ==="

REGION=${AWS_DEFAULT_REGION:-us-west-2}
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

echo "Deploying minimal stack in region: $REGION"

# Create a minimal template with just the essential components
cat > minimal-template.yaml << 'EOF'
AWSTemplateFormatVersion: '2010-09-09'
Transform: AWS::Serverless-2016-10-31
Description: Minimal LLM Evaluation Stack

Resources:
  # S3 Bucket for evaluation data
  EvaluationBucket:
    Type: AWS::S3::Bucket
    Properties:
      BucketName: !Sub 'llm-evaluation-minimal-${AWS::AccountId}-${AWS::Region}'

  # DynamoDB table for results
  ResultsTable:
    Type: AWS::DynamoDB::Table
    Properties:
      TableName: SolutionTableDDB
      AttributeDefinitions:
        - AttributeName: id
          AttributeType: S
      KeySchema:
        - AttributeName: id
          KeyType: HASH
      BillingMode: PAY_PER_REQUEST

Outputs:
  EvaluationBucket:
    Description: S3 bucket for evaluation data
    Value: !Ref EvaluationBucket
    Export:
      Name: !Sub "${AWS::StackName}-EvaluationBucket"
      
  ResultsTable:
    Description: DynamoDB table for results
    Value: !Ref ResultsTable
    Export:
      Name: !Sub "${AWS::StackName}-ResultsTable"
EOF

# Deploy minimal stack
echo "Deploying minimal stack..."
aws cloudformation deploy \
  --template-file minimal-template.yaml \
  --stack-name llm-evaluation-minimal \
  --region $REGION \
  --capabilities CAPABILITY_IAM

if [ $? -eq 0 ]; then
    echo "✅ Minimal stack deployed successfully!"
    echo ""
    echo "Resources created:"
    aws cloudformation describe-stacks --stack-name llm-evaluation-minimal --region $REGION --query 'Stacks[0].Outputs'
    
    echo ""
    echo "Next steps:"
    echo "1. This minimal deployment proves your permissions work"
    echo "2. You can now try the full deployment or debug specific components"
    echo "3. To clean up: aws cloudformation delete-stack --stack-name llm-evaluation-minimal --region $REGION"
else
    echo "❌ Even minimal deployment failed. Check your basic AWS permissions."
fi

# Clean up
rm minimal-template.yaml