terraform {
  required_providers {
    hush = {
      source  = "hushsecurity/hush"
      version = "~> 1.28"
    }
  }
}

# Credentials come from HUSH_API_KEY_ID and HUSH_API_KEY_SECRET.
provider "hush" {}

variable "repository" {
  description = "The GitHub repository whose workflow runs the agent (owner/name)"
  type        = string
}

variable "subject_prefix" {
  description = "The repository's OIDC subject prefix: gh api repos/<owner>/<name>/actions/oidc/customization/sub --jq .sub_claim_prefix"
  type        = string
}

variable "branch" {
  description = "The branch the workflow runs on"
  type        = string
  default     = "main"
}

variable "deployment_id" {
  description = "The gateway's deployment id (dep-...)"
  type        = string
}

# The agent, bound to one workflow of the repository, on one branch: it signs
# in with the job's GitHub OIDC token. Any OIDC issuer works the same way.
resource "hush_service_agent" "example" {
  name = "github-actions-agent"

  oidc {
    issuer = "https://token.actions.githubusercontent.com"
    # GitHub's subject for a job on a branch (in an environment, it ends
    # :environment:<environment> instead).
    subject = "${var.subject_prefix}:ref:refs/heads/${var.branch}"

    # Only this workflow file: other workflows on the branch get the same
    # subject, pull_request_target ones too, which can run a fork's code.
    conditions {
      claim = ["workflow_ref"]
      value = "${var.repository}/.github/workflows/hush-agent.yml@refs/heads/${var.branch}"
    }
  }
}

# DeepWiki's public MCP server. It needs no sign-in, so the agent can use it
# as itself. Its tools are listed as read, which the gateway allows.
resource "hush_custom_mcp_application" "deepwiki" {
  name         = "deepwiki-github-actions-agent"
  display_name = "DeepWiki (github-actions-agent example)"

  url {
    url = "https://mcp.deepwiki.com/mcp"
  }

  tool {
    name = "read_wiki_structure"
    type = "read"
  }
  tool {
    name = "read_wiki_contents"
    type = "read"
  }
  tool {
    name = "ask_wiki_question"
    type = "read"
  }
}

# DeepWiki on the gateway, granted to the agent.
resource "hush_mcp_application" "deepwiki" {
  app_catalog_id = hush_custom_mcp_application.deepwiki.app_catalog_id
  display_name   = hush_custom_mcp_application.deepwiki.display_name
  deployment_ids = [var.deployment_id]

  assignment {
    condition {
      match {
        source   = "agent"
        property = "id"
        op       = "eq"
        value    = hush_service_agent.example.id
      }
    }
  }
}

output "agent_id" {
  description = "Grant more apps to the agent with an assignment rule on agent.id = this."
  value       = hush_service_agent.example.id
}
