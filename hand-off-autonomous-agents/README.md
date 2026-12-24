# Hand-off between agents working on their own

Two agents with no user: a planner hands work to a researcher, which calls the
Hush AI gateway. The researcher exchanges the token it's handed instead of
signing in separately, so everything both agents do is one session in Hush's
activity log.

```
planner    ──(its AWS token)──▶ Hush ──▶ planner's token, in a new session
planner    ──(that token, resource = researcher)──▶ Hush ──▶ hand-off token
planner    ──(hand-off token)──▶ researcher
researcher ──(hand-off token)──▶ Hush ──▶ researcher's token, in the same session
researcher ──(Bearer: that token)──▶ gateway
```

To hand off a signed-in user, see [`hand-off-agents`](../hand-off-agents).

To keep the example short, both agents run in one script, each signing in as
its own AWS IAM role. In practice they're separate services, on any platform:
the token requests stay the same, only how each agent signs in changes (see
the other examples).

## Requirements

- A Hush AI gateway, hosted or on-prem, and a Hush release from late December
  2026 or later. Before it, Hush refuses the researcher's exchange with
  `invalid subject_token`.
- An AWS account with outbound identity federation turned on
  (`aws iam enable-outbound-web-identity-federation`), and AWS credentials
  that can create IAM roles and assume them.
- Terraform, a Hush API key and your gateway's details (see
  [Before you start](../README.md#before-you-start)), and Python 3.10+.

## Files

| File | What it is |
| ---- | ---------- |
| [`terraform/main.tf`](terraform/main.tf) | The two service agents and their IAM roles, and a DeepWiki app granted to the researcher |
| [`agent.py`](agent.py) | Both agents: the hand-off, then one DeepWiki call through the gateway as the researcher |

## Run it

1. **Register the agents in Hush.** Terraform creates an IAM role and a
   service agent for each, and DeepWiki (a public MCP server that needs no
   sign-in) on your gateway, granted to the researcher.

   ```sh
   export AWS_REGION=us-east-1
   export TF_VAR_deployment_id=<deployment id>
   export TF_VAR_aws_issuer=$(aws iam get-outbound-web-identity-federation-info --query IssuerIdentifier --output text)
   terraform -chdir=terraform init
   terraform -chdir=terraform apply
   ```

2. **Run it** (new IAM roles can take a few seconds to work):

   ```sh
   pip install -r requirements.txt
   export HUSH_GATEWAY_URL=https://<gateway>/mcp
   export PLANNER_ROLE_ARN=$(terraform -chdir=terraform output -raw planner_role_arn)
   export RESEARCHER_ROLE_ARN=$(terraform -chdir=terraform output -raw researcher_role_arn)
   export RESEARCHER_RESOURCE=$(terraform -chdir=terraform output -raw researcher_resource)
   python agent.py
   ```

   It prints each agent's id and session, which is the same for both, then
   DeepWiki's answer, through the gateway. In the Hush console, filter
   Activity by that session id to see the hand-off and the call together.

## Good to know

- **Exchange the hand-off token, don't sign in separately.** Signing in works
  too, but starts a new session, not linked to the planner's.
- **The researcher works with its own access.** The hand-off passes on the
  session, not the planner's apps.
- **`handed_off_by` limits who may hand work to the researcher**: here, only
  the planner. Without it, any of your agents may.
- **It can go on**: the researcher can hand work to another agent the same
  way, from its own token.
- **It works after a user, too.** An agent acting for a user can hand work to
  an agent that doesn't act for users. That agent joins the user's session,
  but gets no user and works with its own access.
- **Tokens last 5 minutes.** An agent that signs in again for a new token
  starts a new session.

## Clean up

```sh
terraform -chdir=terraform destroy
```
