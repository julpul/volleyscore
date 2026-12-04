output "app_url" {
  description = "Public URL of the app (give cloud-init ~2 minutes after apply)"
  value       = "http://${aws_instance.app.public_dns}"
}

output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.app.id
}

output "ssm_session_command" {
  description = "Open a shell on the instance (needs the Session Manager plugin locally)"
  value       = "aws ssm start-session --target ${aws_instance.app.id} --region ${var.region}"
}
