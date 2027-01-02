# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# The module does nothing without at least one group.
check "has_autoscaling_groups" {
  assert {
    condition     = length(var.autoscaling_groups) > 0
    error_message = "No autoscaling_groups were supplied, so this module creates nothing."
  }
}

# IMDSv1 answers a plain GET, which is all that a server side request forgery can usually send.
check "instances_use_imdsv2" {
  assert {
    condition     = alltrue([for t in values(local.launch_templates) : t.metadata_options.http_tokens == "required" || t.metadata_options.http_endpoint == "disabled"])
    error_message = "A launch template has http_tokens = optional, so the metadata service of its instances answers requests without a token (IMDSv1), and the credentials of their role with them."
  }
}

# An instance keeps the volumes it started with, so this takes new instances to put right.
check "volumes_are_encrypted" {
  assert {
    condition     = alltrue(flatten([for t in values(local.launch_templates) : [t.root_block_device.encrypted, [for m in t.block_device_mappings : m.ebs.encrypted if m.ebs != null]]]))
    error_message = "A volume in a launch template has encrypted = false, so its data and its snapshots are not encrypted, unless the account has EBS encryption by default."
  }
}

# A load balancer and Session Manager reach instances at their private addresses.
check "no_public_addresses" {
  assert {
    condition     = alltrue([for t in values(local.launch_templates) : !t.associate_public_ip_address])
    error_message = "A launch template has associate_public_ip_address = true, so the internet can reach its instances wherever their security groups and route table allow. Behind a load balancer they need no public address."
  }
}

# A key pair never expires, and cannot be taken back from whoever copied the private key.
check "no_ssh_keys" {
  assert {
    condition     = alltrue([for t in values(local.launch_templates) : t.key_name == null])
    error_message = "A launch template has a key_name. A key pair does not expire, and whoever has a copy of the private key can use it on every instance of the group: Session Manager and EC2 Instance Connect need none."
  }
}

# The profile's role is what lets Systems Manager manage the instances.
check "instances_have_profiles" {
  assert {
    condition     = alltrue([for t in values(local.launch_templates) : t.role.create || t.iam_instance_profile != null])
    error_message = "A launch template has role = { create = false } and no iam_instance_profile, so Systems Manager cannot manage its instances and there is no Session Manager, unless Default Host Management Configuration is on for the account."
  }
}

# A subnet is in one Availability Zone.
check "groups_span_two_zones" {
  assert {
    condition     = alltrue([for g in values(var.autoscaling_groups) : length(concat(g.vpc_zone_identifier, g.availability_zones)) > 1])
    error_message = "A group has one subnet only, so all its instances are in one Availability Zone and stop together when that zone does. Give it subnets in two or more zones."
  }
}

# Without a refresh a change of the template looks applied, and reaches only the instances that start later.
check "groups_follow_their_template" {
  assert {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.launch_template == null || g.instance_refresh.enabled])
    error_message = "A group has instance_refresh turned off, so a change of its launch template reaches only the instances that start after it. The ones that are running keep the old version."
  }
}
