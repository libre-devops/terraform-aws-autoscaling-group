# EC2 Auto Scaling groups keyed by name, each with the launch template it starts instances from, and with
# a role and an instance profile for them unless one is brought. A template made here asks for IMDSv2
# only, encrypted disks, no public address and no SSH key, and a change to it replaces the instances a few
# at a time. Each default can be changed for a group.

locals {
  # The groups whose launch template is made here. The others name one made elsewhere.
  launch_templates = { for name, group in var.autoscaling_groups : name => group.launch_template if group.launch_template != null }

  # Whether a role is made follows from a switch that the caller writes, and never from whether the name
  # of an instance profile is null.
  roles = { for name, template in local.launch_templates : name => template.role if template.role.create }

  # The instance profile in each template, made here or brought. Null where there is neither.
  instance_profiles = { for name, template in local.launch_templates : name => template.role.create ? aws_iam_instance_profile.this[name].name : template.iam_instance_profile }

  # A tag that changes at every run would make a new version of the template at every apply, and the
  # new version would replace the instances.
  launch_template_tags = {
    for name in keys(local.launch_templates) : name => {
      for key, value in merge(var.tags, { Name = name }, var.autoscaling_groups[name].tags) : key => value if !contains(var.launch_template_excluded_tag_keys, key)
    }
  }

  # The rest of the metadata settings can only be sent while the endpoint is on.
  metadata_on = { for name, template in local.launch_templates : name => template.metadata_options.http_endpoint == "enabled" }

  # The version is a number, and not $Latest, because only a change of it starts an instance refresh.
  launch_template_references = {
    for name, group in var.autoscaling_groups : name => {
      id      = group.launch_template != null ? aws_launch_template.this[name].id : group.launch_template_id
      name    = group.launch_template_name
      version = group.launch_template_version != null ? group.launch_template_version : (group.launch_template != null ? tostring(aws_launch_template.this[name].latest_version) : "$Default")
    }
  }

  # The health checks of whatever sends the group its traffic. Those of EC2 are always on.
  health_check_types = {
    for name, group in var.autoscaling_groups : name => group.health_check_type != null ? group.health_check_type : join(",", coalescelist(
      concat(
        length(group.target_group_arns) + length(group.load_balancers) > 0 || anytrue([for source in group.traffic_sources : source.type != "vpc-lattice"]) ? ["ELB"] : [],
        anytrue([for source in group.traffic_sources : source.type == "vpc-lattice"]) ? ["VPC_LATTICE"] : []
      ),
      ["EC2"]
    ))
  }

  # https://docs.aws.amazon.com/autoscaling/ec2/APIReference/API_EnableMetricsCollection.html
  group_metrics = [
    "GroupDesiredCapacity", "GroupInServiceCapacity", "GroupInServiceInstances", "GroupMaxSize", "GroupMinSize", "GroupPendingCapacity", "GroupPendingInstances",
    "GroupStandbyCapacity", "GroupStandbyInstances", "GroupTerminatingCapacity", "GroupTerminatingInstances", "GroupTotalCapacity", "GroupTotalInstances",
  ]
  warm_pool_metrics = [
    "GroupAndWarmPoolDesiredCapacity", "GroupAndWarmPoolTotalCapacity", "WarmPoolDesiredCapacity", "WarmPoolPendingCapacity", "WarmPoolTerminatingCapacity",
    "WarmPoolTotalCapacity", "WarmPoolWarmedCapacity",
  ]
  enabled_metrics = {
    for name, group in var.autoscaling_groups : name => group.enabled_metrics != null ? group.enabled_metrics : toset(concat(local.group_metrics, group.warm_pool == null ? [] : local.warm_pool_metrics))
  }

  # The provider always sends these two with a refresh, so they would win over the group's own
  # instance maintenance policy.
  refresh_percentages = {
    for name, group in var.autoscaling_groups : name => {
      min = group.instance_refresh.min_healthy_percentage != null ? group.instance_refresh.min_healthy_percentage : try(group.instance_maintenance_policy.min_healthy_percentage, 90)
      max = group.instance_refresh.max_healthy_percentage != null ? group.instance_refresh.max_healthy_percentage : try(group.instance_maintenance_policy.max_healthy_percentage, 100)
    }
  }

  # Everything inside a group, keyed "<group>/<name>", with the names it was found by.
  scaling_policies = merge([for group_name, group in var.autoscaling_groups : { for name, policy in group.scaling_policies : "${group_name}/${name}" => merge(policy, { group = group_name, name = name }) }]...)
  schedules        = merge([for group_name, group in var.autoscaling_groups : { for name, schedule in group.schedules : "${group_name}/${name}" => merge(schedule, { group = group_name, name = name }) }]...)
  lifecycle_hooks  = merge([for group_name, group in var.autoscaling_groups : { for name, hook in group.lifecycle_hooks : "${group_name}/${name}" => merge(hook, { group = group_name, name = name }) }]...)
}

# A template can only set the root volume by its device's name, which the image decides: /dev/xvda
# on Amazon Linux, /dev/sda1 on many others.
data "aws_ami" "this" {
  for_each = { for name, template in local.launch_templates : name => template.image_id if template.root_block_device.device_name == null }

  region = var.region

  # An image is still found after its publisher deprecates it.
  include_deprecated = true

  filter {
    name   = "image-id"
    values = [each.value]
  }
}

resource "aws_launch_template" "this" {
  for_each = local.launch_templates

  region = var.region
  tags   = local.launch_template_tags[each.key]

  name                   = each.key
  description            = each.value.description
  default_version        = each.value.default_version
  update_default_version = each.value.default_version == null ? each.value.update_default_version : null

  image_id      = each.value.image_id
  instance_type = each.value.instance_type

  key_name  = each.value.key_name
  user_data = each.value.user_data != null ? base64encode(each.value.user_data) : each.value.user_data_base64

  disable_api_stop                     = each.value.disable_api_stop
  disable_api_termination              = each.value.disable_api_termination
  ebs_optimized                        = each.value.ebs_optimized
  instance_initiated_shutdown_behavior = each.value.instance_initiated_shutdown_behavior
  kernel_id                            = each.value.kernel_id
  ram_disk_id                          = each.value.ram_disk_id

  metadata_options {
    http_endpoint               = each.value.metadata_options.http_endpoint
    http_protocol_ipv6          = each.value.metadata_options.http_protocol_ipv6
    http_put_response_hop_limit = local.metadata_on[each.key] ? each.value.metadata_options.http_put_response_hop_limit : null
    http_tokens                 = local.metadata_on[each.key] ? each.value.metadata_options.http_tokens : null
    instance_metadata_tags      = local.metadata_on[each.key] ? each.value.metadata_options.instance_metadata_tags : null
  }

  # The root volume first, then the others.
  dynamic "block_device_mappings" {
    for_each = concat(
      [{
        device_name  = each.value.root_block_device.device_name != null ? each.value.root_block_device.device_name : data.aws_ami.this[each.key].root_device_name
        no_device    = null
        virtual_name = null
        ebs          = merge(each.value.root_block_device, { snapshot_id = null })
      }],
      each.value.block_device_mappings
    )

    content {
      device_name  = block_device_mappings.value.device_name
      no_device    = block_device_mappings.value.no_device
      virtual_name = block_device_mappings.value.virtual_name

      dynamic "ebs" {
        for_each = block_device_mappings.value.ebs == null ? [] : [block_device_mappings.value.ebs]

        content {
          delete_on_termination      = ebs.value.delete_on_termination
          encrypted                  = ebs.value.encrypted
          iops                       = ebs.value.iops
          kms_key_id                 = ebs.value.kms_key_id
          snapshot_id                = ebs.value.snapshot_id
          throughput                 = ebs.value.throughput
          volume_initialization_rate = ebs.value.volume_initialization_rate
          volume_size                = ebs.value.volume_size
          volume_type                = ebs.value.volume_type
        }
      }
    }
  }

  # A public address can only be refused on a network interface, and the security groups then have
  # to be there too. With more than one interface AWS takes no answer about a public address.
  dynamic "network_interfaces" {
    for_each = each.value.network_interfaces

    content {
      associate_carrier_ip_address = network_interfaces.value.associate_carrier_ip_address
      associate_public_ip_address  = network_interfaces.value.network_interface_id == null && length(each.value.network_interfaces) == 1 ? each.value.associate_public_ip_address : null
      delete_on_termination        = network_interfaces.value.network_interface_id == null ? network_interfaces.value.delete_on_termination : null
      description                  = network_interfaces.value.description
      device_index                 = network_interfaces.value.device_index != null ? network_interfaces.value.device_index : network_interfaces.key
      ena_queue_count              = network_interfaces.value.ena_queue_count
      interface_type               = network_interfaces.value.interface_type
      ipv4_address_count           = network_interfaces.value.ipv4_address_count
      ipv4_addresses               = network_interfaces.value.ipv4_addresses
      ipv4_prefix_count            = network_interfaces.value.ipv4_prefix_count
      ipv4_prefixes                = network_interfaces.value.ipv4_prefixes
      ipv6_address_count           = network_interfaces.value.ipv6_address_count
      ipv6_addresses               = network_interfaces.value.ipv6_addresses
      ipv6_prefix_count            = network_interfaces.value.ipv6_prefix_count
      ipv6_prefixes                = network_interfaces.value.ipv6_prefixes
      network_card_index           = network_interfaces.value.network_card_index
      network_interface_id         = network_interfaces.value.network_interface_id
      primary_ipv6                 = network_interfaces.value.primary_ipv6
      private_ip_address           = network_interfaces.value.private_ip_address
      security_groups              = network_interfaces.value.network_interface_id != null ? null : (length(network_interfaces.value.security_groups) > 0 ? network_interfaces.value.security_groups : each.value.vpc_security_group_ids)

      dynamic "connection_tracking_specification" {
        for_each = network_interfaces.value.connection_tracking_specification == null ? [] : [network_interfaces.value.connection_tracking_specification]

        content {
          tcp_established_timeout = connection_tracking_specification.value.tcp_established_timeout
          udp_stream_timeout      = connection_tracking_specification.value.udp_stream_timeout
          udp_timeout             = connection_tracking_specification.value.udp_timeout
        }
      }

      dynamic "ena_srd_specification" {
        for_each = network_interfaces.value.ena_srd_specification == null ? [] : [network_interfaces.value.ena_srd_specification]

        content {
          ena_srd_enabled = ena_srd_specification.value.ena_srd_enabled

          dynamic "ena_srd_udp_specification" {
            for_each = ena_srd_specification.value.ena_srd_udp_enabled == null ? [] : [ena_srd_specification.value.ena_srd_udp_enabled]

            content {
              ena_srd_udp_enabled = ena_srd_udp_specification.value
            }
          }
        }
      }
    }
  }

  dynamic "secondary_interfaces" {
    for_each = each.value.secondary_interfaces

    content {
      delete_on_termination    = secondary_interfaces.value.delete_on_termination
      device_index             = secondary_interfaces.value.device_index
      interface_type           = secondary_interfaces.value.interface_type
      network_card_index       = secondary_interfaces.value.network_card_index
      private_ip_address_count = secondary_interfaces.value.private_ip_address_count
      private_ip_addresses     = secondary_interfaces.value.private_ip_addresses
      secondary_subnet_id      = secondary_interfaces.value.secondary_subnet_id
    }
  }

  dynamic "private_dns_name_options" {
    for_each = each.value.private_dns_name_options == null ? [] : [each.value.private_dns_name_options]

    content {
      enable_resource_name_dns_a_record    = private_dns_name_options.value.enable_resource_name_dns_a_record
      enable_resource_name_dns_aaaa_record = private_dns_name_options.value.enable_resource_name_dns_aaaa_record
      hostname_type                        = private_dns_name_options.value.hostname_type
    }
  }

  dynamic "network_performance_options" {
    for_each = each.value.network_performance_options == null ? [] : [each.value.network_performance_options]

    content {
      bandwidth_weighting = network_performance_options.value.bandwidth_weighting
    }
  }

  dynamic "iam_instance_profile" {
    for_each = each.value.role.create || each.value.iam_instance_profile != null ? [local.instance_profiles[each.key]] : []

    content {
      arn  = startswith(iam_instance_profile.value, "arn:") ? iam_instance_profile.value : null
      name = startswith(iam_instance_profile.value, "arn:") ? null : iam_instance_profile.value
    }
  }

  dynamic "monitoring" {
    for_each = each.value.monitoring ? [true] : []

    content {
      enabled = monitoring.value
    }
  }

  dynamic "hibernation_options" {
    for_each = each.value.hibernation ? [true] : []

    content {
      configured = hibernation_options.value
    }
  }

  dynamic "instance_market_options" {
    for_each = each.value.instance_market_options == null ? [] : [each.value.instance_market_options]

    content {
      market_type = instance_market_options.value.market_type

      dynamic "spot_options" {
        for_each = instance_market_options.value.spot_options == null ? [] : [instance_market_options.value.spot_options]

        content {
          max_price = spot_options.value.max_price
        }
      }
    }
  }

  dynamic "instance_requirements" {
    for_each = each.value.instance_requirements == null ? [] : [each.value.instance_requirements]

    content {
      accelerator_manufacturers                               = instance_requirements.value.accelerator_manufacturers
      accelerator_names                                       = instance_requirements.value.accelerator_names
      accelerator_types                                       = instance_requirements.value.accelerator_types
      allowed_instance_types                                  = instance_requirements.value.allowed_instance_types
      bare_metal                                              = instance_requirements.value.bare_metal
      burstable_performance                                   = instance_requirements.value.burstable_performance
      cpu_manufacturers                                       = instance_requirements.value.cpu_manufacturers
      excluded_instance_types                                 = instance_requirements.value.excluded_instance_types
      instance_generations                                    = instance_requirements.value.instance_generations
      local_storage                                           = instance_requirements.value.local_storage
      local_storage_types                                     = instance_requirements.value.local_storage_types
      max_spot_price_as_percentage_of_optimal_on_demand_price = instance_requirements.value.max_spot_price_as_percentage_of_optimal_on_demand_price
      on_demand_max_price_percentage_over_lowest_price        = instance_requirements.value.on_demand_max_price_percentage_over_lowest_price
      require_hibernate_support                               = instance_requirements.value.require_hibernate_support
      spot_max_price_percentage_over_lowest_price             = instance_requirements.value.spot_max_price_percentage_over_lowest_price

      memory_mib {
        min = instance_requirements.value.memory_mib.min
        max = instance_requirements.value.memory_mib.max
      }

      vcpu_count {
        min = instance_requirements.value.vcpu_count.min
        max = instance_requirements.value.vcpu_count.max
      }

      dynamic "accelerator_count" {
        for_each = instance_requirements.value.accelerator_count == null ? [] : [instance_requirements.value.accelerator_count]

        content {
          min = accelerator_count.value.min
          max = accelerator_count.value.max
        }
      }

      dynamic "accelerator_total_memory_mib" {
        for_each = instance_requirements.value.accelerator_total_memory_mib == null ? [] : [instance_requirements.value.accelerator_total_memory_mib]

        content {
          min = accelerator_total_memory_mib.value.min
          max = accelerator_total_memory_mib.value.max
        }
      }

      dynamic "baseline_ebs_bandwidth_mbps" {
        for_each = instance_requirements.value.baseline_ebs_bandwidth_mbps == null ? [] : [instance_requirements.value.baseline_ebs_bandwidth_mbps]

        content {
          min = baseline_ebs_bandwidth_mbps.value.min
          max = baseline_ebs_bandwidth_mbps.value.max
        }
      }

      dynamic "memory_gib_per_vcpu" {
        for_each = instance_requirements.value.memory_gib_per_vcpu == null ? [] : [instance_requirements.value.memory_gib_per_vcpu]

        content {
          min = memory_gib_per_vcpu.value.min
          max = memory_gib_per_vcpu.value.max
        }
      }

      dynamic "network_bandwidth_gbps" {
        for_each = instance_requirements.value.network_bandwidth_gbps == null ? [] : [instance_requirements.value.network_bandwidth_gbps]

        content {
          min = network_bandwidth_gbps.value.min
          max = network_bandwidth_gbps.value.max
        }
      }

      dynamic "network_interface_count" {
        for_each = instance_requirements.value.network_interface_count == null ? [] : [instance_requirements.value.network_interface_count]

        content {
          min = network_interface_count.value.min
          max = network_interface_count.value.max
        }
      }

      dynamic "total_local_storage_gb" {
        for_each = instance_requirements.value.total_local_storage_gb == null ? [] : [instance_requirements.value.total_local_storage_gb]

        content {
          min = total_local_storage_gb.value.min
          max = total_local_storage_gb.value.max
        }
      }
    }
  }


  dynamic "cpu_options" {
    for_each = each.value.cpu_options == null ? [] : [each.value.cpu_options]

    content {
      amd_sev_snp           = cpu_options.value.amd_sev_snp
      core_count            = cpu_options.value.core_count
      nested_virtualization = cpu_options.value.nested_virtualization
      threads_per_core      = cpu_options.value.threads_per_core
    }
  }

  dynamic "credit_specification" {
    for_each = each.value.credit_specification == null ? [] : [each.value.credit_specification]

    content {
      cpu_credits = credit_specification.value.cpu_credits
    }
  }

  dynamic "enclave_options" {
    for_each = each.value.enclave_options == null ? [] : [each.value.enclave_options]

    content {
      enabled = enclave_options.value.enabled
    }
  }

  dynamic "maintenance_options" {
    for_each = each.value.maintenance_options == null ? [] : [each.value.maintenance_options]

    content {
      auto_recovery = maintenance_options.value.auto_recovery
    }
  }

  dynamic "license_specification" {
    for_each = each.value.license_configuration_arns

    content {
      license_configuration_arn = license_specification.value
    }
  }

  dynamic "placement" {
    for_each = each.value.placement == null ? [] : [each.value.placement]

    content {
      affinity                = placement.value.affinity
      availability_zone       = placement.value.availability_zone
      group_id                = placement.value.group_id
      group_name              = placement.value.group_name
      host_id                 = placement.value.host_id
      host_resource_group_arn = placement.value.host_resource_group_arn
      partition_number        = placement.value.partition_number
      spread_domain           = placement.value.spread_domain
      tenancy                 = placement.value.tenancy
    }
  }

  dynamic "capacity_reservation_specification" {
    for_each = each.value.capacity_reservation_specification == null ? [] : [each.value.capacity_reservation_specification]

    content {
      capacity_reservation_preference = capacity_reservation_specification.value.capacity_reservation_preference

      dynamic "capacity_reservation_target" {
        for_each = capacity_reservation_specification.value.capacity_reservation_target == null ? [] : [capacity_reservation_specification.value.capacity_reservation_target]

        content {
          capacity_reservation_id                 = capacity_reservation_target.value.capacity_reservation_id
          capacity_reservation_resource_group_arn = capacity_reservation_target.value.capacity_reservation_resource_group_arn
        }
      }
    }
  }

  # The group's tags reach its instances and never their volumes, so those are tagged from here.
  dynamic "tag_specifications" {
    for_each = merge({ volume = {} }, each.value.tag_specifications)

    content {
      resource_type = tag_specifications.key
      tags          = merge(local.launch_template_tags[each.key], tag_specifications.value)
    }
  }
}

resource "aws_autoscaling_group" "this" {
  for_each = var.autoscaling_groups

  region = var.region
  name   = each.key

  min_size              = each.value.min_size
  max_size              = each.value.max_size
  desired_capacity      = each.value.desired_capacity
  desired_capacity_type = each.value.desired_capacity_type

  vpc_zone_identifier = length(each.value.vpc_zone_identifier) > 0 ? each.value.vpc_zone_identifier : null
  availability_zones  = length(each.value.availability_zones) > 0 ? each.value.availability_zones : null
  placement_group     = each.value.placement_group

  # An empty list takes the last one off, but the provider refuses even that beside traffic_source.
  target_group_arns = length(each.value.traffic_sources) > 0 ? null : each.value.target_group_arns
  load_balancers    = length(each.value.traffic_sources) > 0 ? null : each.value.load_balancers

  health_check_type         = local.health_check_types[each.key]
  health_check_grace_period = each.value.health_check_grace_period

  enabled_metrics     = local.enabled_metrics[each.key]
  metrics_granularity = each.value.metrics_granularity

  capacity_rebalance      = each.value.capacity_rebalance
  default_cooldown        = each.value.default_cooldown
  default_instance_warmup = each.value.default_instance_warmup
  max_instance_lifetime   = each.value.max_instance_lifetime
  protect_from_scale_in   = each.value.protect_from_scale_in
  suspended_processes     = each.value.suspended_processes
  termination_policies    = each.value.termination_policies

  wait_for_capacity_timeout        = each.value.wait_for_capacity_timeout
  wait_for_elb_capacity            = each.value.wait_for_elb_capacity
  min_elb_capacity                 = each.value.min_elb_capacity
  ignore_failed_scaling_activities = each.value.ignore_failed_scaling_activities

  force_delete            = each.value.force_delete
  force_delete_warm_pool  = each.value.force_delete_warm_pool
  service_linked_role_arn = each.value.service_linked_role_arn
  context                 = each.value.context

  dynamic "launch_template" {
    for_each = each.value.mixed_instances_policy == null ? [local.launch_template_references[each.key]] : []

    content {
      id      = launch_template.value.id
      name    = launch_template.value.name
      version = launch_template.value.version
    }
  }

  dynamic "mixed_instances_policy" {
    for_each = each.value.mixed_instances_policy == null ? [] : [each.value.mixed_instances_policy]

    content {
      instances_distribution {
        on_demand_allocation_strategy            = mixed_instances_policy.value.instances_distribution.on_demand_allocation_strategy
        on_demand_base_capacity                  = mixed_instances_policy.value.instances_distribution.on_demand_base_capacity
        on_demand_percentage_above_base_capacity = mixed_instances_policy.value.instances_distribution.on_demand_percentage_above_base_capacity
        spot_allocation_strategy                 = mixed_instances_policy.value.instances_distribution.spot_allocation_strategy
        spot_instance_pools                      = mixed_instances_policy.value.instances_distribution.spot_instance_pools
        spot_max_price                           = mixed_instances_policy.value.instances_distribution.spot_max_price
      }

      launch_template {
        launch_template_specification {
          launch_template_id   = local.launch_template_references[each.key].id
          launch_template_name = local.launch_template_references[each.key].name
          version              = local.launch_template_references[each.key].version
        }

        dynamic "override" {
          for_each = mixed_instances_policy.value.overrides

          content {
            instance_type     = override.value.instance_type
            weighted_capacity = override.value.weighted_capacity

            dynamic "launch_template_specification" {
              for_each = override.value.launch_template_specification == null ? [] : [override.value.launch_template_specification]

              content {
                launch_template_id   = launch_template_specification.value.launch_template_id
                launch_template_name = launch_template_specification.value.launch_template_name
                version              = launch_template_specification.value.version
              }
            }

            dynamic "instance_requirements" {
              for_each = override.value.instance_requirements == null ? [] : [override.value.instance_requirements]

              content {
                accelerator_manufacturers                               = instance_requirements.value.accelerator_manufacturers
                accelerator_names                                       = instance_requirements.value.accelerator_names
                accelerator_types                                       = instance_requirements.value.accelerator_types
                allowed_instance_types                                  = instance_requirements.value.allowed_instance_types
                bare_metal                                              = instance_requirements.value.bare_metal
                burstable_performance                                   = instance_requirements.value.burstable_performance
                cpu_manufacturers                                       = instance_requirements.value.cpu_manufacturers
                excluded_instance_types                                 = instance_requirements.value.excluded_instance_types
                instance_generations                                    = instance_requirements.value.instance_generations
                local_storage                                           = instance_requirements.value.local_storage
                local_storage_types                                     = instance_requirements.value.local_storage_types
                max_spot_price_as_percentage_of_optimal_on_demand_price = instance_requirements.value.max_spot_price_as_percentage_of_optimal_on_demand_price
                on_demand_max_price_percentage_over_lowest_price        = instance_requirements.value.on_demand_max_price_percentage_over_lowest_price
                require_hibernate_support                               = instance_requirements.value.require_hibernate_support
                spot_max_price_percentage_over_lowest_price             = instance_requirements.value.spot_max_price_percentage_over_lowest_price

                memory_mib {
                  min = instance_requirements.value.memory_mib.min
                  max = instance_requirements.value.memory_mib.max
                }

                vcpu_count {
                  min = instance_requirements.value.vcpu_count.min
                  max = instance_requirements.value.vcpu_count.max
                }

                dynamic "accelerator_count" {
                  for_each = instance_requirements.value.accelerator_count == null ? [] : [instance_requirements.value.accelerator_count]

                  content {
                    min = accelerator_count.value.min
                    max = accelerator_count.value.max
                  }
                }

                dynamic "accelerator_total_memory_mib" {
                  for_each = instance_requirements.value.accelerator_total_memory_mib == null ? [] : [instance_requirements.value.accelerator_total_memory_mib]

                  content {
                    min = accelerator_total_memory_mib.value.min
                    max = accelerator_total_memory_mib.value.max
                  }
                }

                dynamic "baseline_ebs_bandwidth_mbps" {
                  for_each = instance_requirements.value.baseline_ebs_bandwidth_mbps == null ? [] : [instance_requirements.value.baseline_ebs_bandwidth_mbps]

                  content {
                    min = baseline_ebs_bandwidth_mbps.value.min
                    max = baseline_ebs_bandwidth_mbps.value.max
                  }
                }

                dynamic "memory_gib_per_vcpu" {
                  for_each = instance_requirements.value.memory_gib_per_vcpu == null ? [] : [instance_requirements.value.memory_gib_per_vcpu]

                  content {
                    min = memory_gib_per_vcpu.value.min
                    max = memory_gib_per_vcpu.value.max
                  }
                }

                dynamic "network_bandwidth_gbps" {
                  for_each = instance_requirements.value.network_bandwidth_gbps == null ? [] : [instance_requirements.value.network_bandwidth_gbps]

                  content {
                    min = network_bandwidth_gbps.value.min
                    max = network_bandwidth_gbps.value.max
                  }
                }

                dynamic "network_interface_count" {
                  for_each = instance_requirements.value.network_interface_count == null ? [] : [instance_requirements.value.network_interface_count]

                  content {
                    min = network_interface_count.value.min
                    max = network_interface_count.value.max
                  }
                }

                dynamic "total_local_storage_gb" {
                  for_each = instance_requirements.value.total_local_storage_gb == null ? [] : [instance_requirements.value.total_local_storage_gb]

                  content {
                    min = total_local_storage_gb.value.min
                    max = total_local_storage_gb.value.max
                  }
                }
              }
            }

          }
        }
      }
    }
  }

  dynamic "instance_refresh" {
    for_each = each.value.instance_refresh.enabled ? [each.value.instance_refresh] : []

    content {
      strategy = instance_refresh.value.strategy
      triggers = instance_refresh.value.triggers

      preferences {
        auto_rollback                = instance_refresh.value.auto_rollback
        checkpoint_delay             = instance_refresh.value.checkpoint_delay
        checkpoint_percentages       = instance_refresh.value.checkpoint_percentages
        instance_warmup              = instance_refresh.value.instance_warmup
        max_healthy_percentage       = local.refresh_percentages[each.key].max
        min_healthy_percentage       = local.refresh_percentages[each.key].min
        scale_in_protected_instances = instance_refresh.value.scale_in_protected_instances
        skip_matching                = instance_refresh.value.skip_matching
        standby_instances            = instance_refresh.value.standby_instances

        dynamic "alarm_specification" {
          for_each = length(instance_refresh.value.alarms) == 0 ? [] : [instance_refresh.value.alarms]

          content {
            alarms = alarm_specification.value
          }
        }
      }
    }
  }

  dynamic "instance_maintenance_policy" {
    for_each = each.value.instance_maintenance_policy == null ? [] : [each.value.instance_maintenance_policy]

    content {
      max_healthy_percentage = instance_maintenance_policy.value.max_healthy_percentage
      min_healthy_percentage = instance_maintenance_policy.value.min_healthy_percentage
    }
  }

  dynamic "instance_lifecycle_policy" {
    for_each = each.value.instance_lifecycle_policy == null ? [] : [each.value.instance_lifecycle_policy]

    content {
      retention_triggers {
        terminate_hook_abandon = instance_lifecycle_policy.value.terminate_hook_abandon
      }
    }
  }

  dynamic "initial_lifecycle_hook" {
    for_each = each.value.initial_lifecycle_hooks

    content {
      name                    = initial_lifecycle_hook.key
      lifecycle_transition    = initial_lifecycle_hook.value.lifecycle_transition
      default_result          = initial_lifecycle_hook.value.default_result
      heartbeat_timeout       = initial_lifecycle_hook.value.heartbeat_timeout
      notification_metadata   = initial_lifecycle_hook.value.notification_metadata
      notification_target_arn = initial_lifecycle_hook.value.notification_target_arn
      role_arn                = initial_lifecycle_hook.value.role_arn
    }
  }

  dynamic "traffic_source" {
    for_each = each.value.traffic_sources

    content {
      identifier = traffic_source.value.identifier
      type       = traffic_source.value.type
    }
  }

  dynamic "availability_zone_distribution" {
    for_each = each.value.availability_zone_distribution == null ? [] : [each.value.availability_zone_distribution]

    content {
      capacity_distribution_strategy = availability_zone_distribution.value.capacity_distribution_strategy
    }
  }

  dynamic "capacity_reservation_specification" {
    for_each = each.value.capacity_reservation_specification == null ? [] : [each.value.capacity_reservation_specification]

    content {
      capacity_reservation_preference = capacity_reservation_specification.value.capacity_reservation_preference

      dynamic "capacity_reservation_target" {
        for_each = capacity_reservation_specification.value.capacity_reservation_target == null ? [] : [capacity_reservation_specification.value.capacity_reservation_target]

        content {
          capacity_reservation_ids                 = capacity_reservation_target.value.capacity_reservation_ids
          capacity_reservation_resource_group_arns = capacity_reservation_target.value.capacity_reservation_resource_group_arns
        }
      }
    }
  }

  dynamic "warm_pool" {
    for_each = each.value.warm_pool == null ? [] : [each.value.warm_pool]

    content {
      max_group_prepared_capacity = warm_pool.value.max_group_prepared_capacity
      min_size                    = warm_pool.value.min_size
      pool_state                  = warm_pool.value.pool_state

      dynamic "instance_reuse_policy" {
        for_each = warm_pool.value.instance_reuse_policy == null ? [] : [warm_pool.value.instance_reuse_policy]

        content {
          reuse_on_scale_in = instance_reuse_policy.value.reuse_on_scale_in
        }
      }
    }
  }

  dynamic "tag" {
    for_each = merge(var.tags, { Name = each.key }, each.value.tags)

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  timeouts {
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }

  # SSM Agent calls Systems Manager when an instance first starts. An agent that is refused then waits
  # minutes before it tries again.
  depends_on = [
    aws_iam_role_policy.this,
    aws_iam_role_policy_attachment.this,
  ]
}

resource "aws_autoscaling_policy" "this" {
  for_each = local.scaling_policies

  region = var.region

  autoscaling_group_name = aws_autoscaling_group.this[each.value.group].name
  name                   = each.value.name
  policy_type            = each.value.policy_type
  enabled                = each.value.enabled

  adjustment_type           = each.value.adjustment_type
  cooldown                  = each.value.cooldown
  estimated_instance_warmup = each.value.estimated_instance_warmup
  metric_aggregation_type   = each.value.metric_aggregation_type
  min_adjustment_magnitude  = each.value.min_adjustment_magnitude
  scaling_adjustment        = each.value.scaling_adjustment

  dynamic "step_adjustment" {
    for_each = each.value.step_adjustments

    content {
      metric_interval_lower_bound = step_adjustment.value.metric_interval_lower_bound
      metric_interval_upper_bound = step_adjustment.value.metric_interval_upper_bound
      scaling_adjustment          = step_adjustment.value.scaling_adjustment
    }
  }

  dynamic "target_tracking_configuration" {
    for_each = each.value.target_tracking_configuration == null ? [] : [each.value.target_tracking_configuration]

    content {
      target_value     = target_tracking_configuration.value.target_value
      disable_scale_in = target_tracking_configuration.value.disable_scale_in

      dynamic "predefined_metric_specification" {
        for_each = target_tracking_configuration.value.predefined_metric_specification == null ? [] : [target_tracking_configuration.value.predefined_metric_specification]

        content {
          predefined_metric_type = predefined_metric_specification.value.predefined_metric_type
          resource_label         = predefined_metric_specification.value.resource_label
        }
      }

      dynamic "customized_metric_specification" {
        for_each = target_tracking_configuration.value.customized_metric_specification == null ? [] : [target_tracking_configuration.value.customized_metric_specification]

        content {
          metric_name = customized_metric_specification.value.metric_name
          namespace   = customized_metric_specification.value.namespace
          period      = customized_metric_specification.value.period
          statistic   = customized_metric_specification.value.statistic
          unit        = customized_metric_specification.value.unit

          dynamic "metric_dimension" {
            for_each = customized_metric_specification.value.metric_dimensions

            content {
              name  = metric_dimension.key
              value = metric_dimension.value
            }
          }

          dynamic "metrics" {
            for_each = customized_metric_specification.value.metrics

            content {
              id          = metrics.value.id
              expression  = metrics.value.expression
              label       = metrics.value.label
              return_data = metrics.value.return_data

              dynamic "metric_stat" {
                for_each = metrics.value.metric_stat == null ? [] : [metrics.value.metric_stat]

                content {
                  stat   = metric_stat.value.stat
                  unit   = metric_stat.value.unit
                  period = metric_stat.value.period

                  metric {
                    metric_name = metric_stat.value.metric_name
                    namespace   = metric_stat.value.namespace

                    dynamic "dimensions" {
                      for_each = metric_stat.value.dimensions

                      content {
                        name  = dimensions.key
                        value = dimensions.value
                      }
                    }
                  }
                }
              }
            }
          }

        }
      }
    }
  }

  dynamic "predictive_scaling_configuration" {
    for_each = each.value.predictive_scaling_configuration == null ? [] : [each.value.predictive_scaling_configuration]

    content {
      max_capacity_breach_behavior = predictive_scaling_configuration.value.max_capacity_breach_behavior
      max_capacity_buffer          = predictive_scaling_configuration.value.max_capacity_buffer
      mode                         = predictive_scaling_configuration.value.mode
      scheduling_buffer_time       = predictive_scaling_configuration.value.scheduling_buffer_time

      dynamic "metric_specification" {
        for_each = [predictive_scaling_configuration.value.metric_specification]

        content {
          target_value = metric_specification.value.target_value

          dynamic "predefined_metric_pair_specification" {
            for_each = metric_specification.value.predefined_metric_pair_specification == null ? [] : [metric_specification.value.predefined_metric_pair_specification]

            content {
              predefined_metric_type = predefined_metric_pair_specification.value.predefined_metric_type
              resource_label         = predefined_metric_pair_specification.value.resource_label
            }
          }

          dynamic "predefined_load_metric_specification" {
            for_each = metric_specification.value.predefined_load_metric_specification == null ? [] : [metric_specification.value.predefined_load_metric_specification]

            content {
              predefined_metric_type = predefined_load_metric_specification.value.predefined_metric_type
              resource_label         = predefined_load_metric_specification.value.resource_label
            }
          }

          dynamic "predefined_scaling_metric_specification" {
            for_each = metric_specification.value.predefined_scaling_metric_specification == null ? [] : [metric_specification.value.predefined_scaling_metric_specification]

            content {
              predefined_metric_type = predefined_scaling_metric_specification.value.predefined_metric_type
              resource_label         = predefined_scaling_metric_specification.value.resource_label
            }
          }

          dynamic "customized_load_metric_specification" {
            for_each = metric_specification.value.customized_load_metric_specification == null ? [] : [metric_specification.value.customized_load_metric_specification]

            content {
              dynamic "metric_data_queries" {
                for_each = customized_load_metric_specification.value.metric_data_queries

                content {
                  id          = metric_data_queries.value.id
                  expression  = metric_data_queries.value.expression
                  label       = metric_data_queries.value.label
                  return_data = metric_data_queries.value.return_data

                  dynamic "metric_stat" {
                    for_each = metric_data_queries.value.metric_stat == null ? [] : [metric_data_queries.value.metric_stat]

                    content {
                      stat = metric_stat.value.stat
                      unit = metric_stat.value.unit

                      metric {
                        metric_name = metric_stat.value.metric_name
                        namespace   = metric_stat.value.namespace

                        dynamic "dimensions" {
                          for_each = metric_stat.value.dimensions

                          content {
                            name  = dimensions.key
                            value = dimensions.value
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          dynamic "customized_scaling_metric_specification" {
            for_each = metric_specification.value.customized_scaling_metric_specification == null ? [] : [metric_specification.value.customized_scaling_metric_specification]

            content {
              dynamic "metric_data_queries" {
                for_each = customized_scaling_metric_specification.value.metric_data_queries

                content {
                  id          = metric_data_queries.value.id
                  expression  = metric_data_queries.value.expression
                  label       = metric_data_queries.value.label
                  return_data = metric_data_queries.value.return_data

                  dynamic "metric_stat" {
                    for_each = metric_data_queries.value.metric_stat == null ? [] : [metric_data_queries.value.metric_stat]

                    content {
                      stat = metric_stat.value.stat
                      unit = metric_stat.value.unit

                      metric {
                        metric_name = metric_stat.value.metric_name
                        namespace   = metric_stat.value.namespace

                        dynamic "dimensions" {
                          for_each = metric_stat.value.dimensions

                          content {
                            name  = dimensions.key
                            value = dimensions.value
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          dynamic "customized_capacity_metric_specification" {
            for_each = metric_specification.value.customized_capacity_metric_specification == null ? [] : [metric_specification.value.customized_capacity_metric_specification]

            content {
              dynamic "metric_data_queries" {
                for_each = customized_capacity_metric_specification.value.metric_data_queries

                content {
                  id          = metric_data_queries.value.id
                  expression  = metric_data_queries.value.expression
                  label       = metric_data_queries.value.label
                  return_data = metric_data_queries.value.return_data

                  dynamic "metric_stat" {
                    for_each = metric_data_queries.value.metric_stat == null ? [] : [metric_data_queries.value.metric_stat]

                    content {
                      stat = metric_stat.value.stat
                      unit = metric_stat.value.unit

                      metric {
                        metric_name = metric_stat.value.metric_name
                        namespace   = metric_stat.value.namespace

                        dynamic "dimensions" {
                          for_each = metric_stat.value.dimensions

                          content {
                            name  = dimensions.key
                            value = dimensions.value
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }

        }
      }
    }
  }
}

# The provider sends 0 for a size that is left out, and leaves a size alone when it is -1.
resource "aws_autoscaling_schedule" "this" {
  for_each = local.schedules

  region = var.region

  autoscaling_group_name = aws_autoscaling_group.this[each.value.group].name
  scheduled_action_name  = each.value.name

  min_size         = each.value.min_size != null ? each.value.min_size : -1
  max_size         = each.value.max_size != null ? each.value.max_size : -1
  desired_capacity = each.value.desired_capacity != null ? each.value.desired_capacity : -1

  recurrence = each.value.recurrence
  time_zone  = each.value.time_zone
  start_time = each.value.start_time
  end_time   = each.value.end_time
}

resource "aws_autoscaling_lifecycle_hook" "this" {
  for_each = local.lifecycle_hooks

  region = var.region

  autoscaling_group_name  = aws_autoscaling_group.this[each.value.group].name
  name                    = each.value.name
  lifecycle_transition    = each.value.lifecycle_transition
  default_result          = each.value.default_result
  heartbeat_timeout       = each.value.heartbeat_timeout
  notification_metadata   = each.value.notification_metadata
  notification_target_arn = each.value.notification_target_arn
  role_arn                = each.value.role_arn
}

# --- The role and its instance profile --------------------------------------------------------------

locals {
  # The names of the inline policies that the module writes itself.
  session_manager_policy_name = "session-manager"
  statements_policy_name      = "policy-statements"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "EC2"
      Effect    = "Allow"
      Action    = ["sts:AssumeRole"]
      Principal = { Service = ["ec2.amazonaws.com"] }
    }]
  })

  # What SSM Agent calls for Session Manager and nothing else. The managed policy
  # AmazonSSMManagedInstanceCore also reads every parameter of the account.
  # https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-create-iam-instance-profile.html
  session_manager_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "SessionManager"
      Effect = "Allow"
      Action = [
        "ssm:UpdateInstanceInformation", "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel",
        "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel",
      ]
      Resource = ["*"]
    }]
  })

  # policy_statements as one policy. Conditions with the same test share its block, which is how IAM
  # has them.
  statements_policies = {
    for name, role in local.roles : name => jsonencode({
      Version = "2012-10-17"
      Statement = [
        for sid, s in role.policy_statements : merge(
          { Sid = sid, Effect = s.effect },
          { for key, values in { Action = s.actions, NotAction = s.not_actions, Resource = s.resources, NotResource = s.not_resources } : key => values if values != null },
          {
            for conditions in [s.conditions] : "Condition" => {
              for test in distinct([for c in conditions : c.test]) : test => { for c in conditions : c.variable => c.values if c.test == test }
            } if length(conditions) > 0
          }
        )
      ]
    }) if length(role.policy_statements) > 0
  }

  # What goes on the roles, keyed "<group>/<policy>".
  inline_policies = merge([
    for name, role in local.roles : {
      for policy_name, json in merge(
        { for json in [local.session_manager_policy] : local.session_manager_policy_name => json if role.session_manager },
        { for json in [lookup(local.statements_policies, name, null)] : local.statements_policy_name => json if contains(keys(local.statements_policies), name) },
        role.policies
      ) : "${name}/${policy_name}" => { group = name, name = policy_name, json = json }
    }
  ]...)

  # Keyed by place in the list, because the ARN of a policy made in the same apply is not known at plan.
  managed_policies = merge([
    for name, role in local.roles : { for i, arn in role.policy_arns : "${name}/${i}" => { group = name, arn = arn } }
  ]...)
}

# inline_policy and managed_policy_arns are left out: the two resources below hold a role's policies.
# A new name or path makes a new role, which comes before the old one goes so that the launch template can
# move over to it.
resource "aws_iam_role" "this" {
  for_each = local.roles

  name                  = each.value.name != null ? each.value.name : each.key
  path                  = each.value.path
  description           = each.value.description != null ? each.value.description : "Role of the instances of the Auto Scaling group ${each.key}."
  assume_role_policy    = local.assume_role_policy
  max_session_duration  = each.value.max_session_duration
  permissions_boundary  = each.value.permissions_boundary
  force_detach_policies = each.value.force_detach_policies

  tags = merge(var.tags, each.value.tags)

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_iam_role_policy" "this" {
  for_each = local.inline_policies

  role   = aws_iam_role.this[each.value.group].id
  name   = each.value.name
  policy = each.value.json

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_iam_role_policy_attachment" "this" {
  for_each = local.managed_policies

  role       = aws_iam_role.this[each.value.group].id
  policy_arn = each.value.arn

  lifecycle {
    create_before_destroy = true
  }
}

# An instance takes its role through this, which has the role's own name and path.
resource "aws_iam_instance_profile" "this" {
  for_each = local.roles

  name = aws_iam_role.this[each.key].name
  path = each.value.path
  role = aws_iam_role.this[each.key].name

  tags = merge(var.tags, each.value.tags)

  lifecycle {
    create_before_destroy = true
  }
}

# --- Who may open a session -------------------------------------------------------------------------

locals {
  # arn:<partition>:<service>:<Region>:<account id>, taken from each group's own ARN.
  service_arns = {
    for name, g in aws_autoscaling_group.this : name => {
      for service in ["ec2", "ssm"] : service => replace(split(":autoScalingGroup:", g.arn)[0], ":autoscaling:", ":${service}:")
    }
  }

  # Each group by its name, and all of them together under a key that no name can have.
  connect_targets = merge({ for name in keys(var.autoscaling_groups) : name => [name] }, { "/" = keys(var.autoscaling_groups) })

  # The instances of a group come and go, so they are known by the tag that Auto Scaling puts on each one
  # as it starts. Nobody can write or change a tag whose key begins with aws:.
  # https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-tagging.html
  #
  # A session is opened on an instance with a document. SSM-SessionManagerRunShell is the one that a
  # start-session without a document name takes, and no other is allowed here, so there is a shell and no
  # port forwarding.
  # https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-default-session-document.html
  connect_policies = {
    for key, names in local.connect_targets : key => jsonencode({
      Version = "2012-10-17"
      Statement = [
        # Which instances a group has now, for session_commands. This action takes no resource but *.
        # https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazonec2autoscaling.html
        {
          Sid      = "FindInstances"
          Effect   = "Allow"
          Action   = ["autoscaling:DescribeAutoScalingGroups"]
          Resource = ["*"]
        },
        {
          Sid       = "ReachInstances"
          Effect    = "Allow"
          Action    = ["ssm:GetConnectionStatus", "ssm:StartSession"]
          Resource  = distinct([for name in names : "${local.service_arns[name].ec2}:instance/*"])
          Condition = { StringEquals = { "ssm:resourceTag/aws:autoscaling:groupName" = names } }
        },
        {
          Sid      = "OpenShell"
          Effect   = "Allow"
          Action   = ["ssm:StartSession"]
          Resource = distinct([for name in names : "${local.service_arns[name].ssm}:document/SSM-SessionManagerRunShell"])
        },
        # Session Manager tags a session with the id of whoever started it, so nobody gets into the
        # session of somebody else.
        # https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-restrict-access-examples.html
        {
          Sid       = "UseOwnSessions"
          Effect    = "Allow"
          Action    = ["ssm:ResumeSession", "ssm:TerminateSession", "ssmmessages:OpenDataChannel"]
          Resource  = distinct([for name in names : "${local.service_arns[name].ssm}:session/*"])
          Condition = { StringEquals = { "ssm:resourceTag/aws:ssmmessages:session-id" = "$${aws:userid}" } }
        },
      ]
    })
  }

  # Opens a shell on the first instance of a group that is in service. Single quotes only, so that it can
  # be copied from the output as it is.
  session_commands = {
    for name, g in aws_autoscaling_group.this : name => join(" ", [
      "aws ssm start-session --region ${g.region} --target $(aws autoscaling describe-auto-scaling-groups --region ${g.region}",
      "--auto-scaling-group-names '${g.name}' --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`]|[0].InstanceId' --output text)",
    ])
  }
}
