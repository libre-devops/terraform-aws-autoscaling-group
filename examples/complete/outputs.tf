output "launch_template_latest_versions" {
  description = "Map of group name to the number of the latest version of its launch template."
  value       = module.autoscaling_group.launch_template_latest_versions
}

output "load_balancer_dns_name" {
  description = "Name of the load balancer, which resolves to its private addresses."
  value       = module.lb.dns_names[local.lb_name]
}

output "names" {
  description = "Map of group name to name, which is what the aws autoscaling commands take."
  value       = module.autoscaling_group.names
}

output "operator_role_name" {
  description = "Name of the role that may open a shell on the instances and do nothing else."
  value       = module.operator_role.names[local.operator_role]
}

output "parameter_name" {
  description = "Name of the parameter that the instances' role may read."
  value       = local.settings_name
}

output "role_names" {
  description = "Map of group name to the name of the role of its instances."
  value       = module.autoscaling_group.role_names
}

output "security_group_id" {
  description = "Id of the instances' security group."
  value       = module.security_group.ids[local.group_name]
}

output "session_commands" {
  description = "Map of group name to the command that opens a shell on one of its instances."
  value       = module.autoscaling_group.session_commands
}

output "target_group_arn" {
  description = "ARN of the target group that the instances are registered in."
  value       = module.lb.target_group_arns[local.target_group_name]
  sensitive   = true
}
