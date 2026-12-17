terraform {
  required_providers {
    hush = {
      source  = "hushsecurity/hush"
      version = "~> 1.46"
    }
  }
}

# Credentials come from HUSH_API_KEY_ID and HUSH_API_KEY_SECRET.
provider "hush" {}

variable "devin_organization_id" {
  description = "Your Devin organization's id (org-...): Devin Settings > General > Organization ID"
  type        = string
}

variable "deployment_id" {
  description = "The gateway's deployment id (dep-...)"
  type        = string
}

# The agent, bound to every Devin session of your Devin organization: they
# sign in with the session's OIDC token.
resource "hush_service_agent" "example" {
  name = "devin-agent"

  devin {
    organization_id = var.devin_organization_id

    # To admit only some sessions, add conditions on the token's claims, e.g.
    # only sessions started from the API:
    # conditions {
    #   claim = ["devin_trigger"]
    #   value = "api"
    # }
  }
}

# DeepWiki's public MCP server. It needs no sign-in, so the agent can use it
# as itself. Its tools are listed as read, which the gateway allows.
resource "hush_custom_mcp_application" "deepwiki" {
  name         = "deepwiki-devin-agent"
  display_name = "DeepWiki (devin-agent example)"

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
