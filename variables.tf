variable "autoscaling_groups" {
  description = <<-EOT
    EC2 Auto Scaling groups to create, keyed by name. The name is up to 255 characters with no space,
    colon or slash, and 3 to 125 letters, digits and ( ) . _ - when the launch template is made
    here, because the template takes the same name. min_size, max_size and vpc_zone_identifier (the
    ids of the subnets) are what a group needs, and one of launch_template, launch_template_id and
    launch_template_name.

    LAUNCH TEMPLATE: launch_template makes one. It needs an image_id, an instance_type (or
    instance_requirements) and vpc_security_group_ids: there is no default image and no default
    size. The role of the instances and its instance profile are made here, and Session Manager reaches
    them through no open port. Secure defaults, each of which can be changed for a group:
    - IMDSv2 only: metadata_options has http_tokens = required, a http_put_response_hop_limit of 1,
      which keeps a container on the instance away from the instance's credentials (2 lets it reach
      them), and instance_metadata_tags = disabled. http_endpoint = disabled turns the metadata
      service off.
    - encrypted disks: the root volume and every volume in block_device_mappings have encrypted =
      true, with the AWS managed key aws/ebs unless kms_key_id gives the ARN of another.
    - no public address: associate_public_ip_address = false, whatever the subnet says.
    - no SSH key: key_name is unset. Session Manager needs none.
    - a role of their own: role.create = true makes a role that EC2 can assume and the instance profile
      that holds it, with what Session Manager needs (role.session_manager = true) and nothing else.

    ROLE: launch_template.role. It trusts ec2.amazonaws.com. Add to it with:
    - policies, a map of name to a policy document as JSON, each an inline policy of the role. This is
      where a ready policy from another module goes.
    - policy_statements, keyed by Sid, each with actions or not_actions, resources or not_resources,
      effect (Allow unless set) and conditions.
    - policy_arns, a list of managed policies. Add new ones at the end: they are kept by their place.
    A policy is changed in place, and no instance is replaced. name is the name of the role and of its
    instance profile, and is the group's unless set. IAM takes 1 to 64 letters, digits and the characters
    + = , . @ _ and - there, and has one set of names for the whole account, whatever the Region. To
    change path, change name with it: the new role is made before the old one is deleted.
    session_manager = false leaves out the policy for Session Manager, for an account where Default Host
    Management Configuration does that part.
    Set create = false to bring an instance profile of your own in iam_instance_profile, by its name or
    its ARN. The output session_manager_policy_json has what its role needs for Session Manager.

    root_block_device sets the root volume: volume_size (that of the image when unset), volume_type
    (gp3), iops, throughput, volume_initialization_rate, kms_key_id, delete_on_termination (true)
    and device_name, which is read from the image when unset. block_device_mappings adds volumes,
    each with a device_name and ebs, or a virtual_name for an instance store volume.

    user_data is plain text, up to 16 KB, and the module encodes it. user_data_base64 takes what is
    encoded already. It is stored in the state, and anything on the instance can read it: no secrets.

    network_interfaces replaces the one interface that the module makes. An interface without
    security_groups takes vpc_security_group_ids. instance_market_options = {} asks for Spot
    Instances. tag_specifications adds tags by resource type (volume, network-interface).

    A template made elsewhere is given by launch_template_id or launch_template_name, and
    launch_template_version ($Default when unset). Give the version as a number, by reference:
    $Latest and $Default never start an instance refresh. With a template made here the version is
    its latest one, and launch_template_version pins another.

    mixed_instances_policy starts several instance types, On-Demand and Spot, from that template.
    overrides lists the types in order of preference, or the instance_requirements to choose them by.
    Spot capacity comes from the price-capacity-optimized pools unless you say otherwise.

    INSTANCE REFRESH: on by default. A new version of the template, or a change of
    mixed_instances_policy, replaces the instances a few at a time, with 90 to 100 percent of the
    group healthy. triggers names other arguments whose change does so too. enabled = false turns it off.
    min_healthy_percentage and max_healthy_percentage come from instance_maintenance_policy when that
    is set and they are not. scale_in_protected_instances and standby_instances are Ignore: such
    instances keep the old version.

    SIZE: desired_capacity is unset, so that scaling policies and schedules own it. Set, it is put
    back at every apply. scaling_policies are keyed by name, each with a policy_type
    (TargetTrackingScaling unless you say otherwise, StepScaling, SimpleScaling or PredictiveScaling)
    and its settings. schedules are keyed by name, each with at least one of min_size, max_size and
    desired_capacity, and a recurrence (five cron fields, in UTC or in time_zone) or a start_time. A
    size left out is left alone.

    HEALTH AND TRAFFIC: target_group_arns, load_balancers (Classic) or traffic_sources.
    health_check_type is then ELB (VPC_LATTICE for a vpc-lattice source), and EC2 without any. The
    lists are complete: a target group attached to the group elsewhere is taken off.

    LIFECYCLE HOOKS: lifecycle_hooks can be changed at any time, and are made after the group, so the
    first instances miss them. initial_lifecycle_hooks catch the first ones too, and a change of
    them replaces the group.

    AWS's own defaults, written out: default_cooldown 300, capacity_rebalance, protect_from_scale_in
    and force_delete false, max_instance_lifetime 0 (no limit) and termination_policies Default.
    default_instance_warmup has none. enabled_metrics is every group metric, and [] turns them off.

    tags are added to the module's tags, on the group, its template, its instances and their volumes.
    timeouts sets the timeouts; each key left unset uses the provider's default.
  EOT
  type = map(object({
    min_size              = number
    max_size              = number
    desired_capacity      = optional(number)
    desired_capacity_type = optional(string)

    vpc_zone_identifier = optional(list(string), [])
    availability_zones  = optional(list(string), [])
    availability_zone_distribution = optional(object({
      capacity_distribution_strategy = optional(string, "balanced-best-effort")
    }))
    placement_group = optional(string)

    launch_template_id      = optional(string)
    launch_template_name    = optional(string)
    launch_template_version = optional(string)

    launch_template = optional(object({
      image_id      = string
      instance_type = optional(string)
      instance_requirements = optional(object({
        memory_mib = object({
          min = number
          max = optional(number)
        })
        vcpu_count = object({
          min = number
          max = optional(number)
        })
        accelerator_manufacturers                               = optional(set(string))
        accelerator_names                                       = optional(set(string))
        accelerator_types                                       = optional(set(string))
        allowed_instance_types                                  = optional(set(string))
        bare_metal                                              = optional(string)
        burstable_performance                                   = optional(string)
        cpu_manufacturers                                       = optional(set(string))
        excluded_instance_types                                 = optional(set(string))
        instance_generations                                    = optional(set(string))
        local_storage                                           = optional(string)
        local_storage_types                                     = optional(set(string))
        max_spot_price_as_percentage_of_optimal_on_demand_price = optional(number)
        on_demand_max_price_percentage_over_lowest_price        = optional(number)
        require_hibernate_support                               = optional(bool)
        spot_max_price_percentage_over_lowest_price             = optional(number)
        accelerator_count = optional(object({
          min = optional(number)
          max = optional(number)
        }))
        accelerator_total_memory_mib = optional(object({
          min = optional(number)
          max = optional(number)
        }))
        baseline_ebs_bandwidth_mbps = optional(object({
          min = optional(number)
          max = optional(number)
        }))
        memory_gib_per_vcpu = optional(object({
          min = optional(number)
          max = optional(number)
        }))
        network_bandwidth_gbps = optional(object({
          min = optional(number)
          max = optional(number)
        }))
        network_interface_count = optional(object({
          min = optional(number)
          max = optional(number)
        }))
        total_local_storage_gb = optional(object({
          min = optional(number)
          max = optional(number)
        }))
      }))

      description            = optional(string)
      default_version        = optional(number)
      update_default_version = optional(bool, true)

      vpc_security_group_ids      = optional(list(string), [])
      associate_public_ip_address = optional(bool, false)
      network_interfaces = optional(list(object({
        associate_carrier_ip_address = optional(bool)
        delete_on_termination        = optional(bool, true)
        description                  = optional(string)
        device_index                 = optional(number)
        ena_queue_count              = optional(number)
        interface_type               = optional(string)
        ipv4_address_count           = optional(number)
        ipv4_addresses               = optional(set(string))
        ipv4_prefix_count            = optional(number)
        ipv4_prefixes                = optional(set(string))
        ipv6_address_count           = optional(number)
        ipv6_addresses               = optional(set(string))
        ipv6_prefix_count            = optional(number)
        ipv6_prefixes                = optional(set(string))
        network_card_index           = optional(number)
        network_interface_id         = optional(string)
        primary_ipv6                 = optional(bool)
        private_ip_address           = optional(string)
        security_groups              = optional(list(string), [])
        connection_tracking_specification = optional(object({
          tcp_established_timeout = optional(number)
          udp_stream_timeout      = optional(number)
          udp_timeout             = optional(number)
        }))
        ena_srd_specification = optional(object({
          ena_srd_enabled     = optional(bool)
          ena_srd_udp_enabled = optional(bool)
        }))
      })), [{}])
      secondary_interfaces = optional(list(object({
        secondary_subnet_id      = string
        delete_on_termination    = optional(bool)
        device_index             = optional(number)
        interface_type           = optional(string)
        network_card_index       = optional(number)
        private_ip_address_count = optional(number)
        private_ip_addresses     = optional(set(string))
      })), [])
      private_dns_name_options = optional(object({
        enable_resource_name_dns_a_record    = optional(bool)
        enable_resource_name_dns_aaaa_record = optional(bool)
        hostname_type                        = optional(string)
      }))
      network_performance_options = optional(object({
        bandwidth_weighting = string
      }))

      iam_instance_profile = optional(string)
      role = optional(object({
        create                = optional(bool, true)
        session_manager       = optional(bool, true)
        name                  = optional(string)
        path                  = optional(string, "/")
        description           = optional(string)
        permissions_boundary  = optional(string)
        max_session_duration  = optional(number, 3600)
        force_detach_policies = optional(bool, true)
        policy_arns           = optional(list(string), [])
        policies              = optional(map(string), {})
        policy_statements = optional(map(object({
          effect        = optional(string, "Allow")
          actions       = optional(list(string))
          not_actions   = optional(list(string))
          resources     = optional(list(string))
          not_resources = optional(list(string))
          conditions = optional(list(object({
            test     = string
            variable = string
            values   = list(string)
          })), [])
        })), {})
        tags = optional(map(string), {})
      }), {})

      key_name = optional(string)
      metadata_options = optional(object({
        http_endpoint               = optional(string, "enabled")
        http_protocol_ipv6          = optional(string, "disabled")
        http_put_response_hop_limit = optional(number, 1)
        http_tokens                 = optional(string, "required")
        instance_metadata_tags      = optional(string, "disabled")
      }), {})

      user_data        = optional(string)
      user_data_base64 = optional(string)

      root_block_device = optional(object({
        device_name                = optional(string)
        delete_on_termination      = optional(bool, true)
        encrypted                  = optional(bool, true)
        iops                       = optional(number)
        kms_key_id                 = optional(string)
        throughput                 = optional(number)
        volume_initialization_rate = optional(number)
        volume_size                = optional(number)
        volume_type                = optional(string, "gp3")
      }), {})
      block_device_mappings = optional(list(object({
        device_name  = string
        no_device    = optional(string)
        virtual_name = optional(string)
        ebs = optional(object({
          delete_on_termination      = optional(bool, true)
          encrypted                  = optional(bool, true)
          iops                       = optional(number)
          kms_key_id                 = optional(string)
          snapshot_id                = optional(string)
          throughput                 = optional(number)
          volume_initialization_rate = optional(number)
          volume_size                = optional(number)
          volume_type                = optional(string, "gp3")
        }))
      })), [])

      placement = optional(object({
        affinity                = optional(string)
        availability_zone       = optional(string)
        group_id                = optional(string)
        group_name              = optional(string)
        host_id                 = optional(string)
        host_resource_group_arn = optional(string)
        partition_number        = optional(number)
        spread_domain           = optional(string)
        tenancy                 = optional(string)
      }))
      capacity_reservation_specification = optional(object({
        capacity_reservation_preference = optional(string)
        capacity_reservation_target = optional(object({
          capacity_reservation_id                 = optional(string)
          capacity_reservation_resource_group_arn = optional(string)
        }))
      }))
      instance_market_options = optional(object({
        market_type = optional(string, "spot")
        spot_options = optional(object({
          max_price = string
        }))
      }))

      disable_api_stop                     = optional(bool, false)
      disable_api_termination              = optional(bool, false)
      ebs_optimized                        = optional(bool)
      hibernation                          = optional(bool, false)
      instance_initiated_shutdown_behavior = optional(string)
      kernel_id                            = optional(string)
      license_configuration_arns           = optional(set(string), [])
      monitoring                           = optional(bool, false)
      ram_disk_id                          = optional(string)

      cpu_options = optional(object({
        amd_sev_snp           = optional(string)
        core_count            = optional(number)
        nested_virtualization = optional(string)
        threads_per_core      = optional(number)
      }))
      credit_specification = optional(object({
        cpu_credits = string
      }))
      enclave_options = optional(object({
        enabled = bool
      }))
      maintenance_options = optional(object({
        auto_recovery = string
      }))

      tag_specifications = optional(map(map(string)), {})
    }))

    mixed_instances_policy = optional(object({
      instances_distribution = optional(object({
        on_demand_allocation_strategy            = optional(string)
        on_demand_base_capacity                  = optional(number, 0)
        on_demand_percentage_above_base_capacity = optional(number, 100)
        spot_allocation_strategy                 = optional(string, "price-capacity-optimized")
        spot_instance_pools                      = optional(number)
        spot_max_price                           = optional(string)
      }), {})
      overrides = optional(list(object({
        instance_type     = optional(string)
        weighted_capacity = optional(string)
        launch_template_specification = optional(object({
          launch_template_id   = optional(string)
          launch_template_name = optional(string)
          version              = optional(string)
        }))
        instance_requirements = optional(object({
          memory_mib = object({
            min = number
            max = optional(number)
          })
          vcpu_count = object({
            min = number
            max = optional(number)
          })
          accelerator_manufacturers                               = optional(set(string))
          accelerator_names                                       = optional(set(string))
          accelerator_types                                       = optional(set(string))
          allowed_instance_types                                  = optional(set(string))
          bare_metal                                              = optional(string)
          burstable_performance                                   = optional(string)
          cpu_manufacturers                                       = optional(set(string))
          excluded_instance_types                                 = optional(set(string))
          instance_generations                                    = optional(set(string))
          local_storage                                           = optional(string)
          local_storage_types                                     = optional(set(string))
          max_spot_price_as_percentage_of_optimal_on_demand_price = optional(number)
          on_demand_max_price_percentage_over_lowest_price        = optional(number)
          require_hibernate_support                               = optional(bool)
          spot_max_price_percentage_over_lowest_price             = optional(number)
          accelerator_count = optional(object({
            min = optional(number)
            max = optional(number)
          }))
          accelerator_total_memory_mib = optional(object({
            min = optional(number)
            max = optional(number)
          }))
          baseline_ebs_bandwidth_mbps = optional(object({
            min = optional(number)
            max = optional(number)
          }))
          memory_gib_per_vcpu = optional(object({
            min = optional(number)
            max = optional(number)
          }))
          network_bandwidth_gbps = optional(object({
            min = optional(number)
            max = optional(number)
          }))
          network_interface_count = optional(object({
            min = optional(number)
            max = optional(number)
          }))
          total_local_storage_gb = optional(object({
            min = optional(number)
            max = optional(number)
          }))
        }))
      })), [])
    }))

    instance_refresh = optional(object({
      enabled                      = optional(bool, true)
      strategy                     = optional(string, "Rolling")
      triggers                     = optional(set(string))
      alarms                       = optional(list(string), [])
      auto_rollback                = optional(bool, false)
      checkpoint_delay             = optional(number)
      checkpoint_percentages       = optional(list(number))
      instance_warmup              = optional(number)
      max_healthy_percentage       = optional(number)
      min_healthy_percentage       = optional(number)
      scale_in_protected_instances = optional(string, "Ignore")
      skip_matching                = optional(bool, false)
      standby_instances            = optional(string, "Ignore")
    }), {})
    instance_maintenance_policy = optional(object({
      max_healthy_percentage = number
      min_healthy_percentage = number
    }))
    instance_lifecycle_policy = optional(object({
      terminate_hook_abandon = string
    }))

    target_group_arns = optional(list(string), [])
    load_balancers    = optional(list(string), [])
    traffic_sources = optional(list(object({
      identifier = string
      type       = optional(string, "elbv2")
    })), [])

    health_check_type         = optional(string)
    health_check_grace_period = optional(number, 300)

    enabled_metrics     = optional(set(string))
    metrics_granularity = optional(string, "1Minute")

    capacity_rebalance      = optional(bool, false)
    default_cooldown        = optional(number, 300)
    default_instance_warmup = optional(number)
    max_instance_lifetime   = optional(number, 0)
    protect_from_scale_in   = optional(bool, false)
    suspended_processes     = optional(set(string), [])
    termination_policies    = optional(list(string), ["Default"])

    wait_for_capacity_timeout        = optional(string, "10m")
    wait_for_elb_capacity            = optional(number)
    min_elb_capacity                 = optional(number)
    ignore_failed_scaling_activities = optional(bool, false)

    force_delete            = optional(bool, false)
    force_delete_warm_pool  = optional(bool, false)
    service_linked_role_arn = optional(string)
    context                 = optional(string)

    capacity_reservation_specification = optional(object({
      capacity_reservation_preference = optional(string)
      capacity_reservation_target = optional(object({
        capacity_reservation_ids                 = optional(list(string))
        capacity_reservation_resource_group_arns = optional(list(string))
      }))
    }))
    warm_pool = optional(object({
      max_group_prepared_capacity = optional(number)
      min_size                    = optional(number, 0)
      pool_state                  = optional(string, "Stopped")
      instance_reuse_policy = optional(object({
        reuse_on_scale_in = bool
      }))
    }))

    scaling_policies = optional(map(object({
      policy_type               = optional(string, "TargetTrackingScaling")
      enabled                   = optional(bool, true)
      adjustment_type           = optional(string)
      cooldown                  = optional(number)
      estimated_instance_warmup = optional(number)
      metric_aggregation_type   = optional(string)
      min_adjustment_magnitude  = optional(number)
      scaling_adjustment        = optional(number)
      step_adjustments = optional(list(object({
        scaling_adjustment          = number
        metric_interval_lower_bound = optional(number)
        metric_interval_upper_bound = optional(number)
      })), [])
      target_tracking_configuration = optional(object({
        target_value     = number
        disable_scale_in = optional(bool, false)
        predefined_metric_specification = optional(object({
          predefined_metric_type = string
          resource_label         = optional(string)
        }))
        customized_metric_specification = optional(object({
          metric_name       = optional(string)
          namespace         = optional(string)
          period            = optional(number)
          statistic         = optional(string)
          unit              = optional(string)
          metric_dimensions = optional(map(string), {})
          metrics = optional(list(object({
            id          = string
            expression  = optional(string)
            label       = optional(string)
            return_data = optional(bool, true)
            metric_stat = optional(object({
              metric_name = string
              namespace   = string
              stat        = string
              period      = optional(number)
              unit        = optional(string)
              dimensions  = optional(map(string), {})
            }))
          })), [])
        }))
      }))
      predictive_scaling_configuration = optional(object({
        max_capacity_breach_behavior = optional(string, "HonorMaxCapacity")
        max_capacity_buffer          = optional(number)
        mode                         = optional(string, "ForecastOnly")
        scheduling_buffer_time       = optional(number)
        metric_specification = object({
          target_value = number
          predefined_metric_pair_specification = optional(object({
            predefined_metric_type = string
            resource_label         = optional(string)
          }))
          predefined_load_metric_specification = optional(object({
            predefined_metric_type = string
            resource_label         = optional(string)
          }))
          predefined_scaling_metric_specification = optional(object({
            predefined_metric_type = string
            resource_label         = optional(string)
          }))
          customized_load_metric_specification = optional(object({
            metric_data_queries = list(object({
              id          = string
              expression  = optional(string)
              label       = optional(string)
              return_data = optional(bool, true)
              metric_stat = optional(object({
                metric_name = string
                namespace   = string
                stat        = string
                unit        = optional(string)
                dimensions  = optional(map(string), {})
              }))
            }))
          }))
          customized_scaling_metric_specification = optional(object({
            metric_data_queries = list(object({
              id          = string
              expression  = optional(string)
              label       = optional(string)
              return_data = optional(bool, true)
              metric_stat = optional(object({
                metric_name = string
                namespace   = string
                stat        = string
                unit        = optional(string)
                dimensions  = optional(map(string), {})
              }))
            }))
          }))
          customized_capacity_metric_specification = optional(object({
            metric_data_queries = list(object({
              id          = string
              expression  = optional(string)
              label       = optional(string)
              return_data = optional(bool, true)
              metric_stat = optional(object({
                metric_name = string
                namespace   = string
                stat        = string
                unit        = optional(string)
                dimensions  = optional(map(string), {})
              }))
            }))
          }))
        })
      }))
    })), {})

    schedules = optional(map(object({
      min_size         = optional(number)
      max_size         = optional(number)
      desired_capacity = optional(number)
      recurrence       = optional(string)
      time_zone        = optional(string)
      start_time       = optional(string)
      end_time         = optional(string)
    })), {})

    lifecycle_hooks = optional(map(object({
      lifecycle_transition    = string
      default_result          = optional(string, "ABANDON")
      heartbeat_timeout       = optional(number, 3600)
      notification_metadata   = optional(string)
      notification_target_arn = optional(string)
      role_arn                = optional(string)
    })), {})
    initial_lifecycle_hooks = optional(map(object({
      lifecycle_transition    = string
      default_result          = optional(string, "ABANDON")
      heartbeat_timeout       = optional(number, 3600)
      notification_metadata   = optional(string)
      notification_target_arn = optional(string)
      role_arn                = optional(string)
    })), {})

    tags = optional(map(string), {})

    timeouts = optional(object({
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.autoscaling_groups) : can(regex("^[!-.0-9;-~]{1,255}$", name))])
    error_message = "Each group name must be 1 to 255 ASCII characters with no space, colon or slash."
  }

  validation {
    condition     = alltrue([for name, g in var.autoscaling_groups : g.launch_template == null || can(regex("^[0-9A-Za-z()._-]{3,125}$", name))])
    error_message = "The launch template takes the group's name, so the name of a group with launch_template must be 3 to 125 letters, digits and ( ) . _ - characters."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : length([for given in [g.launch_template != null, g.launch_template_id != null, g.launch_template_name != null] : given if given]) == 1])
    error_message = "Set exactly one of launch_template, launch_template_id and launch_template_name on a group."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.launch_template_id == null ? true : can(regex("^lt-[0-9a-z]+$", g.launch_template_id))])
    error_message = "launch_template_id must be the id of a launch template, such as lt-0123456789abcdef0."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.launch_template_version == null ? true : can(regex("^([0-9]+|\\$Latest|\\$Default)$", g.launch_template_version))])
    error_message = "launch_template_version must be a version number, $Latest or $Default."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.min_size >= 0 && g.min_size <= g.max_size && floor(g.min_size) == g.min_size && floor(g.max_size) == g.max_size])
    error_message = "min_size and max_size must be whole numbers of 0 or more, and min_size cannot be over max_size."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.desired_capacity == null ? true : g.desired_capacity >= g.min_size && g.desired_capacity <= g.max_size && floor(g.desired_capacity) == g.desired_capacity])
    error_message = "desired_capacity must be a whole number from min_size to max_size. Leave it out to let scaling policies and schedules own it."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : (length(g.vpc_zone_identifier) > 0) != (length(g.availability_zones) > 0)])
    error_message = "Each group needs at least one subnet id in vpc_zone_identifier. availability_zones is instead of it, for the default VPC or a network interface made elsewhere."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for id in g.vpc_zone_identifier : can(regex("^subnet-[0-9a-f]+$", id))]]))
    error_message = "vpc_zone_identifier takes the ids of subnets, such as subnet-0123456789abcdef0."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for zone in g.availability_zones : !can(regex("-az[0-9]+$", zone))]]))
    error_message = "availability_zones takes the names of zones, such as eu-west-2a, not their ids, such as euw2-az1."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : can(regex("^(ami-[0-9a-f]+|resolve:ssm:.+)$", t.image_id))])
    error_message = "image_id must be the id of an image, such as ami-0123456789abcdef0, or resolve:ssm: and the name of a Systems Manager parameter."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.root_block_device.device_name != null || !startswith(t.image_id, "resolve:ssm:")])
    error_message = "With resolve:ssm: in image_id, set root_block_device.device_name to the image's root device: the module has no image id to read it from."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.launch_template == null ? true : g.launch_template.instance_type == null || g.launch_template.instance_requirements == null])
    error_message = "Set instance_type or instance_requirements in a launch template, not both."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.launch_template == null ? true : g.launch_template.instance_type != null || g.launch_template.instance_requirements != null || (try(length(g.mixed_instances_policy.overrides), 0) > 0 && alltrue([for o in try(g.mixed_instances_policy.overrides, []) : o.instance_type != null || o.instance_requirements != null]))])
    error_message = "A launch template needs an instance_type or instance_requirements, unless every one of mixed_instances_policy.overrides has one."
  }

  validation {
    condition     = alltrue([for type in flatten([for g in values(var.autoscaling_groups) : concat([for t in g.launch_template == null ? [] : [g.launch_template] : t.instance_type], g.mixed_instances_policy == null ? [] : [for o in g.mixed_instances_policy.overrides : o.instance_type])]) : type == null ? true : can(regex("^[a-z][a-z0-9-]*\\.[a-z0-9-]+$", type))])
    error_message = "instance_type must be a family and a size, such as t4g.nano or m8g.large."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : length(t.network_interfaces) > 0])
    error_message = "network_interfaces cannot be empty. Leave it out for one interface with the module's defaults."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for i in t.network_interfaces : length(t.vpc_security_group_ids) + length(i.security_groups) > 0 || i.network_interface_id != null]]))
    error_message = "A launch template needs at least one id in vpc_security_group_ids, or security_groups on each of its network_interfaces: without one the instances get the default security group of their VPC."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for id in concat(t.vpc_security_group_ids, flatten(t.network_interfaces[*].security_groups)) : can(regex("^sg-[0-9a-f]+$", id))]]))
    error_message = "vpc_security_group_ids and security_groups take the ids of security groups, such as sg-0123456789abcdef0."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : !t.associate_public_ip_address || (length(t.network_interfaces) == 1 && alltrue([for i in t.network_interfaces : i.network_interface_id == null]))])
    error_message = "associate_public_ip_address = true works with one new network interface only: AWS gives no public address to an instance that starts with more than one, or with one made elsewhere."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : length(distinct([for index, i in t.network_interfaces : i.device_index == null ? index : i.device_index])) == length(t.network_interfaces)])
    error_message = "Each of network_interfaces needs its own device_index. Left out, it is the position in the list."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.iam_instance_profile == null ? true : can(regex("^(arn:aws[a-z-]*:iam::[0-9]{12}:instance-profile/.+|[a-zA-Z0-9+=,.@_-]{1,128})$", t.iam_instance_profile))])
    error_message = "iam_instance_profile must be the name or the ARN of an instance profile."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : !(t.role.create && can(length(["${t.iam_instance_profile}/"])))])
    error_message = "Group ${join(", ", [for name, t in { for name, g in var.autoscaling_groups : name => g.launch_template if g.launch_template != null } : name if t.role.create && can(length(["${t.iam_instance_profile}/"]))])} has iam_instance_profile and the module also makes its role. Add role = { create = false } to keep your own instance profile, or take iam_instance_profile out."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.role.create || length(t.role.policy_arns) + length(t.role.policies) + length(t.role.policy_statements) == 0])
    error_message = "policy_arns, policies and policy_statements are for the role that the module makes. With role.create = false, put them on your own role."
  }

  validation {
    condition     = alltrue([for name, t in { for name, g in var.autoscaling_groups : name => g.launch_template if g.launch_template != null } : !t.role.create ? true : can(regex("^[\\w+=,.@-]{1,64}$", t.role.name != null ? t.role.name : name))])
    error_message = "The name of a role and its instance profile, which is the group's unless role.name is set, must be 1 to 64 letters, digits and the characters + = , . @ _ and -."
  }

  # IAM takes Worker and worker for the same name.
  validation {
    condition     = length(distinct([for name, t in { for name, g in var.autoscaling_groups : name => g.launch_template if g.launch_template != null } : lower(t.role.name != null ? t.role.name : name) if t.role.create])) == length([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t if t.role.create])
    error_message = "Two groups would make a role of the same name. IAM does not tell capitals from small letters, so give one of them another role.name."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : can(regex("^/([!-~]+/)?$", t.role.path)) && length(t.role.path) <= 512])
    error_message = "role.path must begin and end with a forward slash, have no spaces, and be 512 characters or fewer: /, or /service/app/."
  }

  validation {
    condition     = alltrue([for name, t in { for name, g in var.autoscaling_groups : name => g.launch_template if g.launch_template != null } : !t.role.create ? true : can(regex("^[\\t\\n\\r\\x{20}-\\x{7E}\\x{A1}-\\x{FF}]{0,1000}$", t.role.description != null ? t.role.description : "Role of the instances of the Auto Scaling group ${name}."))])
    error_message = "The description of a role, which has the group's name in it unless role.description is set, must be at most 1000 Latin letters, digits, spaces and punctuation marks."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.role.max_session_duration >= 3600 && t.role.max_session_duration <= 43200 && floor(t.role.max_session_duration) == t.role.max_session_duration])
    error_message = "role.max_session_duration must be a whole number of seconds from 3600 (1 hour) to 43200 (12 hours)."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for arn in concat(t.role.policy_arns, t.role.permissions_boundary == null ? [] : [t.role.permissions_boundary]) : can(regex("^arn:aws[a-z-]*:iam::(aws|[0-9]{12}):policy/.+$", arn))]]))
    error_message = "role.policy_arns and role.permissions_boundary take the ARNs of managed policies: arn:aws:iam::aws:policy/<name>, or arn:aws:iam::<account id>:policy/<name>."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : length(distinct(t.role.policy_arns)) == length(t.role.policy_arns)])
    error_message = "role.policy_arns has the same ARN twice for one group."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for name in keys(t.role.policies) : can(regex("^[\\w+=,.@-]{1,128}$", name)) && !contains(["policy-statements", "session-manager"], name)]]))
    error_message = "Each key of role.policies is the name of an inline policy: 1 to 128 letters, digits and the characters + = , . @ _ and -. policy-statements and session-manager are the names of the module's own."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for json in values(t.role.policies) : can(jsondecode(json).Statement)]]))
    error_message = "Each of role.policies must be a JSON policy document with a Statement: an output of another module, jsonencode, or the json of an aws_iam_policy_document."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for sid, s in t.role.policy_statements : can(regex("^[0-9A-Za-z]+$", sid)) && contains(["Allow", "Deny"], s.effect)]]))
    error_message = "Each of role.policy_statements is keyed by its Sid, letters and digits only, and its effect is Allow or Deny."
  }

  validation {
    condition = alltrue(flatten([
      for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [
        for s in values(t.role.policy_statements) : [
          (length(coalesce(s.actions, [])) > 0) != (length(coalesce(s.not_actions, [])) > 0),
          (length(coalesce(s.resources, [])) > 0) != (length(coalesce(s.not_resources, [])) > 0),
        ]
      ]
    ]))
    error_message = "Each of role.policy_statements needs exactly one of actions and not_actions, and exactly one of resources and not_resources."
  }

  validation {
    condition = alltrue(flatten([
      for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [
        for s in values(t.role.policy_statements) : concat(
          [for c in s.conditions : c.test != "" && c.variable != "" && length(c.values) > 0],
          [length(distinct([for c in s.conditions : lower("${c.test} ${c.variable}")])) == length(s.conditions)]
        )
      ]
    ]))
    error_message = "Each condition of role.policy_statements needs a test, a variable and at least one value, and a statement takes a test and variable once: give all the values in one condition."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : contains(["enabled", "disabled"], t.metadata_options.http_endpoint) && contains(["enabled", "disabled"], t.metadata_options.http_protocol_ipv6) && contains(["enabled", "disabled"], t.metadata_options.instance_metadata_tags)])
    error_message = "metadata_options: http_endpoint, http_protocol_ipv6 and instance_metadata_tags must each be enabled or disabled."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : contains(["required", "optional"], t.metadata_options.http_tokens)])
    error_message = "metadata_options: http_tokens must be required (IMDSv2 only) or optional (IMDSv1 as well)."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.metadata_options.http_put_response_hop_limit >= 1 && t.metadata_options.http_put_response_hop_limit <= 64 && floor(t.metadata_options.http_put_response_hop_limit) == t.metadata_options.http_put_response_hop_limit])
    error_message = "metadata_options: http_put_response_hop_limit must be a whole number from 1 to 64."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.user_data == null || t.user_data_base64 == null])
    error_message = "Set user_data or user_data_base64 in a launch template, not both."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.user_data == null ? true : !can(regex("^[A-Za-z0-9+/]{16,}={0,2}$", t.user_data))])
    error_message = "user_data is plain text, which the module encodes. Give what is encoded already in user_data_base64."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.user_data_base64 == null ? true : can(regex("^[A-Za-z0-9+/]+={0,2}$", t.user_data_base64)) && length(t.user_data_base64) % 4 == 0])
    error_message = "user_data_base64 must be base64 on one line, such as the result of base64encode or base64gzip. Plain text goes in user_data."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : (t.user_data == null ? true : length(base64encode(t.user_data)) <= 21848) && (t.user_data_base64 == null ? true : length(t.user_data_base64) <= 21848)])
    error_message = "User data can be up to 16 KB before it is encoded. Fetch the rest from S3, or compress it with base64gzip and give it in user_data_base64."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : try(t.placement.tenancy, null) == null ? true : contains(["default", "dedicated", "host"], t.placement.tenancy)])
    error_message = "placement: tenancy must be default, dedicated or host."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.instance_initiated_shutdown_behavior == null ? true : contains(["stop", "terminate"], t.instance_initiated_shutdown_behavior)])
    error_message = "instance_initiated_shutdown_behavior must be stop or terminate."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.placement == null ? true : t.placement.group_id == null || t.placement.group_name == null])
    error_message = "placement: set group_id or group_name, not both."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.hibernation ? t.root_block_device.encrypted : true])
    error_message = "hibernation writes the memory to the root volume, so root_block_device needs encrypted = true."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : concat([contains(["gp2", "gp3", "io1", "io2", "standard"], t.root_block_device.volume_type)], [for v in concat([t.root_block_device], [for m in t.block_device_mappings : m.ebs if m.ebs != null]) : contains(["gp2", "gp3", "io1", "io2", "sc1", "st1", "standard"], v.volume_type)])]))
    error_message = "A volume's type must be gp2, gp3, io1, io2, sc1, st1 or standard. A root volume cannot be sc1 or st1, which do not boot."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for v in concat([t.root_block_device], [for m in t.block_device_mappings : m.ebs if m.ebs != null]) : v.volume_size == null ? true : v.volume_size >= lookup({ io1 = 4, io2 = 4, sc1 = 125, st1 = 125 }, v.volume_type, 1) && v.volume_size <= lookup({ gp3 = 65536, io2 = 65536, standard = 1024 }, v.volume_type, 16384)]]))
    error_message = "A volume's size in GiB must fit its type: gp3 1 to 65536, gp2 1 to 16384, io2 4 to 65536, io1 4 to 16384, sc1 and st1 125 to 16384, standard 1 to 1024."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for v in concat([t.root_block_device], [for m in t.block_device_mappings : m.ebs if m.ebs != null]) : v.iops == null ? !contains(["io1", "io2"], v.volume_type) : v.iops >= lookup({ gp3 = 3000, io1 = 100, io2 = 100 }, v.volume_type, 1) && v.iops <= lookup({ gp3 = 80000, io1 = 64000, io2 = 256000 }, v.volume_type, 0)]]))
    error_message = "iops is for gp3 (3000 to 80000), io1 (100 to 64000) and io2 (100 to 256000), and io1 and io2 cannot go without it."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for v in concat([t.root_block_device], [for m in t.block_device_mappings : m.ebs if m.ebs != null]) : v.throughput == null ? true : v.volume_type == "gp3" && v.throughput >= 125 && v.throughput <= 2000]]))
    error_message = "throughput, in MiB/s, is for gp3 volumes only and must be 125 to 2000."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for v in concat([t.root_block_device], [for m in t.block_device_mappings : m.ebs if m.ebs != null]) : v.kms_key_id == null ? true : can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/.+$", v.kms_key_id))]]))
    error_message = "kms_key_id must be the ARN of a key."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for v in concat([t.root_block_device], [for m in t.block_device_mappings : m.ebs if m.ebs != null]) : v.encrypted || v.kms_key_id == null]]))
    error_message = "A volume with a kms_key_id must have encrypted = true."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for m in t.block_device_mappings : m.ebs == null ? true : m.ebs.volume_size != null || m.ebs.snapshot_id != null]]))
    error_message = "Each ebs volume in block_device_mappings needs a volume_size, a snapshot_id or both."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for m in t.block_device_mappings : length([for given in [m.ebs != null, m.no_device != null, m.virtual_name != null] : given if given]) == 1]]))
    error_message = "Each of block_device_mappings needs exactly one of ebs, virtual_name and no_device."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for m in t.block_device_mappings : can(regex("^(/dev/)?(sd|hd|xvd)[a-z]{1,2}[0-9]{0,2}$", m.device_name)) && !contains(["/dev/sda1", "/dev/xvda"], m.device_name) && m.device_name != t.root_block_device.device_name]]))
    error_message = "Each of block_device_mappings needs a device_name such as /dev/sdf, or xvdf on Windows. The root volume, /dev/sda1 or /dev/xvda on most images, is set by root_block_device."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : length(distinct(t.block_device_mappings[*].device_name)) == length(t.block_device_mappings)])
    error_message = "Each of block_device_mappings needs its own device_name."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : t.instance_market_options == null || !t.disable_api_termination])
    error_message = "disable_api_termination cannot be true for a Spot Instance."
  }

  validation {
    condition     = alltrue(flatten([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : [for type in keys(t.tag_specifications) : contains(["instance", "network-interface", "spot-instances-request", "volume"], type)]]))
    error_message = "tag_specifications is keyed by resource type: instance, network-interface, spot-instances-request or volume."
  }

  validation {
    condition     = alltrue([for t in [for g in values(var.autoscaling_groups) : g.launch_template if g.launch_template != null] : try(t.capacity_reservation_specification.capacity_reservation_target, null) == null ? true : (try(t.capacity_reservation_specification.capacity_reservation_target.capacity_reservation_id, null) == null) != (try(t.capacity_reservation_specification.capacity_reservation_target.capacity_reservation_resource_group_arn, null) == null)])
    error_message = "A launch template's capacity_reservation_target takes capacity_reservation_id or capacity_reservation_resource_group_arn, and not both."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : try(g.launch_template.instance_market_options, null) == null || g.mixed_instances_policy == null])
    error_message = "A group with mixed_instances_policy cannot use a launch template with instance_market_options. Set the share of Spot Instances in instances_distribution."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : g.mixed_instances_policy == null ? [] : [for o in g.mixed_instances_policy.overrides : o.instance_type == null || o.instance_requirements == null]]))
    error_message = "Each of mixed_instances_policy.overrides takes an instance_type or instance_requirements, not both."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.mixed_instances_policy == null ? true : contains([0, length(g.mixed_instances_policy.overrides)], length([for o in g.mixed_instances_policy.overrides : o if o.weighted_capacity != null])) && alltrue([for o in g.mixed_instances_policy.overrides : o.weighted_capacity == null ? true : can(regex("^[1-9][0-9]{0,2}$", o.weighted_capacity))])])
    error_message = "weighted_capacity must be 1 to 999, on all of mixed_instances_policy.overrides or on none."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : g.mixed_instances_policy == null ? [] : [for o in g.mixed_instances_policy.overrides : o.launch_template_specification == null ? true : (o.launch_template_specification.launch_template_id == null) != (o.launch_template_specification.launch_template_name == null)]]))
    error_message = "launch_template_specification of an override takes a launch_template_id or a launch_template_name, and not both."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for r in concat([try(g.launch_template.instance_requirements, null)], g.mixed_instances_policy == null ? [] : [for o in g.mixed_instances_policy.overrides : o.instance_requirements]) : r == null ? true : r.allowed_instance_types == null || r.excluded_instance_types == null]]))
    error_message = "instance_requirements takes allowed_instance_types or excluded_instance_types, not both."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.warm_pool == null || g.mixed_instances_policy == null ? true : g.mixed_instances_policy.instances_distribution.on_demand_percentage_above_base_capacity == 100 && alltrue([for o in g.mixed_instances_policy.overrides : o.weighted_capacity == null])])
    error_message = "A group with warm_pool cannot have Spot Instances or a weighted_capacity in its mixed_instances_policy."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : try(g.capacity_reservation_specification.capacity_reservation_target, null) == null ? true : (try(length(g.capacity_reservation_specification.capacity_reservation_target.capacity_reservation_ids), 0) > 0) != (try(length(g.capacity_reservation_specification.capacity_reservation_target.capacity_reservation_resource_group_arns), 0) > 0)])
    error_message = "capacity_reservation_target takes capacity_reservation_ids or capacity_reservation_resource_group_arns, and not both."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : alltrue([for p in [g.instance_refresh.min_healthy_percentage, try(g.instance_maintenance_policy.min_healthy_percentage, null)] : p == null ? true : p >= 0 && p <= 100]) && alltrue([for p in [g.instance_refresh.max_healthy_percentage, try(g.instance_maintenance_policy.max_healthy_percentage, null)] : p == null ? true : p >= 100 && p <= 200])])
    error_message = "min_healthy_percentage must be 0 to 100 and max_healthy_percentage 100 to 200, in instance_refresh and in instance_maintenance_policy."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for source in [g.instance_refresh, g.instance_maintenance_policy == null ? { min_healthy_percentage = null, max_healthy_percentage = null } : g.instance_maintenance_policy] : (source.max_healthy_percentage != null ? source.max_healthy_percentage : try(g.instance_maintenance_policy.max_healthy_percentage, 100)) - (source.min_healthy_percentage != null ? source.min_healthy_percentage : try(g.instance_maintenance_policy.min_healthy_percentage, 90)) <= 100]]))
    error_message = "max_healthy_percentage cannot be more than 100 over min_healthy_percentage, in instance_refresh and in instance_maintenance_policy."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.instance_refresh.checkpoint_percentages == null ? g.instance_refresh.checkpoint_delay == null : alltrue([for i, p in g.instance_refresh.checkpoint_percentages : p >= 1 && p <= 100 && (i == 0 ? true : p > g.instance_refresh.checkpoint_percentages[max(i - 1, 0)])])])
    error_message = "instance_refresh: checkpoint_percentages must be 1 to 100 in ascending order, and checkpoint_delay needs them."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : !g.instance_refresh.auto_rollback || (g.launch_template != null ? !startswith(g.launch_template.image_id, "resolve:ssm:") && !startswith(coalesce(g.launch_template_version, "1"), "$") : !startswith(coalesce(g.launch_template_version, "$Default"), "$"))])
    error_message = "instance_refresh: auto_rollback needs a launch template version that is a number and an image_id that is not resolve:ssm:."
  }

  # What a group cannot have when its template takes the image from a parameter:
  # https://docs.aws.amazon.com/autoscaling/ec2/userguide/using-systems-manager-parameters.html#using-systems-manager-parameters-limitations
  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : !startswith(try(g.launch_template.image_id, ""), "resolve:ssm:") || g.warm_pool == null])
    error_message = "A group cannot have a warm_pool when its launch template has resolve:ssm: in image_id. Give the id of the image."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : !startswith(try(g.launch_template.image_id, ""), "resolve:ssm:") || !(g.instance_refresh.enabled && g.instance_refresh.skip_matching)])
    error_message = "instance_refresh: skip_matching cannot be used when the launch template has resolve:ssm: in image_id. Give the id of the image."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : !startswith(try(g.launch_template.image_id, ""), "resolve:ssm:") || g.mixed_instances_policy == null || (g.launch_template.instance_requirements == null && alltrue([for o in try(g.mixed_instances_policy.overrides, []) : o.instance_requirements == null]))])
    error_message = "A group with mixed_instances_policy cannot choose its instance types by instance_requirements when its launch template has resolve:ssm: in image_id. Give the id of the image."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : !(g.instance_refresh.auto_rollback || g.instance_refresh.skip_matching) || alltrue([for r in g.mixed_instances_policy == null ? [] : [for o in g.mixed_instances_policy.overrides : o.instance_requirements] : r == null])])
    error_message = "instance_refresh: AWS takes neither auto_rollback nor skip_matching for a group whose overrides have instance_requirements."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : length(g.traffic_sources) == 0 || length(g.target_group_arns) + length(g.load_balancers) == 0])
    error_message = "Use traffic_sources, or target_group_arns and load_balancers, on a group: the provider refuses them together."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for source in g.traffic_sources : contains(["elb", "elbv2", "vpc-lattice"], source.type)]]))
    error_message = "The type of each of traffic_sources must be elb, elbv2 or vpc-lattice."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.health_check_type == null ? true : alltrue([for type in split(",", g.health_check_type) : contains(["EC2", "EBS", "ELB", "VPC_LATTICE"], type)])])
    error_message = "health_check_type must be EC2, EBS, ELB or VPC_LATTICE, or several with commas between and no spaces."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for metric in coalesce(g.enabled_metrics, []) : can(regex("^(Group|WarmPool)[A-Za-z]+$", metric))]]))
    error_message = "enabled_metrics takes the names of group metrics, such as GroupInServiceInstances."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : g.max_instance_lifetime == 0 || (g.max_instance_lifetime >= 86400 && g.max_instance_lifetime <= 31536000)])
    error_message = "max_instance_lifetime, in seconds, must be 86400 (1 day) to 31536000 (365 days), or 0 for no limit."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for policy in g.termination_policies : contains(["AllocationStrategy", "ClosestToNextInstanceHour", "Default", "NewestInstance", "OldestInstance", "OldestLaunchConfiguration", "OldestLaunchTemplate"], policy) || can(regex("^arn:aws[a-z-]*:lambda:", policy))]]))
    error_message = "termination_policies takes Default, AllocationStrategy, ClosestToNextInstanceHour, NewestInstance, OldestInstance, OldestLaunchConfiguration, OldestLaunchTemplate or the ARN of a Lambda function."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for process in g.suspended_processes : contains(["AZRebalance", "AddToLoadBalancer", "AlarmNotification", "HealthCheck", "InstanceRefresh", "Launch", "ReplaceUnhealthy", "ScheduledActions", "Terminate"], process)]]))
    error_message = "suspended_processes takes AZRebalance, AddToLoadBalancer, AlarmNotification, HealthCheck, InstanceRefresh, Launch, ReplaceUnhealthy, ScheduledActions and Terminate."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for name in concat(keys(g.scaling_policies), keys(g.schedules)) : length(name) >= 1 && length(name) <= 255 && !strcontains(name, "/")]]))
    error_message = "The names of scaling_policies and schedules must be 1 to 255 characters with no slash."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : contains(["PredictiveScaling", "SimpleScaling", "StepScaling", "TargetTrackingScaling"], p.policy_type)]]))
    error_message = "policy_type must be TargetTrackingScaling, StepScaling, SimpleScaling or PredictiveScaling."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : (p.target_tracking_configuration != null) == (p.policy_type == "TargetTrackingScaling") && (length(p.step_adjustments) > 0) == (p.policy_type == "StepScaling") && (p.scaling_adjustment != null) == (p.policy_type == "SimpleScaling") && (p.predictive_scaling_configuration != null) == (p.policy_type == "PredictiveScaling")]]))
    error_message = "A scaling policy needs the settings of its policy_type and none of another: target_tracking_configuration for TargetTrackingScaling, step_adjustments for StepScaling, scaling_adjustment for SimpleScaling and predictive_scaling_configuration for PredictiveScaling."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : contains(["SimpleScaling", "StepScaling"], p.policy_type) ? contains(["ChangeInCapacity", "ExactCapacity", "PercentChangeInCapacity"], coalesce(p.adjustment_type, "none")) : p.adjustment_type == null]]))
    error_message = "adjustment_type must be ChangeInCapacity, ExactCapacity or PercentChangeInCapacity for StepScaling and SimpleScaling, and is left out for the others."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : (p.cooldown == null || p.policy_type == "SimpleScaling") && (p.metric_aggregation_type == null || p.policy_type == "StepScaling") && (p.estimated_instance_warmup == null || contains(["StepScaling", "TargetTrackingScaling"], p.policy_type)) && (p.min_adjustment_magnitude == null || p.adjustment_type == "PercentChangeInCapacity")]]))
    error_message = "cooldown is for SimpleScaling, metric_aggregation_type for StepScaling, estimated_instance_warmup for StepScaling and TargetTrackingScaling, and min_adjustment_magnitude for PercentChangeInCapacity."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : p.target_tracking_configuration == null ? true : (p.target_tracking_configuration.predefined_metric_specification == null) != (p.target_tracking_configuration.customized_metric_specification == null)]]))
    error_message = "target_tracking_configuration takes a predefined_metric_specification or a customized_metric_specification, and not both."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : try(p.target_tracking_configuration.customized_metric_specification, null) == null ? true : length(p.target_tracking_configuration.customized_metric_specification.metrics) > 0 || (p.target_tracking_configuration.customized_metric_specification.metric_name != null && p.target_tracking_configuration.customized_metric_specification.namespace != null && p.target_tracking_configuration.customized_metric_specification.statistic != null)]]))
    error_message = "customized_metric_specification takes metric_name, namespace and statistic, or metrics."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : try(p.target_tracking_configuration.predefined_metric_specification, null) == null ? true : contains(["ALBRequestCountPerTarget", "ASGAverageCPUUtilization", "ASGAverageNetworkIn", "ASGAverageNetworkOut"], p.target_tracking_configuration.predefined_metric_specification.predefined_metric_type) && (p.target_tracking_configuration.predefined_metric_specification.predefined_metric_type == "ALBRequestCountPerTarget") == (p.target_tracking_configuration.predefined_metric_specification.resource_label != null)]]))
    error_message = "predefined_metric_type of a target tracking policy must be ASGAverageCPUUtilization, ASGAverageNetworkIn, ASGAverageNetworkOut or ALBRequestCountPerTarget. The last one needs a resource_label, and the others take none."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for p in values(g.scaling_policies) : p.predictive_scaling_configuration == null ? true : p.predictive_scaling_configuration.metric_specification.predefined_metric_pair_specification != null || ((p.predictive_scaling_configuration.metric_specification.predefined_load_metric_specification != null || p.predictive_scaling_configuration.metric_specification.customized_load_metric_specification != null) && (p.predictive_scaling_configuration.metric_specification.predefined_scaling_metric_specification != null || p.predictive_scaling_configuration.metric_specification.customized_scaling_metric_specification != null))]]))
    error_message = "predictive_scaling_configuration: metric_specification needs a predefined_metric_pair_specification, or a load metric and a scaling metric."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for s in values(g.schedules) : s.min_size != null || s.max_size != null || s.desired_capacity != null]]))
    error_message = "Each schedule needs at least one of min_size, max_size and desired_capacity."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for s in values(g.schedules) : alltrue([for size in [s.min_size, s.max_size, s.desired_capacity] : size == null ? true : size >= 0 && floor(size) == size]) && (s.min_size == null || s.max_size == null ? true : s.min_size <= s.max_size) && (s.desired_capacity == null ? true : s.desired_capacity >= coalesce(s.min_size, 0) && s.desired_capacity <= coalesce(s.max_size, s.desired_capacity))]]))
    error_message = "The sizes of a schedule must be whole numbers of 0 or more, with desired_capacity between min_size and max_size. Leave out a size that should not change."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for s in values(g.schedules) : s.recurrence != null || s.start_time != null]]))
    error_message = "Each schedule needs a recurrence, a start_time or both."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for s in values(g.schedules) : s.recurrence == null ? true : can(regex("^[^ ]+( [^ ]+){4}$", s.recurrence))]]))
    error_message = "recurrence must be five cron fields with one space between them, such as 0 20 * * MON-FRI: minute, hour, day of the month, month and day of the week."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for s in values(g.schedules) : alltrue([for time in [s.start_time, s.end_time] : time == null ? true : can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", time))])]]))
    error_message = "start_time and end_time must be in UTC, as 2030-01-31T20:00:00Z."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for name in concat(keys(g.lifecycle_hooks), keys(g.initial_lifecycle_hooks)) : can(regex("^[A-Za-z0-9_-]{1,255}$", name))]]))
    error_message = "The names of lifecycle_hooks and initial_lifecycle_hooks must be 1 to 255 letters, digits, hyphens and underscores."
  }

  validation {
    condition     = alltrue([for g in values(var.autoscaling_groups) : length(setintersection(keys(g.lifecycle_hooks), keys(g.initial_lifecycle_hooks))) == 0])
    error_message = "A hook goes in lifecycle_hooks or in initial_lifecycle_hooks, not in both."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for h in concat(values(g.lifecycle_hooks), values(g.initial_lifecycle_hooks)) : contains(["autoscaling:EC2_INSTANCE_LAUNCHING", "autoscaling:EC2_INSTANCE_TERMINATING"], h.lifecycle_transition)]]))
    error_message = "lifecycle_transition must be autoscaling:EC2_INSTANCE_LAUNCHING or autoscaling:EC2_INSTANCE_TERMINATING."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for h in concat(values(g.lifecycle_hooks), values(g.initial_lifecycle_hooks)) : contains(["ABANDON", "CONTINUE"], h.default_result)]]))
    error_message = "default_result must be ABANDON or CONTINUE."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.autoscaling_groups) : [for h in concat(values(g.lifecycle_hooks), values(g.initial_lifecycle_hooks)) : h.heartbeat_timeout >= 30 && h.heartbeat_timeout <= 7200]]))
    error_message = "heartbeat_timeout, in seconds, must be 30 to 7200."
  }
}

variable "launch_template_excluded_tag_keys" {
  description = "Keys of tags that are left out of the launch templates, and so off the volumes: tags whose value changes at every run. In a template such a tag makes a new version at every apply, and with it an instance refresh. LastUpdated is the one that libre-devops/tags/aws writes. [] leaves nothing out."
  type        = set(string)
  default     = ["LastUpdated"]
  nullable    = false
}

variable "region" {
  description = "Region to create the groups in. Unset means the provider's region. It has to be the Region of the subnets."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags to apply to the groups, their launch templates, their instances and their volumes, each of which also gets a Name tag with the group's name, and to the roles and instance profiles made for them."
  type        = map(string)
  default     = {}
  nullable    = false
}
