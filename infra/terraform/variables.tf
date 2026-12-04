variable "region" {
  description = "AWS region"
  type        = string
  default     = "eu-north-1"
}
variable "project" {
  description = "Name used as a prefix for every resource"
  type        = string
  default     = "volleyscore"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "image" {
  description = "Container image to run"
  type        = string
  default     = "ghcr.io/julpul/volleyscore:latest"
}

variable "allowed_http_cidr" {
  description = "Who may reach the app on port 80"
  type        = string
  default     = "0.0.0.0/0"
}

variable "alert_email" {
  description = "Email for allerts"
  type        = string
  default     = ""
}

variable "monthly_budget_usd" {
  description = "Monthly cost alert threshold in USD"
  type        = number
  default     = 10
}
