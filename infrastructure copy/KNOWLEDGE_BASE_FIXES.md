# Knowledge Base Configuration Fixes

## Issues Found and Fixed

### 1. **Storage Configuration Property Names** ❌→✅
**Problem**: Wrong property casing in OpenSearch Serverless configuration
```yaml
# WRONG (was causing validation errors)
OpensearchServerlessConfiguration:
  CollectionArn: !GetAtt Collection.Arn
  VectorIndexName: !Ref IndexName
  FieldMapping:
    VectorField: "index"
    TextField: "AMAZON_BEDROCK_TEXT_CHUNK"
    MetadataField: "AMAZON_BEDROCK_METADATA"

# FIXED (correct property names)
opensearchServerlessConfiguration:
  collectionArn: !GetAtt Collection.Arn
  vectorIndexName: !Ref IndexName
  fieldMapping:
    vectorField: "bedrock-knowledge-base-default-vector"
    textField: "AMAZON_BEDROCK_TEXT_CHUNK"
    metadataField: "AMAZON_BEDROCK_METADATA"
```

### 2. **Wrong Vector Field Name** ❌→✅
**Problem**: Used generic `"index"` instead of Bedrock's expected vector field name
```yaml
# WRONG
vectorField: "index"

# FIXED
vectorField: "bedrock-knowledge-base-default-vector"
```

### 3. **Outdated Embedding Model** ❌→✅
**Problem**: Used deprecated `titan-embed-text-v1` instead of current `titan-embed-text-v2:0`

**Fixed in multiple locations:**
- Knowledge Base configuration
- VectorIndex custom resource
- Lambda environment variables
- IAM policy resource ARNs

```yaml
# WRONG
EmbeddingModelArn: "arn:aws:bedrock:${AWS::Region}::foundation-model/amazon.titan-embed-text-v1"

# FIXED
EmbeddingModelArn: "arn:aws:bedrock:${AWS::Region}::foundation-model/amazon.titan-embed-text-v2:0"
```

## Root Cause Analysis

The original template was based on an older version of the Bedrock Knowledge Base API that had:
1. Different property naming conventions (PascalCase vs camelCase)
2. Different default vector field names
3. Older embedding model versions

## Validation

The fixes align with the working configuration from `GenAIOpsBedrockGuidance/infrastructure/lib/bedrock-stack.ts` which uses:
- Correct camelCase property names
- Standard Bedrock vector field names
- Current embedding model versions

## Testing

After these fixes, the Knowledge Base should deploy successfully. The configuration now matches AWS Bedrock's current API requirements and follows best practices.

## Next Steps

1. Clean up the failed stack:
   ```bash
   aws cloudformation delete-stack --stack-name llm-evaluation-stack --region us-east-1
   aws cloudformation wait stack-delete-complete --stack-name llm-evaluation-stack --region us-east-1
   ```

2. Deploy with fixed template:
   ```bash
   ./setup_fixed.sh
   ```

3. Monitor the Knowledge Base creation in CloudFormation console

## Additional Notes

- The template now uses `amazon.titan-embed-text-v2:0` which provides better embedding quality
- All property names follow AWS CloudFormation's current camelCase convention
- Vector field mapping uses Bedrock's standard field names for compatibility