variable "name" {
  description = "Prefix for every resource this module makes. Change it to run two copies in one AWS account."
  type        = string
  default     = "passaround"
}

variable "names" {
  description = "Exact names for resources, for a setup that already exists under other names. Anything left out is made from var.name."
  type = object({
    talks_table   = optional(string)
    signups_table = optional(string)
    logos_table   = optional(string)
    ticket_secret = optional(string)
    role          = optional(string)
    role_policy   = optional(string)
    function      = optional(string)
    layer         = optional(string)
    api           = optional(string)
  })
  default = {}
}

variable "google_client_id" {
  description = "OAuth 2.0 Web client ID from Google Cloud, for signing in on the manager page"
  type        = string
}

variable "allowed_emails" {
  description = "Owners: Google accounts that may always host talks. Keep the real list out of the repo."
  type        = list(string)
  sensitive   = true

  validation {
    condition     = length(var.allowed_emails) > 0
    error_message = "Set at least one allowed email, or nobody can read the lists."
  }
}

variable "cors_origins" {
  description = "Sites allowed to call the API from a browser, such as https://talks.example.com"
  type        = list(string)
}

variable "throttle_rate" {
  description = "Steady requests per second across the whole API (HTTP APIs throttle per stage, not per caller)"
  type        = number
  default     = 10
}

variable "throttle_burst" {
  description = "Requests allowed in a burst above the steady rate; sized for a room submitting in the same minute"
  type        = number
  default     = 50
}

variable "deps_layer_dir" {
  description = "Folder that api/build_layer.sh filled. Run it before plan."
  type        = string
  default     = null
}

# ------------------------------------------------------------------ optional

variable "members_table_name" {
  description = "Optional DynamoDB table of invited hosts (key: email; fields tools, sub, disabled, tokens_after). Leave null and only allowed_emails can host."
  type        = string
  default     = null
}

variable "member_tool" {
  description = "The word a member's tools list must hold to host talks"
  type        = string
  default     = "passaround"
}

variable "session_secret_parameter" {
  description = "Optional SSM SecureString (made by hand, 32+ characters) that signs 30-day sign-ins. Leave null and people sign in with Google per tab."
  type        = string
  default     = null
}

variable "session" {
  description = "Issuer, audience and response header of the 30-day sign-in, to share one session with other tools"
  type = object({
    issuer   = optional(string, "passaround")
    audience = optional(string, "passaround")
    header   = optional(string, "X-Passaround-Session")
  })
  default = {}
}

variable "log_retention_days" {
  description = "How long the lambda's logs are kept. Emails are never logged."
  type        = number
  default     = 30
}
