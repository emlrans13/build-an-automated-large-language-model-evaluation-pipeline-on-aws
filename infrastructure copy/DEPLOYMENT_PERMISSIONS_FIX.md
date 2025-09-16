# Deployment Permissions Analysis & Fix

## Issue Analysis

The setup script fails at the `bedrock-agent start-ingestion-job` command because the deploying user lacks the required Bedrock Agent permissions.

## Required Permissions for Setup Script

Based on the AWS CLI commands in `setup.sh`, the deploying user needs these permissions:

### 1. Core AWS Services
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "sts:GetCallerIdentity"
      ],
      "Resource": "*"
    }
  ]
}
```

### 2. S3 Permissions
```json
{
  "Effect": "Allow",
  "Action": [
    "s3:CreateBucket",
    "s3:HeadBucket",
    "s3:PutObject",
    "s3:GetObject",
    "s3:ListBucket"
  ],
  "Resource": [
    "arn:aws:s3:::eval-*",
    "arn:aws:s3:::eval-*/*",
    "arn:aws:s3:::bedrock-kb-*",
    "arn:aws:s3:::bedrock-kb-*/*"
  ]
}
```

### 3. CloudFormation Permissions
```json
{
  "Effect": "Allow",
  "Action": [
    "cloudformation:*"
  ],
  "Resource": "*"
}
```

### 4. DynamoDB Permissions
```json
{
  "Effect": "Allow",
  "Action": [
    "dynamodb:DescribeTable",
    "dynamodb:BatchWriteItem"
  ],
  "Resource": "arn:aws:dynamodb:*:*:table/SolutionTableDDB"
}
```

### 5. **MISSING: Bedrock Agent Permissions** ⚠️
```json
{
  "Effect": "Allow",
  "Action": [
    "bedrock-agent:StartIngestionJob",
    "bedrock-agent:GetIngestionJob",
    "bedrock-agent:ListIngestionJobs",
    "bedrock-agent:StopIngestionJob",
    "bedrock-agent:GetDataSource",
    "bedrock-agent:ListDataSources",
    "bedrock-agent:GetKnowledgeBase",
    "bedrock-agent:ListKnowledgeBases"
  ],
  "Resource": "*"
}
```

### 6. SAM/CloudFormation Deployment Permissions
```json
{
  "Effect": "Allow",
  "Action": [
    "iam:*",
    "lambda:*",
    "stepfunctions:*",
    "sagemaker:*",
    "bedrock:*",
    "opensearchserverless:*",
    "athena:*",
    "glue:*",
    "logs:*",
    "events:*",
    "apigateway:*"
  ],
  "Resource": "*"
}
```

## Quick Fix Solutions

### Option 1: Add Missing Bedrock Agent Policy (Recommended)

Create and attach this policy to your user/role:

```bash
aws iam create-policy --policy-name BedrockAgentDeploymentPolicy --policy-document '{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "bedrock-agent:StartIngestionJob",
        "bedrock-agent:GetIngestionJob",
        "bedrock-agent:ListIngestionJobs",
        "bedrock-agent:StopIngestionJob",
        "bedrock-agent:GetDataSource",
        "bedrock-agent:ListDataSources",
        "bedrock-agent:GetKnowledgeBase",
        "bedrock-agent:ListKnowledgeBases"
      ],
      "Resource": "*"
    }
  ]
}'

# Attach to your user
aws iam attach-user-policy \
  --user-name YOUR_USERNAME \
  --policy-arn arn:aws:iam::116981774726:policy/BedrockAgentDeploymentPolicy
```

### Option 2: Use AWS Managed Policy

```bash
aws iam attach-user-policy \
  --user-name YOUR_USERNAME \
  --policy-arn arn:aws:iam::aws:policy/AmazonBedrockAgentFullAccess
```

### Option 3: Modify Setup Script (Alternative)

If you can't modify IAM permissions, modify the setup script to skip the ingestion job:

```bash
# Comment out the problematic line in setup.sh
# aws bedrock-agent start-ingestion-job --knowledge-base-id $KNOWLEDGE_BASE_WITH_AOSS --data-source-id $KNOWLEDGE_BASE_DATA_SOURCE --region $REGION

echo "Skipping automatic ingestion job - please run manually from AWS Console"
echo "Knowledge Base ID: $KNOWLEDGE_BASE_WITH_AOSS"
echo "Data Source ID: $KNOWLEDGE_BASE_DATA_SOURCE"
```

## Issues Found in Current Template

### 1. Knowledge Base Role Permissions ✅ CORRECT
The `KnowledgeBaseRole` has appropriate permissions:
- S3 access to the knowledge base bucket
- OpenSearch Serverless permissions
- Bedrock model access

### 2. Missing OpenSearch Serverless Permissions in Setup User ⚠️
The setup script creates OpenSearch resources but the deploying user might need:
```json
{
  "Effect": "Allow",
  "Action": [
    "aoss:*"
  ],
  "Resource": "*"
}
```

### 3. SageMaker Role Permissions ⚠️ OVERLY BROAD
Current permissions are too broad:
```yaml
ManagedPolicyArns:
  - 'arn:aws:iam::aws:policy/AmazonSageMakerFullAccess'
  - 'arn:aws:iam::aws:policy/AmazonS3FullAccess'
  - 'arn:aws:iam::aws:policy/AmazonBedrockFullAccess'
```

**Recommendation**: Use more specific permissions for production.

## Deployment Order Issues

The setup script has the correct order:
1. ✅ Create S3 buckets
2. ✅ Package and upload Lambda functions
3. ✅ SAM build/package/deploy
4. ✅ Get CloudFormation outputs
5. ✅ Populate DynamoDB
6. ✅ Upload document to S3
7. ❌ **FAILS HERE**: Start ingestion job

## Complete Fix Command

Run this to add all missing permissions:

```bash
# Create comprehensive deployment policy
aws iam create-policy --policy-name LLMEvalDeploymentPolicy --policy-document '{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "bedrock-agent:*",
        "aoss:*"
      ],
      "Resource": "*"
    }
  ]
}'

# Attach to your user
aws iam attach-user-policy \
  --user-name YOUR_USERNAME \
  --policy-arn arn:aws:iam::116981774726:policy/LLMEvalDeploymentPolicy
```

After adding these permissions, re-run the setup script and it should complete successfully.

## Manual Ingestion Alternative

If you prefer not to modify IAM permissions, you can manually start the ingestion job:

1. Go to **Amazon Bedrock Console** → **Knowledge bases**
2. Find the "KnowledgeBase" 
3. Go to **Data sources** tab
4. Click on "KnowledgeBaseDataSource"
5. Click **Sync** to start ingestion manually

The Knowledge Base ID and Data Source ID will be printed by the setup script before it fails.