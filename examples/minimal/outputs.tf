output "instance_profile_names" {
  description = "Map of group name to the name of the instance profile that it brought."
  value       = module.autoscaling_group.instance_profile_names
}

output "launch_template_latest_versions" {
  description = "Map of group name to the number of the latest version of its launch template."
  value       = module.autoscaling_group.launch_template_latest_versions
}

output "names" {
  description = "Map of group name to name, which is what the aws autoscaling commands take."
  value       = module.autoscaling_group.names
}
