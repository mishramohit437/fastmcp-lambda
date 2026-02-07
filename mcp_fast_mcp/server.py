"""MCP FastMCP Server - AWS Lambda Compatible"""

import os
import socket
from fastmcp import FastMCP

# Get configuration from environment
# Lambda Web Adapter defaults to port 8080
PORT = int(os.getenv("PORT", "8080"))
HOST = os.getenv("HOST", "0.0.0.0")

# Initialize FastMCP server
# stateless_http=True is optimized for serverless environments like Lambda
mcp = FastMCP("mcp-fast-mcp", stateless_http=True)


@mcp.tool()
def hello_world(name: str = "World") -> str:
    """A simple hello world tool to verify the server is working."""
    return f"Hello {name} from your MCP server running on AWS Lambda!"


@mcp.tool()
def get_server_details() -> dict:
    """Returns technical details about the server environment."""
    return {
        "hostname": socket.gethostname(),
        "ip_address": socket.gethostbyname(socket.gethostname()),
        "environment": "AWS Lambda",
        "runtime": "Python 3.12"
    }


@mcp.tool()
def greet(name: str) -> str:
    """Greet someone by name.

    Args:
        name: The name of the person to greet

    Returns:
        A greeting message
    """
    return f"Hello, {name}!"


@mcp.tool()
def add(a: int, b: int) -> int:
    """Add two numbers together.

    Args:
        a: First number
        b: Second number

    Returns:
        The sum of a and b
    """
    return a + b


@mcp.tool()
def multiply(a: int, b: int) -> int:
    """Multiply two numbers together.

    Args:
        a: First number
        b: Second number

    Returns:
        The product of a and b
    """
    return a * b


@mcp.resource("greeting://hello")
def get_hello_greeting() -> str:
    """A simple greeting resource."""
    return "Hello! This is a resource from the MCP FastMCP server running on Lambda."


@mcp.prompt()
def greet_prompt(name: str) -> str:
    """Generate a greeting prompt for the given name.

    Args:
        name: The name to greet

    Returns:
        A prompt template for greeting
    """
    return f"Please greet {name} in a friendly and welcoming manner."


def main():
    """Main entry point for the server."""
    import sys

    # Check for command-line arguments
    if "--port" in sys.argv or "-p" in sys.argv:
        # HTTP mode
        try:
            port_idx = sys.argv.index("--port") if "--port" in sys.argv else sys.argv.index("-p")
            port = int(sys.argv[port_idx + 1]) if port_idx + 1 < len(sys.argv) else PORT
        except (ValueError, IndexError):
            port = PORT

        print(f"Starting HTTP server on {HOST}:{port}")
        # CRITICAL: Use 'streamable-http' for Lambda compatibility
        mcp.run(transport="streamable-http", host=HOST, port=port)
    elif "--stdio" in sys.argv:
        # Stdio mode for local development
        mcp.run()
    else:
        # Default: streamable-http for Lambda
        print(f"Starting streamable-http server on {HOST}:{PORT}")
        mcp.run(transport="streamable-http", host=HOST, port=PORT)


if __name__ == "__main__":
    main()
