output "arns" {
  description = "Map of group name to ARN."
  value       = { for name, g in aws_autoscaling_group.this : name => g.arn }
}

output "autoscaling_groups" {
  description = "Map of group name to the full aws_autoscaling_group resource."
  value       = aws_autoscaling_group.this
}

output "ids" {
  description = "Map of group name to id, which is the name."
  value       = { for name, g in aws_autoscaling_group.this : name => g.id }
}

output "launch_template_ids" {
  description = "Map of group name to the id of the launch template made for it."
  value       = { for name, t in aws_launch_template.this : name => t.id }
}

output "launch_template_latest_versions" {
  description = "Map of group name to the number of the latest version of the launch template made for it."
  value       = { for name, t in aws_launch_template.this : name => t.latest_version }
}

output "launch_templates" {
  description = "Map of group name to the full aws_launch_template resource. It holds the user data, which is not a place for secrets."
  value       = aws_launch_template.this
}

output "names" {
  description = "Map of group name to the name AWS gives back. This is what a deployment group, an alarm's dimension and an ECS capacity provider take."
  value       = { for name, g in aws_autoscaling_group.this : name => g.name }
}

output "policy_arns" {
  description = "Map of \"<group>/<policy>\" to the ARN of the scaling policy. This is what the alarm behind a step or simple scaling policy takes as its action."
  value       = { for key, p in aws_autoscaling_policy.this : key => p.arn }
}
