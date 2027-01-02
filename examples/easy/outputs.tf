output "names" {
  description = "Map of group name to name, which is what the aws autoscaling commands take."
  value       = module.autoscaling_group.names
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
