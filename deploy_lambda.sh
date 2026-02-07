#!/bin/bash
# Deploy FastMCP Server to AWS Lambda with Function URL
#
# This script deploys a FastMCP server to AWS Lambda using:
# - ECR for Docker image storage
# - Lambda with container image
# - Lambda Function URL for direct HTTP access
#
# Usage:
#   AWS_REGION=us-east-1 ./deploy_lambda.sh
#   or just:
#   ./deploy_lambda.sh  (uses default region)

set -e

# Configuration
AWS_REGION=${AWS_REGION:-eu-north-1}
ECR_REPO_NAME=mcp-fast-mcp
LAMBDA_FUNCTION_NAME=mcp-fast-mcp

echo "╔════════════════════════════════════════════════════════════════════════╗"
echo "║           FastMCP Server - AWS Lambda Deployment                        ║"
echo "╚════════════════════════════════════════════════════════════════════════╝"
echo ""

# Get AWS Account ID
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
echo "📋 Configuration:"
echo "   AWS Account: $AWS_ACCOUNT_ID"
echo "   Region: $AWS_REGION"
echo "   Lambda Function: $LAMBDA_FUNCTION_NAME"
echo ""

# Login to ECR
echo "🔐 Logging in to ECR..."
aws ecr get-login-password --region $AWS_REGION | \
  docker login --username AWS --password-stdin \
  $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

# Create ECR repository if it doesn't exist
echo ""
echo "📦 Checking ECR repository..."
aws ecr describe-repositories --repository-names $ECR_REPO_NAME --region $AWS_REGION >/dev/null 2>&1 || \
  aws ecr create-repository --repository-name $ECR_REPO_NAME --region $AWS_REGION >/dev/null 2>&1

# Build Docker image
echo "🏗️  Building Docker image..."
docker build -t $ECR_REPO_NAME:latest .

# Tag for ECR
ECR_URI=$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:latest
docker tag $ECR_REPO_NAME:latest $ECR_URI

# Push to ECR
echo "⬆️  Pushing image to ECR..."
docker push $ECR_URI

# Create or update Lambda function
echo ""
echo "⚡ Setting up Lambda function..."
if aws lambda get-function --function-name $LAMBDA_FUNCTION_NAME --region $AWS_REGION >/dev/null 2>&1; then
  echo "   Updating existing Lambda function..."
  aws lambda update-function-code \
    --function-name $LAMBDA_FUNCTION_NAME \
    --image-uri $ECR_URI \
    --region $AWS_REGION >/dev/null 2>&1
  aws lambda wait function-updated --function-name $LAMBDA_FUNCTION_NAME --region $AWS_REGION >/dev/null 2>&1
else
  echo "   Creating new Lambda function..."

  # Create IAM role if needed
  ROLE_NAME=lambda-$LAMBDA_FUNCTION_NAME-role
  if aws iam get-role --role-name $ROLE_NAME >/dev/null 2>&1; then
    ROLE_ARN=$(aws iam get-role --role-name $ROLE_NAME --query Role.Arn --output text)
  else
    echo "   Creating IAM role..."
    cat > trust-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {"Service": "lambda.amazonaws.com"},
    "Action": "sts:AssumeRole"
  }]
}
EOF
    ROLE_ARN=$(aws iam create-role \
      --role-name $ROLE_NAME \
      --assume-role-policy-document file://trust-policy.json \
      --query Role.Arn --output text)

    # Attach basic execution role
    aws iam attach-role-policy \
      --role-name $ROLE_NAME \
      --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole \
      >/dev/null 2>&1

    echo "   Waiting for role to propagate..."
    sleep 10
  fi

  aws lambda create-function \
    --function-name $LAMBDA_FUNCTION_NAME \
    --package-type Image \
    --code ImageUri=$ECR_URI \
    --role $ROLE_ARN \
    --timeout 30 \
    --memory-size 512 \
    --region $AWS_REGION >/dev/null 2>&1

  aws lambda wait function-active --function-name $LAMBDA_FUNCTION_NAME --region $AWS_REGION >/dev/null 2>&1
fi

# Setup Function URL
echo ""
echo "🌐 Setting up Lambda Function URL..."

# Check if Function URL already exists
if aws lambda get-function-url-config --function-name $LAMBDA_FUNCTION_NAME --region $AWS_REGION >/dev/null 2>&1; then
  echo "   Function URL already exists"
  FUNCTION_URL=$(aws lambda get-function-url-config \
    --function-name $LAMBDA_FUNCTION_NAME \
    --region $AWS_REGION \
    --query FunctionUrl --output text)
else
  # Create Function URL
  echo "   Creating Function URL..."
  FUNCTION_URL=$(aws lambda create-function-url-config \
    --function-name $LAMBDA_FUNCTION_NAME \
    --region $AWS_REGION \
    --auth-type NONE \
    --query FunctionUrl --output text)

  # Add permission for public access
  aws lambda add-permission \
    --function-name $LAMBDA_FUNCTION_NAME \
    --region $AWS_REGION \
    --statement-id FunctionURLAllowPublicAccess \
    --action lambda:InvokeFunctionUrl \
    --principal "*" \
    --function-url-auth-type NONE \
    >/dev/null 2>&1 || echo "   Permission already exists"
fi

MCP_ENDPOINT="${FUNCTION_URL%/}/mcp"

echo ""
echo "╔════════════════════════════════════════════════════════════════════════╗"
echo "║                    Deployment Complete! 🎉                              ║"
echo "╚════════════════════════════════════════════════════════════════════════╝"
echo ""
echo "📊 Deployment Details:"
echo "   Lambda Function: $LAMBDA_FUNCTION_NAME"
echo "   Region: $AWS_REGION"
echo ""
echo "🔗 Endpoints:"
echo "   Function URL: $FUNCTION_URL"
echo "   MCP Endpoint: $MCP_ENDPOINT"
echo ""
echo "📝 Claude Desktop Configuration:"
echo ""
echo "   {"
echo "     \"mcpServers\": {"
echo "       \"$LAMBDA_FUNCTION_NAME\": {"
echo "         \"url\": \"$MCP_ENDPOINT\","
echo "         \"transport\": \"streamable-http\""
echo "       }"
echo "     }"
echo "   }"
echo ""
echo "🧪 Test the endpoint:"
echo ""
echo "   curl -X POST \"$MCP_ENDPOINT\" \\"
echo "     -H \"Content-Type: application/json\" \\"
echo "     -H \"Accept: application/json, text/event-stream\" \\"
echo "     -d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}'"
echo ""
echo "📖 View Logs:"
echo "   aws logs tail /aws/lambda/$LAMBDA_FUNCTION_NAME --region $AWS_REGION --follow"
echo ""

# Clean up temporary files
rm -f trust-policy.json
