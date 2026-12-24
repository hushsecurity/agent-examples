terraform {
  required_providers {
    hush = {
      source  = "hushsecurity/hush"
      version = "~> 1.42"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Credentials come from HUSH_API_KEY_ID and HUSH_API_KEY_SECRET.
provider "hush" {}

# Credentials come from your AWS environment.
provider "aws" {}

variable "aws_issuer" {
  description = "The AWS account's issuer: aws iam get-outbound-web-identity-federation-info --query IssuerIdentifier --output text"
  type        = string
}

variable "deployment_id" {
  description = "The gateway's deployment id (dep-...)"
  type        = string
}

data "aws_caller_identity" "current" {}

# Its issuer is the audience of the AWS tokens the agents sign in with.
data "hush_agent_authorization_server" "gateway" {
  deployment_id = var.deployment_id
}

# An IAM role for each agent, which you can assume to run the example. A
# deployed agent uses the role it already runs as.
resource "aws_iam_role" "agent" {
  for_each = toset(["planner", "researcher"])
  name     = "hush-example-${each.key}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = data.aws_caller_identity.current.account_id }
    }]
  })
}

# What lets a role get an AWS token, only for signing in to Hush.
resource "aws_iam_role_policy" "agent" {
  for_each = aws_iam_role.agent
  name     = "hush-sign-in"
  role     = each.value.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sts:GetWebIdentityToken"
      Resource = "*"
      Condition = {
        "ForAllValues:StringEquals" = {
          "sts:IdentityTokenAudience" = data.hush_agent_authorization_server.gateway.issuer
        }
      }
    }]
  })
}

# The two agents, each signing in as its IAM role. Neither acts for users.
resource "hush_service_agent" "planner" {
  name = "hand-off-planner-agent"

  aws_iam_role {
    issuer   = var.aws_issuer
    role_arn = aws_iam_role.agent["planner"].arn
  }
}

resource "hush_service_agent" "researcher" {
  name = "hand-off-researcher-agent"

  aws_iam_role {
    issuer   = var.aws_issuer
    role_arn = aws_iam_role.agent["researcher"].arn
  }

  # Only the planner may hand work to it. Without this, any agent may.
  handed_off_by {
    condition {
      match {
        source   = "agent"
        property = "id"
        op       = "eq"
        value    = hush_service_agent.planner.id
      }
    }
  }
}

# DeepWiki's public MCP server, for the researcher to call. Its tools are
# listed as read, which the gateway allows.
resource "hush_custom_mcp_application" "deepwiki" {
  name         = "deepwiki-hand-off-autonomous"
  display_name = "DeepWiki (hand-off-autonomous-agents example)"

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

# DeepWiki on the gateway, granted to the researcher: the agent that calls it.
# The planner needs no apps to hand work off.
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
        value    = hush_service_agent.researcher.id
      }
    }
  }
}

output "planner_role_arn" {
  value = aws_iam_role.agent["planner"].arn
}

output "researcher_role_arn" {
  value = aws_iam_role.agent["researcher"].arn
}

output "researcher_resource" {
  description = "What the planner names to hand work to the researcher."
  value       = hush_service_agent.researcher.resource
}
