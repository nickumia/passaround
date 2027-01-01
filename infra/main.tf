# Passaround on AWS: one lambda behind an HTTP API, three DynamoDB tables,
# and a signing secret in Parameter Store. Idle, it costs nothing: tables
# bill per request, the lambda per call. See ../README.md.

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  n = {
    talks_table   = coalesce(var.names.talks_table, "${var.name}-talks")
    signups_table = coalesce(var.names.signups_table, "${var.name}-signups")
    logos_table   = coalesce(var.names.logos_table, "${var.name}-logos")
    ticket_secret = coalesce(var.names.ticket_secret, "/${var.name}/ticket-secret")
    role          = coalesce(var.names.role, "${var.name}-lambda")
    role_policy   = coalesce(var.names.role_policy, "${var.name}-lambda")
    function      = coalesce(var.names.function, "${var.name}-api")
    layer         = coalesce(var.names.layer, "${var.name}-deps")
    api           = coalesce(var.names.api, var.name)
  }
  deps_layer_dir = coalesce(var.deps_layer_dir, "${path.module}/../build/layer")
  members        = var.members_table_name != null
  sessions       = var.session_secret_parameter != null
  region         = data.aws_region.current.region
  session_secret_arn = local.sessions ? (
    "arn:aws:ssm:${local.region}:${data.aws_caller_identity.current.account_id}:parameter/${trimprefix(var.session_secret_parameter, "/")}"
  ) : null
}

# ------------------------------------------------------------------ storage
# On-demand billing: no charge while idle. server_side_encryption false means
# DynamoDB's free AWS-owned key, not "unencrypted"; true would switch to the
# AWS-managed KMS key, which bills KMS requests. PITR bills by table size,
# and these tables hold kilobytes.
#
# The tables hold hosts' talks and lists, so AWS and Terraform both refuse to
# delete them. Closing a talk deletes its items, never the table.

resource "aws_dynamodb_table" "talks" {
  name         = local.n.talks_table
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "slug"

  attribute {
    name = "slug"
    type = "S"
  }

  server_side_encryption {
    enabled = false
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_dynamodb_table" "signups" {
  name         = local.n.signups_table
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "talk"
  range_key    = "email"

  attribute {
    name = "talk"
    type = "S"
  }

  attribute {
    name = "email"
    type = "S"
  }

  server_side_encryption {
    enabled = false
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}

# A host's own logo for a talk's form, one small picture each. Apart from the
# talks, since every sign-up rewrites the talk's item.
resource "aws_dynamodb_table" "logos" {
  name         = local.n.logos_table
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "slug"

  attribute {
    name = "slug"
    type = "S"
  }

  server_side_encryption {
    enabled = false
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}

data "aws_dynamodb_table" "members" {
  count = local.members ? 1 : 0
  name  = var.members_table_name
}

# Signs the form's tickets (see api/passaround.py). It lives in Terraform's
# state, so keep that state private and encrypted. In Parameter Store, not
# the lambda's settings, which anyone who may look at the lambda can read.
resource "random_password" "ticket_secret" {
  length  = 48
  special = false
}

resource "aws_ssm_parameter" "ticket_secret" {
  name        = local.n.ticket_secret
  description = "Signs the Passaround form's tickets"
  type        = "SecureString" # under the free AWS-managed aws/ssm key
  value       = random_password.ticket_secret.result
}

# ------------------------------------------------------------------ lambda

resource "aws_iam_role" "this" {
  name = local.n.role

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "this" {
  name = local.n.role_policy
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Effect   = "Allow"
          Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
          Resource = "${aws_cloudwatch_log_group.this.arn}:*"
        },
        {
          Effect = "Allow"
          Action = [
            "dynamodb:GetItem",
            "dynamodb:PutItem",
            "dynamodb:UpdateItem",
            "dynamodb:DeleteItem",
            "dynamodb:Query",
            "dynamodb:Scan",
            "dynamodb:BatchWriteItem",
            "dynamodb:ConditionCheckItem",
          ]
          Resource = [aws_dynamodb_table.talks.arn, aws_dynamodb_table.signups.arn, aws_dynamodb_table.logos.arn]
        },
        {
          # The secrets are SecureStrings under the AWS-managed aws/ssm key,
          # which already lets this account decrypt through SSM.
          Effect   = "Allow"
          Action   = "ssm:GetParameter"
          Resource = compact([aws_ssm_parameter.ticket_secret.arn, local.session_secret_arn])
        },
      ],
      local.members ? [{
        # Read an invite, bind the Google account ID on a member's first
        # sign-in (a conditional write), and count calls. Nothing else.
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
        Resource = data.aws_dynamodb_table.members[0].arn
      }] : [],
    )
  })
}

# Made here, not by the lambda, so logs expire. Emails are never logged.
resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${local.n.function}"
  retention_in_days = var.log_retention_days
}

data "archive_file" "api" {
  type        = "zip"
  source_file = "${path.module}/../api/passaround.py"
  output_path = "${path.root}/.passaround/api.zip"
}

# PyJWT + cryptography, pinned in api/requirements.lock. Run
# api/build_layer.sh before plan. Same versions make the same zip, so a new
# layer version is published only when the lock changes.
data "archive_file" "deps" {
  type        = "zip"
  source_dir  = local.deps_layer_dir
  output_path = "${path.root}/.passaround/deps.zip"
}

resource "aws_lambda_layer_version" "deps" {
  layer_name          = local.n.layer
  description         = "PyJWT + cryptography for Passaround"
  filename            = data.archive_file.deps.output_path
  source_code_hash    = data.archive_file.deps.output_base64sha256
  compatible_runtimes = ["python3.12"]
}

resource "aws_lambda_function" "this" {
  function_name    = local.n.function
  role             = aws_iam_role.this.arn
  handler          = "passaround.lambda_handler"
  runtime          = "python3.12"
  timeout          = 15
  memory_size      = 512 # more memory is more CPU: cold starts took ~3 s at 256
  filename         = data.archive_file.api.output_path
  source_code_hash = data.archive_file.api.output_base64sha256
  layers           = [aws_lambda_layer_version.deps.arn]

  environment {
    variables = {
      TALKS_TABLE   = aws_dynamodb_table.talks.name
      SIGNUPS_TABLE = aws_dynamodb_table.signups.name
      LOGOS_TABLE   = aws_dynamodb_table.logos.name
      # A new secret version restarts the lambda, which reads it once.
      TICKET_SECRET_PARAM  = aws_ssm_parameter.ticket_secret.name
      SECRETS_VERSION      = tostring(aws_ssm_parameter.ticket_secret.version)
      GOOGLE_CLIENT_ID     = var.google_client_id
      ALLOWED_EMAILS       = join(",", var.allowed_emails)
      MEMBERS_TABLE        = local.members ? data.aws_dynamodb_table.members[0].name : ""
      MEMBER_TOOL          = var.member_tool
      SESSION_SECRET_PARAM = local.sessions ? var.session_secret_parameter : ""
      SESSION_ISSUER       = var.session.issuer
      SESSION_AUDIENCE     = var.session.audience
      SESSION_HEADER       = var.session.header
    }
  }

  depends_on = [aws_cloudwatch_log_group.this, aws_iam_role_policy.this]
}

# ------------------------------------------------------------------ API
# HTTP API: API Gateway handles CORS preflight and throttling.

resource "aws_apigatewayv2_api" "this" {
  name          = local.n.api
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins  = var.cors_origins
    allow_methods  = ["GET", "POST", "OPTIONS"]
    allow_headers  = ["content-type", "authorization"]
    expose_headers = [lower(var.session.header)]
    max_age        = 3600
  }
}

resource "aws_apigatewayv2_integration" "this" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.this.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "this" {
  for_each  = toset(["GET /signup", "POST /signup", "GET /talks", "POST /talks"])
  api_id    = aws_apigatewayv2_api.this.id
  route_key = each.key
  target    = "integrations/${aws_apigatewayv2_integration.this.id}"
}

resource "aws_apigatewayv2_stage" "this" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = var.throttle_rate
    throttling_burst_limit = var.throttle_burst
  }

  # Anything that isn't a sign-up gets a much smaller share.
  dynamic "route_settings" {
    for_each = toset(["GET /talks", "POST /talks"])
    content {
      route_key              = route_settings.value
      throttling_rate_limit  = 2
      throttling_burst_limit = 10
    }
  }

  depends_on = [aws_apigatewayv2_route.this]
}

resource "aws_lambda_permission" "this" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}
