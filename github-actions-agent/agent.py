"""An agent in a GitHub Actions job, calling the Hush AI gateway as the job.

The agent runs `hush gateway proxy` as its MCP server, over stdio. The proxy
gets the job's OIDC token from GitHub, exchanges it at Hush for a Hush token,
and forwards the agent's requests to the gateway: the agent has no token code.
"""

import asyncio
import json
import os

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

GATEWAY_URL = os.environ["HUSH_GATEWAY_URL"]  # https://<gateway>/mcp
# The app terraform/ creates: a custom app is named "custom-<its name>".
DEEPWIKI_APP = "custom-deepwiki-github-actions-agent"

HUSH = StdioServerParameters(
    command="hush",
    args=["gateway", "proxy", GATEWAY_URL, "--identity", "github-actions"],
    # The proxy gets the job's token with these; the SDK passes a server only a
    # few variables (PATH, HOME, ...) unless told.
    env={
        k: os.environ[k]
        for k in ("ACTIONS_ID_TOKEN_REQUEST_URL", "ACTIONS_ID_TOKEN_REQUEST_TOKEN")
        if k in os.environ  # missing without id-token: write, which hush then says
    },
)


async def main():
    async with stdio_client(HUSH) as (read, write):
        async with ClientSession(read, write) as gateway:
            await gateway.initialize()
            # One call through the gateway: find DeepWiki's tool, then run it.
            found = await gateway.call_tool(
                "hush_search_tools", {"app": DEEPWIKI_APP, "query": "read_wiki_structure"}
            )
            tool = json.loads(found.content[0].text)["tools"][0]["name"]
            result = await gateway.call_tool(
                "hush_call_tool",
                {"name": tool, "arguments": {"repoName": "modelcontextprotocol/python-sdk"}},
            )
            print(result.content[0].text[:300])


if __name__ == "__main__":
    asyncio.run(main())
