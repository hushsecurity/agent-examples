# Devin: sessions sign in with Devin's own identity

[Devin](https://devin.ai) sessions use the Hush AI gateway as an MCP server,
signed in as a Hush service agent. A session proves which Devin organization
it belongs to with an OIDC token Devin issues it, so there is no secret to
store and no one has to sign in.

The `hush` CLI runs on the session's machine as a local (stdio) MCP server.
It gets a fresh token with `devin-oidc`, exchanges it at Hush for a Hush token,
and forwards Devin's MCP requests to the gateway.

```
Devin ──(stdio)──▶ hush gateway proxy ──(Devin OIDC token)──▶ Hush ──▶ Hush token
                   hush gateway proxy ──(Bearer: Hush token)──▶ gateway
```

The agent acts as itself, for every session of your Devin organization. For
each Devin user to connect as themselves instead, add the gateway in Devin as
a remote (HTTP) MCP server with OAuth: each user then signs in to Hush once.

## Requirements

- A Hush AI gateway that Devin's cloud can reach: hosted, or on-prem with a
  public address.
- A Devin organization, and its admin rights to edit the organization's
  blueprint and MCP servers.
- Terraform, a Hush API key and your gateway's details (see
  [Before you start](../README.md#before-you-start)).

## Files

| File | What it is |
| ---- | ---------- |
| [`terraform/main.tf`](terraform/main.tf) | The service agent, bound to your Devin organization, and a DeepWiki app granted to it |
| [`blueprint.yaml`](blueprint.yaml) | The blueprint steps that give sessions `devin-oidc` and `hush` |
| [`mcp.json`](mcp.json) | The MCP server entry, to import in Devin |

## Run it

1. **Register the agent in Hush.** Terraform creates the service agent, bound
   to your Devin organization's id (in Devin: Settings > General >
   Organization ID), and DeepWiki (a public MCP server that needs no sign-in)
   on your gateway, granted to the agent.

   ```sh
   terraform -chdir=terraform init
   terraform -chdir=terraform apply \
     -var devin_organization_id=<org-...> -var deployment_id=<deployment id>
   ```

2. **Give sessions the tools.** In Devin, open Settings > Environment >
   Blueprints > Organization blueprint, add the steps in
   [`blueprint.yaml`](blueprint.yaml) to its `initialize` list, and save.
   Devin rebuilds the environment snapshot, which takes a few minutes.

3. **Add the gateway as an MCP server.** In Devin, open Customizations >
   MCPs, pick your organization as the scope, add a server with Import JSON,
   and paste [`mcp.json`](mcp.json) with your gateway's URL.

4. **Try it.** Once the snapshot is built, start a session and ask:

   > Use the hush MCP server to read the wiki structure of modelcontextprotocol/python-sdk.

   Devin calls DeepWiki through the gateway. In the Hush console, the call
   shows under the `devin-agent` agent, with agent type `devin`.

## Good to know

- **Every session of the organization signs in as this agent**, whoever
  started it. To admit only some sessions, add `conditions` on the token's
  claims (see the comment in [`terraform/main.tf`](terraform/main.tf)), e.g.
  `devin_trigger`.
- **The token is issued for your gateway**: `hush` asks `devin-oidc` for one
  whose audience is the gateway's issuer, which it discovers from the
  gateway's URL. Devin's tokens last a minute; `hush` gets a new one whenever
  it needs one.
- **`--identity devin` runs `devin-oidc token --audience <issuer>`.** For
  another token source, `--assertion-command` takes any command that prints a
  JWT; see `hush gateway proxy --help`.
- **As itself, the agent can use only apps that need no user's sign-in.**
  Grant it more apps with an assignment rule on `agent.id`.
- **`the gateway refused the workload's token`** means the token's
  organization isn't the one the agent names, or a condition didn't match.
  **`couldn't get the workload's token`** means `devin-oidc` is missing: check
  that the snapshot built with the blueprint.
  **`the gateway refused the service agent's token`** means Hush signed the
  agent in but the gateway didn't take it, e.g. the agent is disabled.

## Clean up

```sh
terraform -chdir=terraform destroy
```

Then remove the MCP server and the blueprint steps in Devin.
