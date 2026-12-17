# GitHub Actions: an agent signs in as the workflow's job

An agent that runs in a GitHub Actions workflow (a CI step, a scheduled
report, a coding agent) uses the Hush AI gateway as its MCP server, signed in
as a Hush service agent. It proves which repository and branch it runs for
with the OIDC token GitHub issues the job, so there is no secret to store.

The service agent trusts GitHub as a generic OIDC issuer: the same works for
any platform that issues its workloads OIDC tokens.

The agent runs the `hush` CLI as its MCP server, over stdio. The CLI gets the
job's token from GitHub, exchanges it at Hush for a Hush token, and forwards
the agent's MCP requests to the gateway.

```
agent ──(stdio)──▶ hush gateway proxy ──(GitHub OIDC token)──▶ Hush ──▶ Hush token
                   hush gateway proxy ──(Bearer: Hush token)──▶ gateway
```

## Requirements

- A Hush AI gateway that GitHub's runners can reach: hosted, or on-prem with
  a public address. Self-hosted runners work the same way.
- A GitHub repository where you can add a workflow and a repository variable.
- Terraform, a Hush API key and your gateway's details (see
  [Before you start](../README.md#before-you-start)).

## Files

| File | What it is |
| ---- | ---------- |
| [`terraform/main.tf`](terraform/main.tf) | The service agent, bound to your repository's workflow on one branch, and a DeepWiki app granted to it |
| [`workflow.yml`](workflow.yml) | The workflow: installs `hush` and runs the agent, with permission to get the job's OIDC token |
| [`agent.py`](agent.py) | The agent: runs `hush gateway proxy` as its MCP server and makes one DeepWiki call through the gateway with the MCP Python SDK |

## Run it

1. **Register the agent in Hush.** Terraform creates the service agent, bound
   to the `hush-agent.yml` workflow of your repository on one branch, and
   DeepWiki (a public MCP server that needs no sign-in) on your gateway,
   granted to the agent.

   ```sh
   terraform -chdir=terraform init
   terraform -chdir=terraform apply \
     -var repository=<owner>/<name> \
     -var subject_prefix="$(gh api repos/<owner>/<name>/actions/oidc/customization/sub --jq .sub_claim_prefix)" \
     -var deployment_id=<deployment id>
   ```

   The branch is `main` unless you pass `-var branch=<branch>`.

2. **Add the workflow to your repository.** Copy
   [`workflow.yml`](workflow.yml) to `.github/workflows/hush-agent.yml`, and
   [`agent.py`](agent.py) and [`requirements.txt`](requirements.txt) to
   `hush-agent/`, on that branch. In the repository's settings, under
   Secrets and variables > Actions > Variables, set `HUSH_GATEWAY_URL` to
   `https://<gateway>/mcp`.

3. **Run it.** In the repository's Actions tab, run the `hush-agent` workflow.
   The agent step prints DeepWiki's answer, through the gateway:

   ```
   Available pages for modelcontextprotocol/python-sdk:
   - 1 Overview
   ...
   ```

## Good to know

- **The job needs `permissions: id-token: write`**, or GitHub gives it no
  OIDC token.
- **The subject names the repository and the branch**:
  `<prefix>:ref:refs/heads/<branch>`. The prefix is
  `repo:<owner>@<owner id>/<name>@<repo id>` for repositories created,
  renamed or transferred since July 2026, and `repo:<owner>/<name>` for older
  ones: GitHub's API above gives the right one. A job in an environment ends
  `:environment:<environment>` instead, and a pull request's `:pull_request`.
- **Only the one workflow file signs in**: a condition on the token's
  `workflow_ref` claim. Every workflow on the branch gets the same subject,
  including `pull_request_target` ones, which can run code from a fork.
- **The token is issued for your gateway**: `hush` asks GitHub for one whose
  audience is the gateway's issuer, which it discovers from the gateway's
  URL, and gets a new one whenever it needs one.
- **Any MCP client works**, if it passes the job's `ACTIONS_ID_TOKEN_REQUEST_URL`
  and `ACTIONS_ID_TOKEN_REQUEST_TOKEN` variables to the `hush` server it
  starts. Some clients start servers with only a few variables, as the MCP
  Python SDK does, hence `env=` in [`agent.py`](agent.py).
- **Other OIDC token sources**: `--assertion-command` takes any command that
  prints a JWT, with the gateway's issuer as `{audience}`; see
  `hush gateway proxy --help`.
- **As itself, the agent can use only apps that need no user's sign-in.**
  Grant it more apps with an assignment rule on `agent.id`.
- **`the gateway refused the workload's token`** means the job's subject or
  workflow isn't the one the agent names: check `subject_prefix` (for a new
  repository, it has the ids), the branch, and the workflow's file name.

## Clean up

```sh
terraform -chdir=terraform destroy
```

Then remove the workflow and the variable from your repository.
