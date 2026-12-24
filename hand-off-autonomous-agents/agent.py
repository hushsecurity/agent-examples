"""Two agents working on their own, with no user: the planner hands work to the
researcher, which calls the Hush AI gateway, all in one Hush session.

1. The planner signs in with its AWS token, which starts a session.
2. To pass the work on, it exchanges its Hush token for a hand-off token
   addressed to the researcher (`resource` = the researcher's resource).
3. The researcher exchanges the hand-off token for its own Hush token, instead
   of signing in separately, so it joins the planner's session. It calls the
   gateway with that token, and with its own access.

Both agents run in this script, each as its own IAM role, to keep it short. In
practice they're separate services, and the planner sends the hand-off token
with its request to the researcher.
"""

import asyncio
import base64
import functools
import json
import os
import sys

import boto3
import httpx2
from mcp import ClientSession
from mcp.client.streamable_http import create_mcp_http_client, streamable_http_client

GATEWAY_URL = os.environ["HUSH_GATEWAY_URL"]  # https://<gateway>/mcp
REGION = os.environ.get("AWS_REGION", "us-east-1")
PLANNER_ROLE = os.environ["PLANNER_ROLE_ARN"]
RESEARCHER_ROLE = os.environ["RESEARCHER_ROLE_ARN"]
RESEARCHER_RESOURCE = os.environ["RESEARCHER_RESOURCE"]
# The app terraform/ creates: a custom app is named "custom-<its name>".
DEEPWIKI_APP = "custom-deepwiki-hand-off-autonomous"


@functools.cache
def discover() -> tuple[str, str]:
    """The gateway's issuer and Hush's token endpoint, found the standard MCP
    way: the gateway names its issuer, whose metadata names the endpoint."""
    base = GATEWAY_URL.removesuffix("/mcp")
    resource = httpx2.get(f"{base}/.well-known/oauth-protected-resource/mcp").raise_for_status().json()
    issuer = resource["authorization_servers"][0]
    metadata = httpx2.get(f"{issuer}/.well-known/oauth-authorization-server").raise_for_status().json()
    return issuer, metadata["token_endpoint"]


def sts(**credentials):
    return boto3.client(
        "sts", region_name=REGION, endpoint_url=f"https://sts.{REGION}.amazonaws.com", **credentials
    )


def aws_token(role_arn: str) -> str:
    """An AWS-signed token for the role, issued for the gateway. An agent
    already running as its role skips assume_role."""
    creds = sts().assume_role(RoleArn=role_arn, RoleSessionName="hush-example")["Credentials"]
    return sts(
        aws_access_key_id=creds["AccessKeyId"],
        aws_secret_access_key=creds["SecretAccessKey"],
        aws_session_token=creds["SessionToken"],
    ).get_web_identity_token(
        Audience=[discover()[0]], SigningAlgorithm="RS256", DurationSeconds=300
    )["WebIdentityToken"]


def hush_token(role_arn: str, **grant: str) -> str:
    """A Hush token for the agent signing in as `role_arn`."""
    resp = httpx2.post(
        discover()[1],
        data={
            **grant,
            "client_assertion_type": "urn:ietf:params:oauth:client-assertion-type:jwt-bearer",
            "client_assertion": aws_token(role_arn),
        },
    )
    if resp.status_code != 200:
        sys.exit(f"Hush refused ({resp.status_code}): {resp.text}")
    return resp.json()["access_token"]


def sign_in(role_arn: str) -> str:
    """The agent's own token, in a new session."""
    return hush_token(role_arn, grant_type="client_credentials")


def exchange(role_arn: str, subject_token: str, resource: str | None = None) -> str:
    """The agent's token in the session of `subject_token`; with `resource`
    naming another agent, a hand-off token for that agent."""
    return hush_token(
        role_arn,
        grant_type="urn:ietf:params:oauth:grant-type:token-exchange",
        subject_token=subject_token,
        subject_token_type="urn:ietf:params:oauth:token-type:access_token",
        **({"resource": resource} if resource else {}),
    )


def show(name: str, token: str):
    """Prints who the token names and its session, unverified."""
    payload = token.split(".")[1]
    claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
    print(f"{name}: agent {claims['sub']}, session {claims['sid']}")


async def call_gateway(token: str):
    """One DeepWiki call through the gateway, as the researcher."""
    http = create_mcp_http_client(headers={"Authorization": f"Bearer {token}"})
    async with http, streamable_http_client(GATEWAY_URL, http_client=http) as (read, write):
        async with ClientSession(read, write) as gateway:
            await gateway.initialize()
            found = await gateway.call_tool(
                "hush_search_tools", {"app": DEEPWIKI_APP, "query": "read_wiki_structure"}
            )
            tool = json.loads(found.content[0].text)["tools"][0]["name"]
            result = await gateway.call_tool(
                "hush_call_tool",
                {"name": tool, "arguments": {"repoName": "modelcontextprotocol/python-sdk"}},
            )
            print(result.content[0].text[:300])


def main():
    # The planner: its own token, then a hand-off token for the researcher.
    planner_token = sign_in(PLANNER_ROLE)
    show("planner", planner_token)
    hand_off_token = exchange(PLANNER_ROLE, planner_token, resource=RESEARCHER_RESOURCE)

    # The researcher: its own token, from the hand-off token.
    researcher_token = exchange(RESEARCHER_ROLE, hand_off_token)
    show("researcher", researcher_token)

    asyncio.run(call_gateway(researcher_token))


if __name__ == "__main__":
    main()
