output "arns" {
  description = "Map of group name to ARN."
  value       = { for name, g in aws_autoscaling_group.this : name => g.arn }
}

output "assume_role_policy_json" {
  description = "Trust policy, as JSON, of the role of a group's instances: ec2.amazonaws.com may assume it. It is the same for every group. For a role of your own."
  value       = local.assume_role_policy
}

output "autoscaling_groups" {
  description = "Map of group name to the full aws_autoscaling_group resource."
  value       = aws_autoscaling_group.this
}

output "connect_policy_json" {
  description = "IAM policy, as JSON, that lets its holder open a Session Manager shell on every instance of the groups of this module, and on no other. Null without groups. It names the account."
  value       = length(var.autoscaling_groups) == 0 ? null : local.connect_policies["/"]
}

output "connect_policy_json_by_group" {
  description = "Map of group name to an IAM policy, as JSON, that lets its holder open a Session Manager shell on the instances of that group only."
  value       = { for name in keys(var.autoscaling_groups) : name => local.connect_policies[name] }
}

output "ids" {
  description = "Map of group name to id, which is the name."
  value       = { for name, g in aws_autoscaling_group.this : name => g.id }
}

output "instance_profile_names" {
  description = "Map of group name to the name or ARN of the instance profile in its launch template, made here or brought. Null for a template without one."
  value       = local.instance_profiles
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

output "role_arns" {
  description = "Map of group name to the ARN of the role that the module made for its instances. The policy of a bucket or a key takes this."
  value       = { for name, role in aws_iam_role.this : name => role.arn }
}

output "role_names" {
  description = "Map of group name to the name of the role that the module made for its instances."
  value       = { for name, role in aws_iam_role.this : name => role.name }
}

output "session_commands" {
  description = "Map of group name to the command that opens a shell on one of its instances with Session Manager. It looks up an instance that is in service. It needs the AWS CLI and its Session Manager plugin."
  value       = local.session_commands
}

output "session_manager_policy_json" {
  description = "IAM policy, as JSON, with what SSM Agent needs for Session Manager. A role that the module makes has it already. For a role of your own."
  value       = local.session_manager_policy
}
