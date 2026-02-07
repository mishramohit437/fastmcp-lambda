# AWS Lambda Deployment Guide

This guide shows how to deploy the FastMCP server to AWS Lambda using Lambda Web Adapter.

## Prerequisites

- AWS Account with appropriate permissions
- AWS CLI installed and configured
- Docker installed
- Basic understanding of AWS services

## Quick Start

### 1. Configure AWS CLI

First, configure your AWS credentials:

```bash
aws configure
```

You'll be prompted for:
- AWS Access Key ID
- AWS Secret Access Key
- Default region name (e.g., `us-east-1`, `eu-north-1`)
- Default output format (press Enter for `json`)

**To get AWS credentials:**
1. Go to IAM Console → Users → Your user
2. Create access key or use existing one
3. Save credentials securely

### 2. Deploy

Simply run the deployment script:

```bash
# Deploy with default region (eu-north-1)
./deploy_lambda.sh

# Or specify your region
AWS_REGION=us-east-1 ./deploy_lambda.sh
```

The script will:
1. Build the Docker image
2. Push to Amazon ECR
3. Create/update Lambda function
4. Create Function URL

## Architecture

```
Client Request → Lambda Function URL → Lambda Web Adapter → FastMCP Server → Response
                                              (Container)      (streamable-http)
```

### Components

| Component | Description |
|-----------|-------------|
| **ECR** | Elastic Container Registry for Docker images |
| **Lambda** | Serverless compute running the container |
| **Function URL** | Direct HTTPS endpoint for Lambda |
| **IAM Role** | Permissions for Lambda to write logs |

## What Gets Created

### ECR Repository
- **Name:** `mcp-fast-mcp` (configurable)
- **Image:** Your FastMCP server container

### Lambda Function
- **Name:** `mcp-fast-mcp` (configurable)
- **Runtime:** Python 3.12 (Container Image)
- **Memory:** 512 MB
- **Timeout:** 30 seconds
- **Architecture:** x86_64

### IAM Role
- **Name:** `lambda-mcp-fast-mcp-role` (auto-created)
- **Permissions:** Basic execution with CloudWatch logs

### Function URL
- **Auth Type:** NONE (public access)
- **URL Format:** `https://<id>.lambda-url.<region>.on.aws/`

## Configuration

### Environment Variables

Edit the top of `deploy_lambda.sh` to customize:

```bash
AWS_REGION=${AWS_REGION:-us-east-1}        # Your preferred region
ECR_REPO_NAME=mcp-fast-mcp                  # ECR repository name
LAMBDA_FUNCTION_NAME=mcp-fast-mcp            # Lambda function name
```

### Server Configuration

Edit `mcp_fast_mcp/server.py`:

```python
PORT = int(os.getenv("PORT", "8080"))       # Lambda Web Adapter default
HOST = os.getenv("HOST", "0.0.0.0")
mcp = FastMCP("mcp-fast-mcp", stateless_http=True)  # Serverless optimization
```

## Manual Deployment (Step-by-Step)

If you prefer manual deployment instead of the script:

### Step 1: Create ECR Repository

```bash
# Get your account ID
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AWS_REGION=us-east-1  # Your region

# Create repository
aws ecr create-repository \
  --repository-name mcp-fast-mcp \
  --region $AWS_REGION

# Login to ECR
aws ecr get-login-password --region $AWS_REGION | \
  docker login --username AWS --password-stdin \
  $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com
```

### Step 2: Build and Push Image

```bash
# Build image
docker build -t mcp-fast-mcp .

# Tag for ECR
docker tag mcp-fast-mcp:latest \
  $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/mcp-fast-mcp:latest

# Push to ECR
docker push $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/mcp-fast-mcp:latest
```

### Step 3: Create Lambda Function

```bash
# Create IAM role first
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
  --role-name lambda-mcp-fast-mcp-role \
  --assume-role-policy-document file://trust-policy.json \
  --query 'Role.Arn' --output text)

# Attach basic execution policy
aws iam attach-role-policy \
  --role-name lambda-mcp-fast-mcp-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole

# Wait for role to propagate
sleep 10

# Create Lambda function
aws lambda create-function \
  --function-name mcp-fast-mcp \
  --package-type Image \
  --code ImageUri=$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/mcp-fast-mcp:latest \
  --role $ROLE_ARN \
  --timeout 30 \
  --memory-size 512 \
  --region $AWS_REGION
```

### Step 4: Create Function URL

```bash
# Create Function URL
FUNCTION_URL=$(aws lambda create-function-url-config \
  --function-name mcp-fast-mcp \
  --region $AWS_REGION \
  --auth-type NONE \
  --query 'FunctionUrl' --output text)

# Add permission for public access
aws lambda add-permission \
  --function-name mcp-fast-mcp \
  --region $AWS_REGION \
  --statement-id FunctionURLAllowPublicAccess \
  --action lambda:InvokeFunctionUrl \
  --principal "*" \
  --function-url-auth-type NONE

echo "Your MCP endpoint: ${FUNCTION_URL%/}/mcp"
```

## Usage After Deployment

### Get Your Endpoint

```bash
# Get Function URL
aws lambda get-function-url-config \
  --function-name mcp-fast-mcp \
  --region <YOUR_REGION> \
  --query 'FunctionUrl' --output text
```

### Configure Claude Desktop

Add to your MCP configuration:

```json
{
  "mcpServers": {
    "mcp-fast-mcp": {
      "url": "YOUR_FUNCTION_URL/mcp",
      "transport": "streamable-http"
    }
  }
}
```

### Test the Endpoint

```bash
# Test with curl
curl -X POST "YOUR_FUNCTION_URL/mcp" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

## Available Tools

| Tool | Description |
|------|-------------|
| `hello_world` | Simple greeting tool for testing |
| `get_server_details` | Returns server environment details |
| `greet` | Greet someone by name |
| `add` | Add two numbers together |
| `multiply` | Multiply two numbers together |

## Resources

| Resource | Description |
|----------|-------------|
| `greeting://hello` | A simple greeting resource |

## Prompts

| Prompt | Description |
|--------|-------------|
| `greet_prompt` | Generate a greeting prompt for a given name |

## Troubleshooting

### "exec format error"
**Issue:** Architecture mismatch
**Solution:** Dockerfile already includes `--platform=linux/amd64` for Lambda compatibility

### "403 Forbidden" on Function URL
**Issue:** Lambda permission model
**Solutions:**
1. Wait a few minutes for permissions to propagate
2. Check Lambda resource policy exists
3. Consider using API Gateway instead (more reliable)

### Docker build fails with README.md not found
**Issue:** .dockerignore excludes *.md
**Solution:** Already fixed - *.md is commented out in .dockerignore

### Lambda function timeout
**Issue:** Cold start takes too long
**Solution:** Increase timeout in deploy script or AWS Console

## Maintenance

### Update the Deployment

```bash
# Make changes to your code
# Rebuild and redeploy
./deploy_lambda.sh
```

### View Logs

```bash
# Tail logs in real-time
aws logs tail /aws/lambda/mcp-fast-mcp --region <YOUR_REGION> --follow

# Or search for specific errors
aws logs filter-log-events \
  --log-group-name /aws/lambda/mcp-fast-mcp \
  --region <YOUR_REGION> \
  --start-time $(date -u +%s)000
```

### Update Lambda Function Code

```bash
# Build new image
docker build -t mcp-fast-mcp .

# Push to ECR
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
docker push $AWS_ACCOUNT_ID.dkr.ecr.<YOUR_REGION>.amazonaws.com/mcp-fast-mcp:latest

# Update Lambda
aws lambda update-function-code \
  --function-name mcp-fast-mcp \
  --region <YOUR_REGION> \
  --image-uri $AWS_ACCOUNT_ID.dkr.ecr.<YOUR_REGION>.amazonaws.com/mcp-fast-mcp:latest
```

## Cost Estimation

| Service | Free Tier | Paid |
|---------|-----------|------|
| Lambda Requests | 1M requests/month | $0.20 per 1M requests |
| Lambda Duration | 400K GB-seconds/month | $0.00001667/GB-second |
| Function URL | 1M requests/month | $0.20 per 1M requests |
| Data Transfer | 1GB/month | Varies by region |

**Estimated cost for 10K requests/month:** ~$0 (within free tier)

## Security Recommendations

For production deployments:

1. **Add Authentication**
   - Use API Gateway with API keys
   - Or integrate with Cognito/JWT
   - Or use AWS IAM authorization

2. **Limit Public Access**
   - Add API Gateway usage plans
   - Implement rate limiting
   - Use WAF for protection

3. **Network Security**
   - VPC isolation for private resources
   - Security group rules
   - Private API Gateway

4. **Monitoring**
   - Enable CloudWatch alarms
   - X-Ray tracing
   - AWS Config rules

## Cleanup

To remove all AWS resources:

```bash
# Delete Function URL
aws lambda delete-function-url-config \
  --function-name mcp-fast-mcp \
  --region <YOUR_REGION>

# Delete Lambda function
aws lambda delete-function \
  --function-name mcp-fast-mcp \
  --region <YOUR_REGION>

# Delete IAM role (detach policy first)
aws iam delete-role-policy \
  --role-name lambda-mcp-fast-mcp-role \
  --policy-name AWSLambdaBasicExecutionRole
aws iam delete-role \
  --role-name lambda-mcp-fast-mcp-role

# Delete ECR repository (optional - removes all images)
aws ecr delete-repository \
  --repository-name mcp-fast-mcp \
  --region <YOUR_REGION> \
  --force
```

## Additional Resources

- [FastMCP Documentation](https://github.com/jlowin/fastmcp)
- [AWS Lambda Documentation](https://docs.aws.amazon.com/lambda/)
- [Lambda Web Adapter](https://github.com/aws-samples/lambda-web-adapter)
- [MCP Protocol](https://modelcontextprotocol.io/)

---

**Need Help?** Check CloudWatch Logs or open an issue on GitHub.
