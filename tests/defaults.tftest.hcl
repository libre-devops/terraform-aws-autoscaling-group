# Plan-time tests for the module, on launch templates that bring their own instance profile. What the
# module makes for the instances is in made_for_a_group.tftest.hcl. The aws provider is mocked, so no
# credentials and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_data "aws_ami" {
    defaults = {
      root_device_name = "/dev/xvda"
    }
    override_during = plan
  }

  mock_resource "aws_launch_template" {
    defaults = {
      arn            = "arn:aws:ec2:eu-west-2:111122223333:launch-template/lt-0123456789abcdef0"
      id             = "lt-0123456789abcdef0"
      latest_version = 7
    }
    override_during = plan
  }

  mock_resource "aws_autoscaling_group" {
    defaults = {
      arn = "arn:aws:autoscaling:eu-west-2:111122223333:autoScalingGroup:01234567-89ab-cdef-0123-456789abcdef:autoScalingGroupName/asg-ldo-euw2-tst-001"
      id  = "asg-ldo-euw2-tst-001"
    }
    override_during = plan
  }

  mock_resource "aws_autoscaling_policy" {
    defaults = {
      arn = "arn:aws:autoscaling:eu-west-2:111122223333:scalingPolicy:01234567-89ab-cdef-0123-456789abcdef:autoScalingGroupName/asg-ldo-euw2-tst-001:policyName/cpu"
    }
    override_during = plan
  }
}

# Required inputs only.
run "secure_by_default" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_tokens == "required" && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_endpoint == "enabled" && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_put_response_hop_limit == 1 && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].instance_metadata_tags == "disabled" && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_protocol_ipv6 == "disabled"
    error_message = "The metadata service should take IMDSv2 only, one hop away, with no tags in it."
  }

  assert {
    condition     = length(aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings) == 1 && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].device_name == "/dev/xvda" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].encrypted == "true" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].volume_type == "gp3" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].delete_on_termination == "true"
    error_message = "The root volume should have the image's root device, and be encrypted, gp3 and deleted with the instance."
  }

  assert {
    condition     = length(aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces) == 1 && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].associate_public_ip_address == "false" && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].device_index == 0 && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].delete_on_termination == "true" && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].security_groups == toset(["sg-0123456789abcdef0"])
    error_message = "The one interface should have no public address, and the security groups."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].key_name == null && aws_launch_template.this["asg-ldo-euw2-tst-001"].user_data == null && length(aws_launch_template.this["asg-ldo-euw2-tst-001"].monitoring) == 0 && aws_launch_template.this["asg-ldo-euw2-tst-001"].disable_api_termination == false && aws_launch_template.this["asg-ldo-euw2-tst-001"].disable_api_stop == false
    error_message = "There should be no key, no user data and no detailed monitoring."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].name == "asg-ldo-euw2-tst-001" && aws_launch_template.this["asg-ldo-euw2-tst-001"].update_default_version == true && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].name == "asg-ldo-euw2-tst-001"
    error_message = "The template and the group should have the same name, and the default version should follow the latest."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].id == "lt-0123456789abcdef0" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].version == "7" && length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy) == 0
    error_message = "The group should name the latest version of its template by number."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].strategy == "Rolling" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].triggers == null && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].min_healthy_percentage == 90 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].max_healthy_percentage == 100 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].auto_rollback == false && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].skip_matching == false && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].scale_in_protected_instances == "Ignore" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].standby_instances == "Ignore"
    error_message = "A rolling instance refresh should be on, with AWS's preferences written out."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_type == "EC2" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_grace_period == 300 && length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].enabled_metrics) == 13 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].metrics_granularity == "1Minute"
    error_message = "The health checks should be those of EC2, with every group metric on."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].min_size == 1 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].max_size == 3 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].vpc_zone_identifier == toset(["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"])
    error_message = "The sizes and the subnets should be the ones given."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].default_cooldown == 300 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].max_instance_lifetime == 0 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].capacity_rebalance == false && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].protect_from_scale_in == false && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].force_delete == false && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].force_delete_warm_pool == false && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].ignore_failed_scaling_activities == false && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].termination_policies == tolist(["Default"]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].wait_for_capacity_timeout == "10m" && length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].suspended_processes) == 0
    error_message = "The defaults of AWS and of the provider should be written out."
  }

  assert {
    condition     = length(aws_autoscaling_policy.this) == 0 && length(aws_autoscaling_schedule.this) == 0 && length(aws_autoscaling_lifecycle_hook.this) == 0
    error_message = "There should be no policies, schedules or hooks."
  }
}

# LastUpdated changes at every run, so it stays out of the template.
run "tags" {
  command = plan

  variables {
    tags = { CostCentre = "1888/67", LastUpdated = "2026-01-01T00:00:00Z" }
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        tags                = { Role = "web" }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          tag_specifications     = { volume = { Disk = "yes" }, network-interface = {} }
        }
      }
    }
  }

  assert {
    condition     = { for t in aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].tag : t.key => t.value } == { CostCentre = "1888/67", LastUpdated = "2026-01-01T00:00:00Z", Name = "asg-ldo-euw2-tst-001", Role = "web" }
    error_message = "The group should have every tag."
  }

  assert {
    condition     = alltrue([for t in aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].tag : t.propagate_at_launch])
    error_message = "Every tag should reach the instances."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].tags == tomap({ CostCentre = "1888/67", Name = "asg-ldo-euw2-tst-001", Role = "web" })
    error_message = "The template should have the tags without the volatile one."
  }

  assert {
    condition     = { for s in aws_launch_template.this["asg-ldo-euw2-tst-001"].tag_specifications : s.resource_type => s.tags } == { network-interface = tomap({ CostCentre = "1888/67", Name = "asg-ldo-euw2-tst-001", Role = "web" }), volume = tomap({ CostCentre = "1888/67", Disk = "yes", Name = "asg-ldo-euw2-tst-001", Role = "web" }) }
    error_message = "The volumes should be tagged from the template, with their own tags as well."
  }
}

run "tags_all_in_the_template" {
  command = plan

  variables {
    tags                              = { CostCentre = "1888/67", LastUpdated = "2026-01-01T00:00:00Z" }
    launch_template_excluded_tag_keys = []
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].tags["LastUpdated"] == "2026-01-01T00:00:00Z" && aws_launch_template.this["asg-ldo-euw2-tst-001"].tag_specifications[0].resource_type == "volume" && aws_launch_template.this["asg-ldo-euw2-tst-001"].tag_specifications[0].tags["LastUpdated"] == "2026-01-01T00:00:00Z"
    error_message = "An empty list should leave nothing out."
  }
}

run "a_name_of_its_own" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        tags                = { Name = "web" }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].tags["Name"] == "web" && { for t in aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].tag : t.key => t.value }["Name"] == "web"
    error_message = "A Name tag given should win."
  }
}

run "template_by_id" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                = 1
        max_size                = 3
        vpc_zone_identifier     = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_id      = "lt-0fedcba9876543210"
        launch_template_version = "4"
      }
    }
  }

  assert {
    condition     = length(aws_launch_template.this) == 0 && length(data.aws_ami.this) == 0
    error_message = "No template should be made."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].id == "lt-0fedcba9876543210" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].version == "4"
    error_message = "The group should use the template and the version given."
  }
}

run "template_by_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size             = 1
        max_size             = 3
        vpc_zone_identifier  = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_name = "shared-web"
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].name == "shared-web" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].version == "$Default"
    error_message = "Without a version the group should use the default one."
  }
}

run "template_version_pinned" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                = 1
        max_size                = 3
        vpc_zone_identifier     = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_version = "3"
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].id == "lt-0123456789abcdef0" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template[0].version == "3"
    error_message = "A version given should win over the latest."
  }
}

run "mixed_instances" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        capacity_rebalance  = true
        mixed_instances_policy = {
          instances_distribution = { on_demand_base_capacity = 1, on_demand_percentage_above_base_capacity = 25, on_demand_allocation_strategy = "prioritized", spot_max_price = "0.01" }
          overrides              = [{ instance_type = "t4g.small", weighted_capacity = "2" }, { instance_type = "t3.small", weighted_capacity = "2", launch_template_specification = { launch_template_id = "lt-0aaaaaaaaaaaaaaaa", version = "2" } }]
        }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].launch_template) == 0 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].capacity_rebalance
    error_message = "The template should be named in the policy, and not on the group."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].launch_template_specification[0].launch_template_id == "lt-0123456789abcdef0" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].launch_template_specification[0].version == "7"
    error_message = "The policy should use the latest version of the template by number."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].instances_distribution[0].on_demand_base_capacity == 1 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].instances_distribution[0].on_demand_percentage_above_base_capacity == 25 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].instances_distribution[0].on_demand_allocation_strategy == "prioritized" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].instances_distribution[0].spot_allocation_strategy == "price-capacity-optimized" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].instances_distribution[0].spot_max_price == "0.01"
    error_message = "The distribution should be the one given."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[*].instance_type == tolist(["t4g.small", "t3.small"]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[*].weighted_capacity == tolist(["2", "2"]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[1].launch_template_specification[0].launch_template_id == "lt-0aaaaaaaaaaaaaaaa" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[1].launch_template_specification[0].version == "2"
    error_message = "The overrides should be in the order given."
  }
}

run "instances_by_requirements" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = {
          overrides = [{ instance_requirements = { memory_mib = { min = 2048, max = 8192 }, vcpu_count = { min = 2 }, cpu_manufacturers = ["amazon-web-services"], burstable_performance = "included", baseline_ebs_bandwidth_mbps = { min = 500 } } }]
        }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[0].instance_requirements[0].memory_mib[0].min == 2048 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[0].instance_requirements[0].memory_mib[0].max == 8192 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[0].instance_requirements[0].vcpu_count[0].min == 2 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[0].instance_requirements[0].cpu_manufacturers == toset(["amazon-web-services"]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[0].instance_requirements[0].burstable_performance == "included" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[0].instance_requirements[0].baseline_ebs_bandwidth_mbps[0].min == 500 && length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].mixed_instances_policy[0].launch_template[0].override[0].instance_requirements[0].accelerator_count) == 0
    error_message = "An override should choose types by their requirements."
  }
}

run "template_by_requirements" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          instance_requirements  = { memory_mib = { min = 2048, max = 8192 }, vcpu_count = { min = 2 }, cpu_manufacturers = ["amazon-web-services"], burstable_performance = "included", baseline_ebs_bandwidth_mbps = { min = 500 } }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_requirements[0].memory_mib[0].min == 2048 && aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_requirements[0].memory_mib[0].max == 8192 && aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_requirements[0].vcpu_count[0].min == 2 && aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_requirements[0].cpu_manufacturers == toset(["amazon-web-services"]) && aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_requirements[0].burstable_performance == "included" && aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_requirements[0].baseline_ebs_bandwidth_mbps[0].min == 500 && length(aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_requirements[0].accelerator_count) == 0
    error_message = "The template should choose types by their requirements."
  }
}

run "instance_refresh_settings" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_refresh = {
          triggers                     = ["tag"]
          alarms                       = ["web-errors"]
          auto_rollback                = true
          skip_matching                = true
          checkpoint_percentages       = [25, 100]
          checkpoint_delay             = 600
          instance_warmup              = 60
          min_healthy_percentage       = 50
          max_healthy_percentage       = 150
          scale_in_protected_instances = "Refresh"
          standby_instances            = "Terminate"
        }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].triggers == toset(["tag"]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].auto_rollback && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].skip_matching && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].checkpoint_percentages == tolist([25, 100]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].checkpoint_delay == "600" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].instance_warmup == "60" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].min_healthy_percentage == 50 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].max_healthy_percentage == 150 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].scale_in_protected_instances == "Refresh" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].standby_instances == "Terminate" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].alarm_specification[0].alarms == tolist(["web-errors"])
    error_message = "The refresh should use the preferences given."
  }
}

run "maintenance_policy" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                    = 1
        max_size                    = 3
        vpc_zone_identifier         = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_maintenance_policy = { min_healthy_percentage = 100, max_healthy_percentage = 120 }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_maintenance_policy[0].min_healthy_percentage == 100 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_maintenance_policy[0].max_healthy_percentage == 120
    error_message = "The group should have the maintenance policy."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].min_healthy_percentage == 100 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh[0].preferences[0].max_healthy_percentage == 120
    error_message = "The refresh should follow the maintenance policy."
  }
}

run "target_groups" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size              = 1
        max_size              = 3
        vpc_zone_identifier   = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        target_group_arns     = ["arn:aws:elasticloadbalancing:eu-west-2:111122223333:targetgroup/tg-ldo-tst/0123456789abcdef"]
        wait_for_elb_capacity = 1
        min_elb_capacity      = 1
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_type == "ELB" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].target_group_arns == toset(["arn:aws:elasticloadbalancing:eu-west-2:111122223333:targetgroup/tg-ldo-tst/0123456789abcdef"]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].wait_for_elb_capacity == 1 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].min_elb_capacity == 1
    error_message = "The health checks should be those of the target group."
  }
}

run "classic_load_balancers" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        load_balancers      = ["elb-old"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_type == "ELB" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].load_balancers == toset(["elb-old"])
    error_message = "The health checks should be those of the load balancer."
  }
}

run "traffic_sources" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        traffic_sources     = [{ identifier = "arn:aws:elasticloadbalancing:eu-west-2:111122223333:targetgroup/tg-ldo-tst/0123456789abcdef" }, { identifier = "arn:aws:vpc-lattice:eu-west-2:111122223333:targetgroup/tg-0123456789abcdef0", type = "vpc-lattice" }]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_type == "ELB,VPC_LATTICE"
    error_message = "The health checks should be those of both sources."
  }

  assert {
    condition     = { for s in aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].traffic_source : s.type => s.identifier }["elbv2"] == "arn:aws:elasticloadbalancing:eu-west-2:111122223333:targetgroup/tg-ldo-tst/0123456789abcdef" && length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].traffic_source) == 2
    error_message = "Both sources should be attached, as elbv2 unless another type is given."
  }
}

run "vpc_lattice_only" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        traffic_sources     = [{ identifier = "arn:aws:vpc-lattice:eu-west-2:111122223333:targetgroup/tg-0123456789abcdef0", type = "vpc-lattice" }]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_type == "VPC_LATTICE"
    error_message = "The health checks should be those of VPC Lattice."
  }
}

run "health_checks_given" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                  = 1
        max_size                  = 3
        vpc_zone_identifier       = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        target_group_arns         = ["arn:aws:elasticloadbalancing:eu-west-2:111122223333:targetgroup/tg-ldo-tst/0123456789abcdef"]
        health_check_type         = "ELB,EBS"
        health_check_grace_period = 0
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_type == "ELB,EBS" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].health_check_grace_period == 0
    error_message = "The type and the grace period given should win."
  }
}

run "metrics_off" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        enabled_metrics     = []
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].enabled_metrics) == 0
    error_message = "An empty list should turn the metrics off."
  }
}

run "metrics_chosen" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        enabled_metrics     = ["GroupTotalInstances"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].enabled_metrics == toset(["GroupTotalInstances"])
    error_message = "Only the metrics given should be on."
  }
}

run "warm_pool" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        warm_pool           = { min_size = 1, max_group_prepared_capacity = 4, pool_state = "Hibernated", instance_reuse_policy = { reuse_on_scale_in = true } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          hibernation            = true
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].warm_pool[0].min_size == 1 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].warm_pool[0].max_group_prepared_capacity == 4 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].warm_pool[0].pool_state == "Hibernated" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].warm_pool[0].instance_reuse_policy[0].reuse_on_scale_in
    error_message = "The group should have the warm pool."
  }

  assert {
    condition     = length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].enabled_metrics) == 20 && contains(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].enabled_metrics, "WarmPoolWarmedCapacity")
    error_message = "The metrics of the warm pool should be on as well."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].hibernation_options[0].configured
    error_message = "Hibernation should be on in the template."
  }
}

# Every other argument of the group reaches it.
run "group_arguments" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                           = 1
        max_size                           = 3
        vpc_zone_identifier                = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        desired_capacity                   = 2
        desired_capacity_type              = "units"
        placement_group                    = "pg-web"
        availability_zone_distribution     = { capacity_distribution_strategy = "balanced-only" }
        metrics_granularity                = "1Minute"
        default_cooldown                   = 60
        default_instance_warmup            = 120
        max_instance_lifetime              = 604800
        protect_from_scale_in              = true
        suspended_processes                = ["AZRebalance"]
        termination_policies               = ["OldestLaunchTemplate", "Default"]
        wait_for_capacity_timeout          = "0"
        ignore_failed_scaling_activities   = true
        force_delete                       = true
        force_delete_warm_pool             = true
        service_linked_role_arn            = "arn:aws:iam::111122223333:role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling_web"
        context                            = "reserved"
        instance_lifecycle_policy          = { terminate_hook_abandon = "retain" }
        capacity_reservation_specification = { capacity_reservation_preference = "capacity-reservations-first", capacity_reservation_target = { capacity_reservation_ids = ["cr-0123456789abcdef0"] } }
        timeouts                           = { update = "20m", delete = "30m" }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].desired_capacity == 2 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].desired_capacity_type == "units" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].placement_group == "pg-web" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].availability_zone_distribution[0].capacity_distribution_strategy == "balanced-only"
    error_message = "The capacity settings should be the ones given."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].default_cooldown == 60 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].default_instance_warmup == 120 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].max_instance_lifetime == 604800 && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].protect_from_scale_in && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].suspended_processes == toset(["AZRebalance"]) && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].termination_policies == tolist(["OldestLaunchTemplate", "Default"])
    error_message = "The scaling settings should be the ones given."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].wait_for_capacity_timeout == "0" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].ignore_failed_scaling_activities && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].force_delete && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].force_delete_warm_pool && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].context == "reserved" && endswith(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].service_linked_role_arn, "_web") && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].timeouts.update == "20m" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].timeouts.delete == "30m"
    error_message = "The provider's own settings should be the ones given."
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_lifecycle_policy[0].retention_triggers[0].terminate_hook_abandon == "retain" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].capacity_reservation_specification[0].capacity_reservation_preference == "capacity-reservations-first" && aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].capacity_reservation_specification[0].capacity_reservation_target[0].capacity_reservation_ids == tolist(["cr-0123456789abcdef0"])
    error_message = "The lifecycle policy and the capacity reservation should be the ones given."
  }
}

run "zones_instead_of_subnets" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size           = 1
        max_size           = 3
        availability_zones = ["eu-west-2a", "eu-west-2b"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].availability_zones == toset(["eu-west-2a", "eu-west-2b"])
    error_message = "The group should have the zones given."
  }
}

# Every other argument of the template reaches it.
run "template_arguments" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id                             = "ami-0123456789abcdef0"
          instance_type                        = "t4g.nano"
          vpc_security_group_ids               = ["sg-0123456789abcdef0"]
          iam_instance_profile                 = "role-ldo-tst-web"
          role                                 = { create = false }
          description                          = "Web servers"
          update_default_version               = false
          disable_api_stop                     = true
          disable_api_termination              = true
          ebs_optimized                        = true
          instance_initiated_shutdown_behavior = "terminate"
          kernel_id                            = "aki-01234567"
          ram_disk_id                          = "ari-01234567"
          monitoring                           = true
          license_configuration_arns           = ["arn:aws:license-manager:eu-west-2:111122223333:license-configuration:lic-0123456789abcdef0123456789abcdef"]
          cpu_options                          = { core_count = 2, threads_per_core = 1, nested_virtualization = "disabled" }
          credit_specification                 = { cpu_credits = "standard" }
          enclave_options                      = { enabled = true }
          maintenance_options                  = { auto_recovery = "disabled" }
          placement                            = { group_name = "pg-web", tenancy = "dedicated", partition_number = 2 }
          capacity_reservation_specification   = { capacity_reservation_target = { capacity_reservation_id = "cr-0123456789abcdef0" } }
          private_dns_name_options             = { hostname_type = "resource-name", enable_resource_name_dns_a_record = true }
          network_performance_options          = { bandwidth_weighting = "vpc-1" }
          secondary_interfaces                 = [{ secondary_subnet_id = "ss-0123456789abcdef0", network_card_index = 1, device_index = 0, interface_type = "secondary", private_ip_address_count = 1 }]
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].description == "Web servers" && !aws_launch_template.this["asg-ldo-euw2-tst-001"].update_default_version && aws_launch_template.this["asg-ldo-euw2-tst-001"].disable_api_stop && aws_launch_template.this["asg-ldo-euw2-tst-001"].disable_api_termination && aws_launch_template.this["asg-ldo-euw2-tst-001"].ebs_optimized == "true" && aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_initiated_shutdown_behavior == "terminate" && aws_launch_template.this["asg-ldo-euw2-tst-001"].kernel_id == "aki-01234567" && aws_launch_template.this["asg-ldo-euw2-tst-001"].ram_disk_id == "ari-01234567" && aws_launch_template.this["asg-ldo-euw2-tst-001"].monitoring[0].enabled && length(aws_launch_template.this["asg-ldo-euw2-tst-001"].license_specification) == 1
    error_message = "The settings should be the ones given."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].cpu_options[0].core_count == 2 && aws_launch_template.this["asg-ldo-euw2-tst-001"].cpu_options[0].threads_per_core == 1 && aws_launch_template.this["asg-ldo-euw2-tst-001"].cpu_options[0].nested_virtualization == "disabled" && aws_launch_template.this["asg-ldo-euw2-tst-001"].credit_specification[0].cpu_credits == "standard" && aws_launch_template.this["asg-ldo-euw2-tst-001"].enclave_options[0].enabled && aws_launch_template.this["asg-ldo-euw2-tst-001"].maintenance_options[0].auto_recovery == "disabled"
    error_message = "The processor settings should be the ones given."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].placement[0].group_name == "pg-web" && aws_launch_template.this["asg-ldo-euw2-tst-001"].placement[0].tenancy == "dedicated" && aws_launch_template.this["asg-ldo-euw2-tst-001"].placement[0].partition_number == 2 && aws_launch_template.this["asg-ldo-euw2-tst-001"].capacity_reservation_specification[0].capacity_reservation_target[0].capacity_reservation_id == "cr-0123456789abcdef0"
    error_message = "The placement should be the one given."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].private_dns_name_options[0].hostname_type == "resource-name" && aws_launch_template.this["asg-ldo-euw2-tst-001"].private_dns_name_options[0].enable_resource_name_dns_a_record && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_performance_options[0].bandwidth_weighting == "vpc-1" && aws_launch_template.this["asg-ldo-euw2-tst-001"].secondary_interfaces[0].secondary_subnet_id == "ss-0123456789abcdef0" && aws_launch_template.this["asg-ldo-euw2-tst-001"].secondary_interfaces[0].network_card_index == 1
    error_message = "The network settings should be the ones given."
  }
}

run "default_version_given" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          default_version        = 3
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].default_version == 3 && aws_launch_template.this["asg-ldo-euw2-tst-001"].update_default_version == null
    error_message = "The default version should stay the one given."
  }
}

run "instance_profile_by_arn" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "arn:aws:iam::111122223333:instance-profile/web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].arn == "arn:aws:iam::111122223333:instance-profile/web" && aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].name == null
    error_message = "An ARN should be given as an ARN."
  }
}

run "instance_profile_by_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].name == "role-ldo-tst-web" && aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].arn == null
    error_message = "A name should be given as a name."
  }
}

run "metadata_service_off" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          metadata_options       = { http_endpoint = "disabled" }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_endpoint == "disabled" && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_tokens != "required" && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_put_response_hop_limit != 1 && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].instance_metadata_tags != "disabled"
    error_message = "With the service off its other settings should not be sent."
  }
}

run "metadata_for_containers" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          metadata_options       = { http_put_response_hop_limit = 2, http_protocol_ipv6 = "enabled", instance_metadata_tags = "enabled" }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_put_response_hop_limit == 2 && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_protocol_ipv6 == "enabled" && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].instance_metadata_tags == "enabled" && aws_launch_template.this["asg-ldo-euw2-tst-001"].metadata_options[0].http_tokens == "required"
    error_message = "The settings given should win, and the rest stay."
  }
}

run "spot_template" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id                = "ami-0123456789abcdef0"
          instance_type           = "t4g.nano"
          vpc_security_group_ids  = ["sg-0123456789abcdef0"]
          iam_instance_profile    = "role-ldo-tst-web"
          role                    = { create = false }
          instance_market_options = { spot_options = { max_price = "0.005" } }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_market_options[0].market_type == "spot" && aws_launch_template.this["asg-ldo-euw2-tst-001"].instance_market_options[0].spot_options[0].max_price == "0.005"
    error_message = "The template should ask for Spot Instances."
  }
}

run "volumes" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { device_name = "/dev/sda1", volume_size = 20, iops = 4000, throughput = 250, kms_key_id = "arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab", volume_initialization_rate = 100, delete_on_termination = false }
          block_device_mappings = [
            { device_name = "/dev/sdf", ebs = { volume_size = 500, volume_type = "st1", delete_on_termination = false } },
            { device_name = "/dev/sdg", ebs = { snapshot_id = "snap-0123456789abcdef0" } },
            { device_name = "/dev/sdh", virtual_name = "ephemeral0" },
            { device_name = "/dev/sdi", no_device = "" },
          ]
        }
      }
    }
  }

  assert {
    condition     = length(data.aws_ami.this) == 0
    error_message = "With a device name the image should not be looked up."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].device_name == "/dev/sda1" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].volume_size == 20 && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].iops == 4000 && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].throughput == 250 && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].kms_key_id == "arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].volume_initialization_rate == 100 && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[0].ebs[0].delete_on_termination == "false"
    error_message = "The root volume should have the settings given."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[1].device_name == "/dev/sdf" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[1].ebs[0].volume_size == 500 && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[1].ebs[0].volume_type == "st1" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[1].ebs[0].encrypted == "true" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[1].ebs[0].delete_on_termination == "false" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[2].ebs[0].snapshot_id == "snap-0123456789abcdef0" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[2].ebs[0].encrypted == "true" && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[2].ebs[0].volume_type == "gp3"
    error_message = "The other volumes should be encrypted, with the settings given."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[3].virtual_name == "ephemeral0" && length(aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[3].ebs) == 0 && aws_launch_template.this["asg-ldo-euw2-tst-001"].block_device_mappings[4].no_device == ""
    error_message = "An instance store volume and a device left out should be possible."
  }
}

run "image_from_a_parameter" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "resolve:ssm:/web/image"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { device_name = "/dev/xvda" }
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].image_id == "resolve:ssm:/web/image" && length(data.aws_ami.this) == 0
    error_message = "The image should be left for AWS to resolve."
  }
}

run "user_data_plain" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          user_data              = "#!/bin/bash\necho hello\n"
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].user_data == base64encode("#!/bin/bash\necho hello\n")
    error_message = "Plain text should be encoded."
  }
}

run "user_data_encoded" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          user_data_base64       = base64encode("#!/bin/bash")
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].user_data == base64encode("#!/bin/bash")
    error_message = "Encoded user data should be passed on as it is."
  }
}

run "network_interface_settings" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id             = "ami-0123456789abcdef0"
          instance_type        = "t4g.nano"
          iam_instance_profile = "role-ldo-tst-web"
          role                 = { create = false }
          network_interfaces = [{
            description                       = "web"
            security_groups                   = ["sg-0aaaaaaaaaaaaaaaa"]
            ipv6_address_count                = 1
            ena_queue_count                   = 2
            interface_type                    = "interface"
            primary_ipv6                      = true
            connection_tracking_specification = { tcp_established_timeout = 350, udp_timeout = 30, udp_stream_timeout = 60 }
            ena_srd_specification             = { ena_srd_enabled = true, ena_srd_udp_enabled = true }
          }]
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].description == "web" && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].security_groups == toset(["sg-0aaaaaaaaaaaaaaaa"]) && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].ipv6_address_count == 1 && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].ena_queue_count == 2 && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].primary_ipv6 == "true" && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].associate_public_ip_address == "false"
    error_message = "The interface should have the settings given, and no public address."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].connection_tracking_specification[0].tcp_established_timeout == 350 && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].ena_srd_specification[0].ena_srd_enabled && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].ena_srd_specification[0].ena_srd_udp_specification[0].ena_srd_udp_enabled
    error_message = "The nested settings should be the ones given."
  }
}

run "several_network_interfaces" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          network_interfaces     = [{}, { network_card_index = 1, interface_type = "efa-only", device_index = 3 }]
        }
      }
    }
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[*].device_index == tolist([0, 3]) && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[1].interface_type == "efa-only" && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[1].network_card_index == 1 && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[1].security_groups == toset(["sg-0123456789abcdef0"])
    error_message = "Each interface should have its place and the security groups."
  }

  assert {
    condition     = alltrue([for i in aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces : i.associate_public_ip_address == null || i.associate_public_ip_address == ""])
    error_message = "With several interfaces nothing should be said about a public address."
  }
}

run "network_interface_made_elsewhere" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size           = 1
        max_size           = 1
        availability_zones = ["eu-west-2a"]
        launch_template = {
          image_id             = "ami-0123456789abcdef0"
          instance_type        = "t4g.nano"
          iam_instance_profile = "role-ldo-tst-web"
          role                 = { create = false }
          network_interfaces   = [{ network_interface_id = "eni-0123456789abcdef0" }]
        }
      }
    }
  }

  expect_failures = [check.groups_span_two_zones]

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].network_interface_id == "eni-0123456789abcdef0" && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].security_groups == null && aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].delete_on_termination != "true"
    error_message = "An existing interface keeps its own settings."
  }
}

run "scaling_policies" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies = {
          cpu = {
            target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" } }
            estimated_instance_warmup     = 60
          }
          queue = {
            target_tracking_configuration = {
              target_value     = 100
              disable_scale_in = true
              customized_metric_specification = {
                metrics = [
                  { id = "backlog", return_data = false, metric_stat = { metric_name = "ApproximateNumberOfMessagesVisible", namespace = "AWS/SQS", stat = "Sum", period = 60, dimensions = { QueueName = "jobs" } } },
                  { id = "per_instance", expression = "backlog / 2", label = "Backlog" },
                ]
              }
            }
          }
          memory = {
            target_tracking_configuration = { target_value = 60, customized_metric_specification = { metric_name = "mem_used_percent", namespace = "CWAgent", statistic = "Average", unit = "Percent", period = 60, metric_dimensions = { AutoScalingGroupName = "web" } } }
          }
          step = {
            policy_type              = "StepScaling"
            adjustment_type          = "PercentChangeInCapacity"
            metric_aggregation_type  = "Maximum"
            min_adjustment_magnitude = 1
            step_adjustments         = [{ scaling_adjustment = 10, metric_interval_lower_bound = 0, metric_interval_upper_bound = 20 }, { scaling_adjustment = 30, metric_interval_lower_bound = 20 }]
          }
          simple = { policy_type = "SimpleScaling", adjustment_type = "ChangeInCapacity", scaling_adjustment = -1, cooldown = 120, enabled = false }
        }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = length(aws_autoscaling_policy.this) == 5 && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].autoscaling_group_name == "asg-ldo-euw2-tst-001" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].name == "cpu" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].policy_type == "TargetTrackingScaling" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].enabled && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].estimated_instance_warmup == 60 && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].target_tracking_configuration[0].target_value == 50 && !aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].target_tracking_configuration[0].disable_scale_in && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].target_tracking_configuration[0].predefined_metric_specification[0].predefined_metric_type == "ASGAverageCPUUtilization"
    error_message = "The target tracking policy should be the default type."
  }

  assert {
    condition     = aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/queue"].target_tracking_configuration[0].disable_scale_in && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/queue"].target_tracking_configuration[0].customized_metric_specification[0].metrics != null && toset([for m in aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/queue"].target_tracking_configuration[0].customized_metric_specification[0].metrics : m.id]) == toset(["backlog", "per_instance"])
    error_message = "A policy should follow metric maths."
  }

  assert {
    condition     = aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/memory"].target_tracking_configuration[0].customized_metric_specification[0].metric_name == "mem_used_percent" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/memory"].target_tracking_configuration[0].customized_metric_specification[0].period == 60 && length(aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/memory"].target_tracking_configuration[0].customized_metric_specification[0].metric_dimension) == 1
    error_message = "A policy should follow one metric of its own."
  }

  assert {
    condition     = aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/step"].policy_type == "StepScaling" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/step"].adjustment_type == "PercentChangeInCapacity" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/step"].metric_aggregation_type == "Maximum" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/step"].min_adjustment_magnitude == 1 && length(aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/step"].step_adjustment) == 2
    error_message = "The step policy should have its steps."
  }

  assert {
    condition     = aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/simple"].scaling_adjustment == -1 && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/simple"].cooldown == 120 && !aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/simple"].enabled
    error_message = "The simple policy should have its adjustment and its cooldown."
  }
}

run "predictive_scaling" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies = {
          ahead = {
            policy_type = "PredictiveScaling"
            predictive_scaling_configuration = {
              mode                         = "ForecastAndScale"
              max_capacity_breach_behavior = "IncreaseMaxCapacity"
              max_capacity_buffer          = 10
              scheduling_buffer_time       = 300
              metric_specification         = { target_value = 40, predefined_metric_pair_specification = { predefined_metric_type = "ASGCPUUtilization" } }
            }
          }
          own = {
            policy_type = "PredictiveScaling"
            predictive_scaling_configuration = {
              metric_specification = {
                target_value                             = 40
                customized_load_metric_specification     = { metric_data_queries = [{ id = "total", expression = "SELECT SUM(CPUUtilization) FROM \"AWS/EC2\"" }] }
                customized_scaling_metric_specification  = { metric_data_queries = [{ id = "load", expression = "SELECT AVG(CPUUtilization) FROM \"AWS/EC2\"" }] }
                customized_capacity_metric_specification = { metric_data_queries = [{ id = "capacity", metric_stat = { metric_name = "GroupInServiceInstances", namespace = "AWS/AutoScaling", stat = "Average", dimensions = { AutoScalingGroupName = "web" } } }] }
              }
            }
          }
          parts = {
            policy_type = "PredictiveScaling"
            predictive_scaling_configuration = {
              metric_specification = {
                target_value                            = 40
                predefined_load_metric_specification    = { predefined_metric_type = "ASGTotalCPUUtilization" }
                predefined_scaling_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" }
              }
            }
          }
        }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/ahead"].predictive_scaling_configuration[0].mode == "ForecastAndScale" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/ahead"].predictive_scaling_configuration[0].max_capacity_breach_behavior == "IncreaseMaxCapacity" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/ahead"].predictive_scaling_configuration[0].max_capacity_buffer == "10" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/ahead"].predictive_scaling_configuration[0].scheduling_buffer_time == "300" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/ahead"].predictive_scaling_configuration[0].metric_specification[0].target_value == 40 && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/ahead"].predictive_scaling_configuration[0].metric_specification[0].predefined_metric_pair_specification[0].predefined_metric_type == "ASGCPUUtilization"
    error_message = "The predictive policy should have the settings given."
  }

  assert {
    condition     = aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/own"].predictive_scaling_configuration[0].mode == "ForecastOnly" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/own"].predictive_scaling_configuration[0].metric_specification[0].customized_load_metric_specification[0].metric_data_queries[0].id == "total" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/parts"].predictive_scaling_configuration[0].metric_specification[0].predefined_load_metric_specification[0].predefined_metric_type == "ASGTotalCPUUtilization" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/parts"].predictive_scaling_configuration[0].metric_specification[0].predefined_scaling_metric_specification[0].predefined_metric_type == "ASGAverageCPUUtilization" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/own"].predictive_scaling_configuration[0].metric_specification[0].customized_scaling_metric_specification[0].metric_data_queries[0].id == "load" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/own"].predictive_scaling_configuration[0].metric_specification[0].customized_capacity_metric_specification[0].metric_data_queries[0].metric_stat[0].metric[0].metric_name == "GroupInServiceInstances"
    error_message = "A predictive policy should only forecast unless told to scale."
  }
}

run "schedules" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        schedules = {
          night  = { recurrence = "0 20 * * *", time_zone = "Europe/London", min_size = 0, desired_capacity = 0 }
          launch = { start_time = "2030-01-31T08:00:00Z", end_time = "2030-02-01T08:00:00Z", min_size = 2, max_size = 6, desired_capacity = 4 }
        }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].scheduled_action_name == "night" && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].autoscaling_group_name == "asg-ldo-euw2-tst-001" && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].recurrence == "0 20 * * *" && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].time_zone == "Europe/London" && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].min_size == 0 && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].desired_capacity == 0 && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].max_size == -1
    error_message = "A size left out should be left alone."
  }

  assert {
    condition     = aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/launch"].start_time == "2030-01-31T08:00:00Z" && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/launch"].end_time == "2030-02-01T08:00:00Z" && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/launch"].min_size == 2 && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/launch"].max_size == 6 && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/launch"].desired_capacity == 4
    error_message = "A schedule should run once at a time given."
  }
}

run "lifecycle_hooks" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        lifecycle_hooks = {
          ready = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING" }
          drain = { lifecycle_transition = "autoscaling:EC2_INSTANCE_TERMINATING", default_result = "CONTINUE", heartbeat_timeout = 60, notification_metadata = "web", notification_target_arn = "arn:aws:sqs:eu-west-2:111122223333:hooks", role_arn = "arn:aws:iam::111122223333:role/hooks" }
        }
        initial_lifecycle_hooks = { first = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING", heartbeat_timeout = 300, notification_metadata = "web", notification_target_arn = "arn:aws:sqs:eu-west-2:111122223333:hooks", role_arn = "arn:aws:iam::111122223333:role/hooks" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/ready"].name == "ready" && aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/ready"].autoscaling_group_name == "asg-ldo-euw2-tst-001" && aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/ready"].default_result == "ABANDON" && aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/ready"].heartbeat_timeout == 3600
    error_message = "AWS's own defaults should be written out."
  }

  assert {
    condition     = aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/drain"].lifecycle_transition == "autoscaling:EC2_INSTANCE_TERMINATING" && aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/drain"].default_result == "CONTINUE" && aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/drain"].heartbeat_timeout == 60 && aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/drain"].notification_metadata == "web" && endswith(aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/drain"].notification_target_arn, ":hooks") && endswith(aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/drain"].role_arn, "/hooks")
    error_message = "The hook should have the settings given."
  }

  assert {
    condition     = length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].initial_lifecycle_hook) == 1 && one(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].initial_lifecycle_hook).name == "first" && one(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].initial_lifecycle_hook).default_result == "ABANDON" && one(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].initial_lifecycle_hook).heartbeat_timeout == 300 && one(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].initial_lifecycle_hook).notification_metadata == "web"
    error_message = "A hook for the first instances should be made with the group."
  }
}

run "region" {
  command = plan

  variables {
    region = "eu-west-1"
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" } } } }
        schedules           = { night = { recurrence = "0 20 * * *", min_size = 0 } }
        lifecycle_hooks     = { ready = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].region == "eu-west-1" && aws_launch_template.this["asg-ldo-euw2-tst-001"].region == "eu-west-1" && aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].region == "eu-west-1" && aws_autoscaling_schedule.this["asg-ldo-euw2-tst-001/night"].region == "eu-west-1" && aws_autoscaling_lifecycle_hook.this["asg-ldo-euw2-tst-001/ready"].region == "eu-west-1" && data.aws_ami.this["asg-ldo-euw2-tst-001"].region == "eu-west-1"
    error_message = "Everything should be in the Region given."
  }
}

run "outputs" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = output.names["asg-ldo-euw2-tst-001"] == "asg-ldo-euw2-tst-001" && output.ids["asg-ldo-euw2-tst-001"] == "asg-ldo-euw2-tst-001" && output.arns["asg-ldo-euw2-tst-001"] == aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].arn && output.launch_template_ids["asg-ldo-euw2-tst-001"] == "lt-0123456789abcdef0" && output.launch_template_latest_versions["asg-ldo-euw2-tst-001"] == 7 && output.policy_arns["asg-ldo-euw2-tst-001/cpu"] == aws_autoscaling_policy.this["asg-ldo-euw2-tst-001/cpu"].arn && output.launch_templates["asg-ldo-euw2-tst-001"].name == "asg-ldo-euw2-tst-001" && output.autoscaling_groups["asg-ldo-euw2-tst-001"].max_size == 3
    error_message = "The outputs should be keyed by the group's name."
  }
}

# Each warning.
run "warns_when_empty" {
  command = plan

  variables {
    autoscaling_groups = {}
  }

  expect_failures = [check.has_autoscaling_groups]
}

run "warns_about_imdsv1" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          metadata_options       = { http_tokens = "optional" }
        }
      }
    }
  }

  expect_failures = [check.instances_use_imdsv2]
}

run "warns_about_a_plain_root_volume" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { encrypted = false }
        }
      }
    }
  }

  expect_failures = [check.volumes_are_encrypted]
}

run "warns_about_a_plain_volume" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/sdf", ebs = { volume_size = 10, encrypted = false } }]
        }
      }
    }
  }

  expect_failures = [check.volumes_are_encrypted]
}

run "warns_about_public_addresses" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id                    = "ami-0123456789abcdef0"
          instance_type               = "t4g.nano"
          vpc_security_group_ids      = ["sg-0123456789abcdef0"]
          iam_instance_profile        = "role-ldo-tst-web"
          role                        = { create = false }
          associate_public_ip_address = true
        }
      }
    }
  }

  expect_failures = [check.no_public_addresses]

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].network_interfaces[0].associate_public_ip_address == "true"
    error_message = "The instances should have public addresses."
  }
}

run "warns_about_ssh_keys" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          key_name               = "craft"
        }
      }
    }
  }

  expect_failures = [check.no_ssh_keys]

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].key_name == "craft"
    error_message = "The template should have the key."
  }
}

run "warns_about_one_zone" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [check.groups_span_two_zones]
}

run "warns_without_instance_refresh" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_refresh    = { enabled = false }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [check.groups_follow_their_template]

  assert {
    condition     = length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh) == 0
    error_message = "The refresh should be off."
  }
}

# Each validation.
run "refuses_a_name_with_a_slash" {
  command = plan

  variables {
    autoscaling_groups = {
      "team/web" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_id  = "lt-0123456789abcdef0"
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_name_with_a_colon" {
  command = plan

  variables {
    autoscaling_groups = {
      "team:web" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_id  = "lt-0123456789abcdef0"
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_name_a_template_cannot_have" {
  command = plan

  variables {
    autoscaling_groups = {
      "team+web" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_two_templates" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_id  = "lt-0123456789abcdef0"
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_no_template" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_template_id_that_is_a_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_id  = "web"
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_version" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                = 1
        max_size                = 3
        vpc_zone_identifier     = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_version = "latest"
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_minimum_over_the_maximum" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 4
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_desired_capacity_out_of_range" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        desired_capacity    = 4
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_no_subnets" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size = 1
        max_size = 3
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_subnets_and_zones" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        availability_zones  = ["eu-west-2a"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_subnet_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["private-a", "private-b"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_zone_id" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size           = 1
        max_size           = 3
        availability_zones = ["euw2-az1", "euw2-az2"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_image_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "al2023"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_parameter_without_a_device_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "resolve:ssm:/web/image"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_parameter_with_a_warm_pool" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "resolve:ssm:/web/image"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { device_name = "/dev/xvda" }
        }
        warm_pool = {}
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_parameter_with_skip_matching" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "resolve:ssm:/web/image"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { device_name = "/dev/xvda" }
        }
        instance_refresh = { skip_matching = true }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_parameter_with_instance_requirements" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "resolve:ssm:/web/image"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { device_name = "/dev/xvda" }
        }
        mixed_instances_policy = { overrides = [{ instance_requirements = { memory_mib = { min = 2048, max = 8192 }, vcpu_count = { min = 2 } } }] }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "allows_a_parameter_with_skip_matching_when_refresh_is_off" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "resolve:ssm:/web/image"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { device_name = "/dev/xvda" }
        }
        instance_refresh = { enabled = false, skip_matching = true }
      }
    }
  }

  # The module's own warning for a group that does not follow its template.
  expect_failures = [check.groups_follow_their_template]

  assert {
    condition     = length(aws_autoscaling_group.this["asg-ldo-euw2-tst-001"].instance_refresh) == 0
    error_message = "With the refresh off there is nothing for skip_matching to clash with."
  }
}

run "refuses_a_type_and_requirements" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          instance_requirements  = { memory_mib = { min = 2048, max = 8192 }, vcpu_count = { min = 2 }, cpu_manufacturers = ["amazon-web-services"], burstable_performance = "included", baseline_ebs_bandwidth_mbps = { min = 500 } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_no_type" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_no_type_in_an_override" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = { overrides = [{ instance_type = "t4g.small" }, {}] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_type_without_a_size" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_override_type_without_a_size" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = { overrides = [{ instance_type = "t4g" }] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_no_network_interfaces" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          network_interfaces     = []
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_no_security_groups" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id             = "ami-0123456789abcdef0"
          instance_type        = "t4g.nano"
          iam_instance_profile = "role-ldo-tst-web"
          role                 = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_security_group_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["web"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_public_address_on_several_interfaces" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id                    = "ami-0123456789abcdef0"
          instance_type               = "t4g.nano"
          vpc_security_group_ids      = ["sg-0123456789abcdef0"]
          iam_instance_profile        = "role-ldo-tst-web"
          role                        = { create = false }
          associate_public_ip_address = true
          network_interfaces          = [{}, {}]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_two_interfaces_in_one_place" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          network_interfaces     = [{}, { device_index = 0 }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_role_arn" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "arn:aws:iam::111122223333:role/web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_metadata_endpoint" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          metadata_options       = { http_endpoint = "on" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_unknown_http_tokens" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          metadata_options       = { http_tokens = "yes" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_hop_limit_of_65" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          metadata_options       = { http_put_response_hop_limit = 65 }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_two_sorts_of_user_data" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          user_data              = "#!/bin/bash"
          user_data_base64       = base64encode("#!/bin/bash")
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_encoded_text_in_user_data" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          user_data              = base64encode("#!/bin/bash\necho hello")
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_plain_text_in_user_data_base64" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          user_data_base64       = "#!/bin/bash"
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_user_data_over_16_kb" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          user_data              = join("", ["#!/bin/bash\n", join("", [for i in range(1024) : "0123456789abcdef"])])
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_tenancy" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          placement              = { tenancy = "shared" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_shutdown_behaviour" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id                             = "ami-0123456789abcdef0"
          instance_type                        = "t4g.nano"
          vpc_security_group_ids               = ["sg-0123456789abcdef0"]
          iam_instance_profile                 = "role-ldo-tst-web"
          role                                 = { create = false }
          instance_initiated_shutdown_behavior = "sleep"
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_two_placement_groups" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          placement              = { group_id = "pg-0123456789abcdef0", group_name = "web" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_hibernation_on_a_plain_volume" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          hibernation            = true
          root_block_device      = { encrypted = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_root_volume_that_does_not_boot" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { volume_type = "st1", volume_size = 500 }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_volume_type" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/sdf", ebs = { volume_type = "ssd", volume_size = 10 } }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_volume_too_small" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/sdf", ebs = { volume_type = "sc1", volume_size = 100 } }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_iops_under_3000" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { iops = 2000 }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_io2_without_iops" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/sdf", ebs = { volume_type = "io2", volume_size = 10 } }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_throughput_on_gp2" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { volume_type = "gp2", throughput = 125 }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_key_alias" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { kms_key_id = "alias/ebs" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_key_on_a_plain_volume" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          root_block_device      = { encrypted = false, kms_key_id = "arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_volume_without_a_size" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/sdf", ebs = {} }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_two_sorts_of_volume" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/sdf" }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_the_root_device_twice" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/xvda", ebs = { volume_size = 10 } }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_device_twice" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          block_device_mappings  = [{ device_name = "/dev/sdf", ebs = { volume_size = 10 } }, { device_name = "/dev/sdf", ebs = { volume_size = 20 } }]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_termination_protection_on_spot" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id                = "ami-0123456789abcdef0"
          instance_type           = "t4g.nano"
          vpc_security_group_ids  = ["sg-0123456789abcdef0"]
          iam_instance_profile    = "role-ldo-tst-web"
          role                    = { create = false }
          instance_market_options = {}
          disable_api_termination = true
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_tags_for_an_unknown_type" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          tag_specifications     = { snapshot = {} }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_empty_template_reservation_target" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id                           = "ami-0123456789abcdef0"
          instance_type                      = "t4g.nano"
          vpc_security_group_ids             = ["sg-0123456789abcdef0"]
          iam_instance_profile               = "role-ldo-tst-web"
          role                               = { create = false }
          capacity_reservation_specification = { capacity_reservation_target = {} }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_spot_template_with_mixed_instances" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = { overrides = [{ instance_type = "t4g.small" }] }
        launch_template = {
          image_id                = "ami-0123456789abcdef0"
          instance_type           = "t4g.nano"
          vpc_security_group_ids  = ["sg-0123456789abcdef0"]
          iam_instance_profile    = "role-ldo-tst-web"
          role                    = { create = false }
          instance_market_options = {}
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_override_with_type_and_requirements" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = { overrides = [{ instance_type = "t4g.small", instance_requirements = { memory_mib = { min = 2048, max = 8192 }, vcpu_count = { min = 2 }, cpu_manufacturers = ["amazon-web-services"], burstable_performance = "included", baseline_ebs_bandwidth_mbps = { min = 500 } } }] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_weights_on_some_overrides" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = { overrides = [{ instance_type = "t4g.small", weighted_capacity = "1" }, { instance_type = "t4g.medium" }] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_weight_of_1000" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = { overrides = [{ instance_type = "t4g.small", weighted_capacity = "1000" }] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_override_template_without_a_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        mixed_instances_policy = { overrides = [{ instance_type = "t4g.small", launch_template_specification = { version = "1" } }] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_allowed_and_excluded_types" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
          instance_requirements  = { memory_mib = { min = 1 }, vcpu_count = { min = 1 }, allowed_instance_types = ["m8g.*"], excluded_instance_types = ["t4g.*"] }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_warm_pool_with_spot" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        warm_pool              = {}
        mixed_instances_policy = { instances_distribution = { on_demand_percentage_above_base_capacity = 0 } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_empty_reservation_target" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                           = 1
        max_size                           = 3
        vpc_zone_identifier                = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        capacity_reservation_specification = { capacity_reservation_target = {} }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_healthy_percentage_out_of_range" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_refresh    = { max_healthy_percentage = 210, min_healthy_percentage = 110 }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_healthy_percentages_too_far_apart" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_refresh    = { max_healthy_percentage = 200 }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_wide_maintenance_policy" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                    = 1
        max_size                    = 3
        vpc_zone_identifier         = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_maintenance_policy = { min_healthy_percentage = 0, max_healthy_percentage = 150 }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_checkpoints_out_of_order" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_refresh    = { checkpoint_percentages = [50, 20] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_checkpoint_delay_alone" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_refresh    = { checkpoint_delay = 60 }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_rollback_to_the_default_version" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_id  = "lt-0123456789abcdef0"
        instance_refresh    = { auto_rollback = true }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_skip_matching_with_requirements" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size               = 1
        max_size               = 3
        vpc_zone_identifier    = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        instance_refresh       = { skip_matching = true }
        mixed_instances_policy = { overrides = [{ instance_requirements = { memory_mib = { min = 2048, max = 8192 }, vcpu_count = { min = 2 }, cpu_manufacturers = ["amazon-web-services"], burstable_performance = "included", baseline_ebs_bandwidth_mbps = { min = 500 } } }] }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_two_sorts_of_target" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        target_group_arns   = ["arn:aws:elasticloadbalancing:eu-west-2:111122223333:targetgroup/tg-ldo-tst/0123456789abcdef"]
        traffic_sources     = [{ identifier = "arn:aws:elasticloadbalancing:eu-west-2:111122223333:targetgroup/tg-ldo-tst/0123456789abcdef" }]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_traffic_source" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        traffic_sources     = [{ identifier = "web", type = "alb" }]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_health_check" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        health_check_type   = "ELB, EC2"
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_metric" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        enabled_metrics     = ["CPUUtilization"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_lifetime_of_an_hour" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size              = 1
        max_size              = 3
        vpc_zone_identifier   = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        max_instance_lifetime = 3600
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_termination_policy" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size             = 1
        max_size             = 3
        vpc_zone_identifier  = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        termination_policies = ["Oldest"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_process" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        suspended_processes = ["Everything"]
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_policy_name_with_a_slash" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { "cpu/high" = { target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_policy_type" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { policy_type = "Magic" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_policy_without_its_settings" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { policy_type = "StepScaling", adjustment_type = "ChangeInCapacity" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_policy_with_the_settings_of_another" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { scaling_adjustment = 1, target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_step_policy_without_an_adjustment_type" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { policy_type = "SimpleScaling", scaling_adjustment = 1 } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_cooldown_on_target_tracking" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { cooldown = 60, target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_target_tracking_without_a_metric" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { target_tracking_configuration = { target_value = 50, disable_scale_in = true } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_metric_without_a_statistic" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { target_tracking_configuration = { target_value = 50, customized_metric_specification = { metric_name = "mem_used_percent", namespace = "CWAgent" } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_predefined_metric" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "CPU" } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_requests_without_a_resource_label" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { target_tracking_configuration = { target_value = 50, predefined_metric_specification = { predefined_metric_type = "ALBRequestCountPerTarget" } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_predictive_scaling_without_a_metric" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        scaling_policies    = { cpu = { policy_type = "PredictiveScaling", predictive_scaling_configuration = { metric_specification = { target_value = 40 } } } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_schedule_without_a_size" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        schedules           = { night = { recurrence = "0 20 * * *" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_schedule_with_a_minimum_over_the_maximum" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        schedules           = { night = { recurrence = "0 20 * * *", min_size = 3, max_size = 2 } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_schedule_without_a_time" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        schedules           = { night = { min_size = 0 } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_recurrence_of_six_fields" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        schedules           = { night = { recurrence = "0 0 20 * * *", min_size = 0 } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_local_start_time" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        schedules           = { night = { start_time = "2030-01-31 20:00", min_size = 0 } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_hook_name_with_a_slash" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        lifecycle_hooks     = { "web/ready" = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_hook_twice" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                = 1
        max_size                = 3
        vpc_zone_identifier     = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        lifecycle_hooks         = { "ready" = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING" } }
        initial_lifecycle_hooks = { ready = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_transition" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        lifecycle_hooks     = { "ready" = { lifecycle_transition = "launching" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_unknown_default_result" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        lifecycle_hooks     = { "ready" = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING", default_result = "RETRY" } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_heartbeat_of_a_day" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        lifecycle_hooks     = { "ready" = { lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING", heartbeat_timeout = 86400 } }
        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}
