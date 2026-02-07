# Step 1: Get the Lambda Adapter binary (for ARM64/aarch64)
# Use the correct architecture for Lambda
FROM --platform=linux/amd64 public.ecr.aws/awsguru/aws-lambda-adapter:0.9.1 AS adapter

# Step 2: Build the Python environment (same platform)
FROM --platform=linux/amd64 python:3.12-slim

# Copy the adapter to the required extensions folder
COPY --from=adapter /lambda-adapter /opt/extensions/lambda-adapter
RUN chmod +x /opt/extensions/lambda-adapter

WORKDIR /var/task

# Install dependencies
COPY pyproject.toml README.md ./
COPY mcp_fast_mcp/ ./mcp_fast_mcp/
RUN pip install --no-cache-dir -e .

# Configuration environment variables
ENV PORT=8080
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV HOST=0.0.0.0

# Run the server
CMD ["python", "-m", "mcp_fast_mcp.server"]
