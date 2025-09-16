#!/bin/bash

echo "=== Verifying AWS Managed Policies ==="

POLICIES=(
    "arn:aws:iam::aws:policy/AmazonSageMakerFullAccess"
    "arn:aws:iam::aws:policy/AmazonS3FullAccess"
    "arn:aws:iam::aws:policy/AmazonBedrockFullAccess"
    "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
)

for policy in "${POLICIES[@]}"; do
    if aws iam get-policy --policy-arn "$policy" >/dev/null 2>&1; then
        echo "✅ $policy - EXISTS"
    else
        echo "❌ $policy - NOT FOUND"
    fi
done

echo ""
echo "=== Checking Problematic Policy ==="
PROBLEMATIC_POLICY="arn:aws:iam::aws:policy/service-role/AmazonSageMakerServiceCatalogProductsExecutionRole"
if aws iam get-policy --policy-arn "$PROBLEMATIC_POLICY" >/dev/null 2>&1; then
    echo "⚠️  $PROBLEMATIC_POLICY - EXISTS (but was causing issues)"
else
    echo "❌ $PROBLEMATIC_POLICY - NOT FOUND (this was the problem!)"
fi

echo ""
echo "Template has been fixed by removing the problematic policy."