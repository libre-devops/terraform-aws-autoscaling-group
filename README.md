<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform AWS Auto Scaling Group

EC2 Auto Scaling groups keyed by name, each with its launch template: IMDSv2 only, encrypted disks, no public address, and an instance refresh when the template changes.

[![CI](https://github.com/libre-devops/terraform-aws-autoscaling-group/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-aws-autoscaling-group/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-aws-autoscaling-group?sort=semver&label=release)](https://github.com/libre-devops/terraform-aws-autoscaling-group/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-aws-autoscaling-group)](./LICENSE)

---

## Overview

The key of the `autoscaling_groups` map is the group's name, which its launch template and the `Name` tag of its
instances take as well. A group needs `min_size`, `max_size`, subnets, and a `launch_template` with an image, a
type and a security group, or a template made elsewhere. The subnets, security groups, instance profile, target
groups and KMS key are taken by reference.

| Setting | Default | Why |
|---------|---------|-----|
| `launch_template.metadata_options.http_tokens` | `required` | [IMDSv2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-service.html) only. A plain GET, which is what a server side request forgery sends, gets nothing. |
| `launch_template.metadata_options.http_put_response_hop_limit` | 1 | A container on an instance cannot get the instance's credentials. [2 lets it](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instancedata-data-retrieval.html). |
| `launch_template.root_block_device`, `block_device_mappings` | encrypted, `gp3` | With the AWS managed key [`aws/ebs`](https://docs.aws.amazon.com/ebs/latest/userguide/how-ebs-encryption-works.html) unless `kms_key_id` gives another. Every volume is deleted with its instance. |
| `launch_template.associate_public_ip_address` | false | Whatever the subnets say. A load balancer and Session Manager need no public address. |
| `launch_template.key_name` | none | Session Manager needs no key either. |
| `instance_refresh` | on | A new version of the template replaces the instances, with at least 90 percent of the group healthy. |
| `health_check_type` | `ELB` with a target group, else `EC2` | [An instance that runs and does not answer](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-health-checks.html) is replaced only when the load balancer is asked. |
| `enabled_metrics` | all of them | [Free](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-metrics.html), and off in AWS until they are asked for. |
| `desired_capacity` | none | Scaling policies and schedules own it. Set, it is put back at every apply. |
| `force_delete`, `protect_from_scale_in` | false | The group is emptied before it is deleted, and can scale in. |

Each default can be changed for a group. The module warns at plan when a template answers IMDSv1, has a volume
that is not encrypted, a public address or an SSH key, or has no instance profile, and when a group has one
subnet or no instance refresh.

The outputs are maps keyed by the group's name (`names`, `arns`, `launch_template_ids`), and those of scaling
policies by `"<group>/<policy>"`. `autoscaling_groups` and `launch_templates` hold the full resources.

### What replaces the instances

| Change | What happens |
|--------|--------------|
| `launch_template`, or the version of a template made elsewhere | An [instance refresh](https://docs.aws.amazon.com/autoscaling/ec2/userguide/asg-instance-refresh.html): new instances take over a few at a time. A parameter that always gives the newest image does this whenever AWS publishes one. |
| `mixed_instances_policy`, or an argument named in `instance_refresh.triggers` | The same. |
| Sizes, scaling policies, schedules, health checks, target groups | Changed in place. The instances stay. |
| `initial_lifecycle_hooks`, the group's name | A new group. |

The group names its template's latest version by number, because the provider
[starts no refresh](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_group#instance_refresh-block)
for `$Latest`. The apply does not wait for the refresh. To follow one:

```bash
aws autoscaling describe-instance-refreshes --auto-scaling-group-name <group>
```

AWS [does not check a template in full](https://docs.aws.amazon.com/autoscaling/ec2/userguide/create-launch-template.html)
when it is made, so a wrong value can show only when an instance fails to start. `instance_refresh.alarms` stops a
refresh that goes wrong, and `auto_rollback = true` takes the group back to the version before.

With 90 and 100 percent a small group
[starts the new instance first](https://docs.aws.amazon.com/autoscaling/ec2/APIReference/API_RefreshPreferences.html),
and so has one more than its desired capacity for a while.

### The image

[terraform-aws-ami-calculator](https://github.com/libre-devops/terraform-aws-ami-calculator) finds the image of an
operating system by its short name. Its `ids` give the newest image at each plan, so a new image is a new version
of the template and an instance refresh. Its `launch_template_image_ids` give `resolve:ssm:` and the vendor's
parameter: a new instance then gets the newest image, and the running ones stay as they are.

A group whose template has `resolve:ssm:`
[cannot have](https://docs.aws.amazon.com/autoscaling/ec2/userguide/using-systems-manager-parameters.html#using-systems-manager-parameters-limitations)
a warm pool, `instance_requirements` with `mixed_instances_policy`, or an instance refresh with `skip_matching`.
The module refuses those at plan, and `auto_rollback` too. It also needs `root_block_device.device_name`,
which the calculator gives as `root_device_names`.

### Tags

The group's tags [reach its instances and not their volumes](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-tagging.html).
The volumes get the same tags from the template, so a changed tag makes a new version of it and replaces the
instances. A tag that changes at every run would do that at every apply: `launch_template_excluded_tag_keys`
keeps such tags off the template and the volumes. It holds `LastUpdated`, which
[terraform-aws-tags](https://github.com/libre-devops/terraform-aws-tags) writes. The group and its instances have it.

`tag_specifications` tags network interfaces and Spot requests too. The provider's own `default_tags` do not
reach what a group starts.

### Scaling

`scaling_policies` follow a target (`TargetTrackingScaling`, the default), steps, or a forecast. `schedules` set
a size at a time, and leave alone a size that is not given. They work
[together](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-scheduled-scaling.html).
The next apply puts back a `min_size` or `max_size` that a schedule has changed, and leaves the desired capacity alone.

`default_instance_warmup` is the time before
[a new instance's metrics count](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-default-instance-warmup.html).
It has no default: set it for a group with scaling policies.

### Lifecycle hooks

A [lifecycle hook](https://docs.aws.amazon.com/autoscaling/ec2/userguide/lifecycle-hooks.html) holds an instance
as it starts or stops, until something completes the action or `heartbeat_timeout` runs out. `lifecycle_hooks`
are made after the group, so the first instances can start before them. `initial_lifecycle_hooks` are made with
it.

### Encryption with your own key

A customer managed key in `kms_key_id` has to
[let the service-linked role use it](https://docs.aws.amazon.com/autoscaling/ec2/userguide/key-policy-requirements-EBS-encryption.html),
`AWSServiceRoleForAutoScaling` unless `service_linked_role_arn` gives another. Without that no instance starts. The
AWS managed key needs nothing.

### Getting onto an instance

[Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html) needs an
`iam_instance_profile` whose role has `AmazonSSMManagedInstanceCore`, from
[terraform-aws-iam-role](https://github.com/libre-devops/terraform-aws-iam-role), and HTTPS out.

User data is clear text in the state and anything on an instance can read it. Keep secrets in
[Secrets Manager](https://github.com/libre-devops/terraform-aws-secrets-manager-secret) and let the role read them.

### The first group of an account

AWS makes the service-linked role `AWSServiceRoleForAutoScaling`
[when an account creates its first group](https://docs.aws.amazon.com/autoscaling/ec2/userguide/autoscaling-service-linked-role.html).
That group's first launch can fail with `Authentication Failure`, and the apply with it. Apply again.

### Cost

A group [costs nothing itself](https://aws.amazon.com/ec2/autoscaling/pricing/). Its instances and their volumes
are billed, and so are the CloudWatch alarms behind scaling policies.

## Azure equivalent

| Azure | AWS | Notes |
|-------|-----|-------|
| Virtual machine scale set (flexible or uniform orchestration) | Auto Scaling group with a launch template | [terraform-azurerm-linux-uniform-orchestration-vm-scale-sets](https://github.com/libre-devops/terraform-azurerm-linux-uniform-orchestration-vm-scale-sets) is the one for uniform Linux scale sets. |
| Scale set model (image, size, disks, extensions) | Launch template and its versions | `launch_template`. User data takes the place of an extension. |
| Upgrade policy (rolling, automatic, manual) | Instance refresh | `instance_refresh`, rolling and on by default. |
| Autoscale setting (rules and profiles) | Scaling policies (target tracking, step, predictive) and scheduled actions | `scaling_policies` and `schedules`. |
| Instance protection | Scale-in protection | `protect_from_scale_in`. |
| Application health extension, load balancer probe | EC2 and ELB health checks | `health_check_type`. |
| Backend pool membership | Target group attachment | `target_group_arns`, from [terraform-aws-lb](https://github.com/libre-devops/terraform-aws-lb). |
| Spot priority with eviction policy | Mixed instances policy with Spot | `mixed_instances_policy`. |
| Terminate notification | Lifecycle hook | `lifecycle_hooks`. |
| Standby pool | Warm pool | `warm_pool`. |

Libre DevOps Azure module: [terraform-azurerm-flexible-orchestration-vm-scale-sets](https://github.com/libre-devops/terraform-azurerm-flexible-orchestration-vm-scale-sets).

## Usage

```hcl
module "autoscaling_group" {
  source  = "libre-devops/autoscaling-group/aws"
  version = "~> 6.0"

  tags = module.tags.tags

  autoscaling_groups = {
    (local.asg_name) = {
      min_size            = 2
      max_size            = 6
      vpc_zone_identifier = module.vpc.subnet_ids_by_route_table["${local.vpc_name}/private"]
      target_group_arns   = [module.lb.target_group_arns[local.target_group_name]]

      launch_template = {
        image_id               = module.ami.ids["AmazonLinux2023"]
        instance_type          = "t4g.small"
        vpc_security_group_ids = [module.security_group.ids[local.group_name]]
        iam_instance_profile   = module.iam_role.instance_profile_names[local.role_name]
        user_data              = file("${path.module}/user-data.sh")
      }

      scaling_policies = {
        cpu = {
          target_tracking_configuration = {
            target_value                    = 50
            predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" }
          }
        }
      }
    }
  }
}
```

VPC Lattice target groups go in `traffic_sources`, which can hold the others as well, in place of
`target_group_arns`:

```hcl
traffic_sources = [
  { identifier = module.lb.target_group_arns[local.target_group_name] },
  { identifier = var.lattice_target_group_arn, type = "vpc-lattice" },
]
```

Several instance types, with one On-Demand Instance and the rest Spot:

```hcl
capacity_rebalance = true

mixed_instances_policy = {
  instances_distribution = { on_demand_base_capacity = 1, on_demand_percentage_above_base_capacity = 0 }
  overrides              = [{ instance_type = "t4g.small" }, { instance_type = "t4g.medium" }]
}
```

## Examples

- [`examples/minimal`](./examples/minimal) - a group of one instance over two private subnets with no way in or
  out.
- [`examples/complete`](./examples/complete) - one to three web servers behind a NAT gateway that follow the
  average CPU, with a role, a second volume, a schedule, a lifecycle hook and tags.

Both are billed while they exist.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `imdsv2_required` | `aws_launch_template` | Set `http_tokens` to `required`, so that the metadata service answers IMDSv2 requests only. |
| `volumes_encrypted` | `aws_launch_template` | Set `encrypted` to true for every volume in `block_device_mappings`, the root volume too. |
| `no_public_address` | `aws_launch_template` | Set `associate_public_ip_address` to false in `network_interfaces`. |
| `more_than_one_subnet` | `aws_autoscaling_group` | Give `vpc_zone_identifier` two or more subnets. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-aws` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy
recipes mirror the action; `just e2e` applies an example then always destroys it, defaulting to
`minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.57.1, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.57.1, < 7.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_autoscaling_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_group) | resource |
| [aws_autoscaling_lifecycle_hook.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_lifecycle_hook) | resource |
| [aws_autoscaling_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_policy) | resource |
| [aws_autoscaling_schedule.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_schedule) | resource |
| [aws_launch_template.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/launch_template) | resource |
| [aws_ami.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ami) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_autoscaling_groups"></a> [autoscaling\_groups](#input\_autoscaling\_groups) | EC2 Auto Scaling groups to create, keyed by name. The name is up to 255 characters with no space,<br/>colon or slash, and 3 to 125 letters, digits and ( ) . \_ - when the launch template is made<br/>here, because the template takes the same name. min\_size, max\_size and vpc\_zone\_identifier (the<br/>ids of the subnets) are what a group needs, and one of launch\_template, launch\_template\_id and<br/>launch\_template\_name.<br/><br/>LAUNCH TEMPLATE: launch\_template makes one. It needs an image\_id, an instance\_type (or<br/>instance\_requirements) and vpc\_security\_group\_ids: there is no default image and no default<br/>size. Secure defaults, each of which can be changed for a group:<br/>- IMDSv2 only: metadata\_options has http\_tokens = required, a http\_put\_response\_hop\_limit of 1,<br/>  which keeps a container on the instance away from the instance's credentials (2 lets it reach<br/>  them), and instance\_metadata\_tags = disabled. http\_endpoint = disabled turns the metadata<br/>  service off.<br/>- encrypted disks: the root volume and every volume in block\_device\_mappings have encrypted =<br/>  true, with the AWS managed key aws/ebs unless kms\_key\_id gives the ARN of another.<br/>- no public address: associate\_public\_ip\_address = false, whatever the subnet says.<br/>- no SSH key: key\_name is unset. Session Manager needs none, only an iam\_instance\_profile (the<br/>  profile's name or ARN) whose role has AmazonSSMManagedInstanceCore.<br/><br/>root\_block\_device sets the root volume: volume\_size (that of the image when unset), volume\_type<br/>(gp3), iops, throughput, volume\_initialization\_rate, kms\_key\_id, delete\_on\_termination (true)<br/>and device\_name, which is read from the image when unset. block\_device\_mappings adds volumes,<br/>each with a device\_name and ebs, or a virtual\_name for an instance store volume.<br/><br/>user\_data is plain text, up to 16 KB, and the module encodes it. user\_data\_base64 takes what is<br/>encoded already. It is stored in the state, and anything on the instance can read it: no secrets.<br/><br/>network\_interfaces replaces the one interface that the module makes. An interface without<br/>security\_groups takes vpc\_security\_group\_ids. instance\_market\_options = {} asks for Spot<br/>Instances. tag\_specifications adds tags by resource type (volume, network-interface).<br/><br/>A template made elsewhere is given by launch\_template\_id or launch\_template\_name, and<br/>launch\_template\_version ($Default when unset). Give the version as a number, by reference:<br/>$Latest and $Default never start an instance refresh. With a template made here the version is<br/>its latest one, and launch\_template\_version pins another.<br/><br/>mixed\_instances\_policy starts several instance types, On-Demand and Spot, from that template.<br/>overrides lists the types in order of preference, or the instance\_requirements to choose them by.<br/>Spot capacity comes from the price-capacity-optimized pools unless you say otherwise.<br/><br/>INSTANCE REFRESH: on by default. A new version of the template, or a change of<br/>mixed\_instances\_policy, replaces the instances a few at a time, with 90 to 100 percent of the<br/>group healthy. triggers names other arguments whose change does so too. enabled = false turns it off.<br/>min\_healthy\_percentage and max\_healthy\_percentage come from instance\_maintenance\_policy when that<br/>is set and they are not. scale\_in\_protected\_instances and standby\_instances are Ignore: such<br/>instances keep the old version.<br/><br/>SIZE: desired\_capacity is unset, so that scaling policies and schedules own it. Set, it is put<br/>back at every apply. scaling\_policies are keyed by name, each with a policy\_type<br/>(TargetTrackingScaling unless you say otherwise, StepScaling, SimpleScaling or PredictiveScaling)<br/>and its settings. schedules are keyed by name, each with at least one of min\_size, max\_size and<br/>desired\_capacity, and a recurrence (five cron fields, in UTC or in time\_zone) or a start\_time. A<br/>size left out is left alone.<br/><br/>HEALTH AND TRAFFIC: target\_group\_arns, load\_balancers (Classic) or traffic\_sources.<br/>health\_check\_type is then ELB (VPC\_LATTICE for a vpc-lattice source), and EC2 without any. The<br/>lists are complete: a target group attached to the group elsewhere is taken off.<br/><br/>LIFECYCLE HOOKS: lifecycle\_hooks can be changed at any time, and are made after the group, so the<br/>first instances miss them. initial\_lifecycle\_hooks catch the first ones too, and a change of<br/>them replaces the group.<br/><br/>AWS's own defaults, written out: default\_cooldown 300, capacity\_rebalance, protect\_from\_scale\_in<br/>and force\_delete false, max\_instance\_lifetime 0 (no limit) and termination\_policies Default.<br/>default\_instance\_warmup has none. enabled\_metrics is every group metric, and [] turns them off.<br/><br/>tags are added to the module's tags, on the group, its template, its instances and their volumes.<br/>timeouts sets the timeouts; each key left unset uses the provider's default. | <pre>map(object({<br/>    min_size              = number<br/>    max_size              = number<br/>    desired_capacity      = optional(number)<br/>    desired_capacity_type = optional(string)<br/><br/>    vpc_zone_identifier = optional(list(string), [])<br/>    availability_zones  = optional(list(string), [])<br/>    availability_zone_distribution = optional(object({<br/>      capacity_distribution_strategy = optional(string, "balanced-best-effort")<br/>    }))<br/>    placement_group = optional(string)<br/><br/>    launch_template_id      = optional(string)<br/>    launch_template_name    = optional(string)<br/>    launch_template_version = optional(string)<br/><br/>    launch_template = optional(object({<br/>      image_id      = string<br/>      instance_type = optional(string)<br/>      instance_requirements = optional(object({<br/>        memory_mib = object({<br/>          min = number<br/>          max = optional(number)<br/>        })<br/>        vcpu_count = object({<br/>          min = number<br/>          max = optional(number)<br/>        })<br/>        accelerator_manufacturers                               = optional(set(string))<br/>        accelerator_names                                       = optional(set(string))<br/>        accelerator_types                                       = optional(set(string))<br/>        allowed_instance_types                                  = optional(set(string))<br/>        bare_metal                                              = optional(string)<br/>        burstable_performance                                   = optional(string)<br/>        cpu_manufacturers                                       = optional(set(string))<br/>        excluded_instance_types                                 = optional(set(string))<br/>        instance_generations                                    = optional(set(string))<br/>        local_storage                                           = optional(string)<br/>        local_storage_types                                     = optional(set(string))<br/>        max_spot_price_as_percentage_of_optimal_on_demand_price = optional(number)<br/>        on_demand_max_price_percentage_over_lowest_price        = optional(number)<br/>        require_hibernate_support                               = optional(bool)<br/>        spot_max_price_percentage_over_lowest_price             = optional(number)<br/>        accelerator_count = optional(object({<br/>          min = optional(number)<br/>          max = optional(number)<br/>        }))<br/>        accelerator_total_memory_mib = optional(object({<br/>          min = optional(number)<br/>          max = optional(number)<br/>        }))<br/>        baseline_ebs_bandwidth_mbps = optional(object({<br/>          min = optional(number)<br/>          max = optional(number)<br/>        }))<br/>        memory_gib_per_vcpu = optional(object({<br/>          min = optional(number)<br/>          max = optional(number)<br/>        }))<br/>        network_bandwidth_gbps = optional(object({<br/>          min = optional(number)<br/>          max = optional(number)<br/>        }))<br/>        network_interface_count = optional(object({<br/>          min = optional(number)<br/>          max = optional(number)<br/>        }))<br/>        total_local_storage_gb = optional(object({<br/>          min = optional(number)<br/>          max = optional(number)<br/>        }))<br/>      }))<br/><br/>      description            = optional(string)<br/>      default_version        = optional(number)<br/>      update_default_version = optional(bool, true)<br/><br/>      vpc_security_group_ids      = optional(list(string), [])<br/>      associate_public_ip_address = optional(bool, false)<br/>      network_interfaces = optional(list(object({<br/>        associate_carrier_ip_address = optional(bool)<br/>        delete_on_termination        = optional(bool, true)<br/>        description                  = optional(string)<br/>        device_index                 = optional(number)<br/>        ena_queue_count              = optional(number)<br/>        interface_type               = optional(string)<br/>        ipv4_address_count           = optional(number)<br/>        ipv4_addresses               = optional(set(string))<br/>        ipv4_prefix_count            = optional(number)<br/>        ipv4_prefixes                = optional(set(string))<br/>        ipv6_address_count           = optional(number)<br/>        ipv6_addresses               = optional(set(string))<br/>        ipv6_prefix_count            = optional(number)<br/>        ipv6_prefixes                = optional(set(string))<br/>        network_card_index           = optional(number)<br/>        network_interface_id         = optional(string)<br/>        primary_ipv6                 = optional(bool)<br/>        private_ip_address           = optional(string)<br/>        security_groups              = optional(list(string), [])<br/>        connection_tracking_specification = optional(object({<br/>          tcp_established_timeout = optional(number)<br/>          udp_stream_timeout      = optional(number)<br/>          udp_timeout             = optional(number)<br/>        }))<br/>        ena_srd_specification = optional(object({<br/>          ena_srd_enabled     = optional(bool)<br/>          ena_srd_udp_enabled = optional(bool)<br/>        }))<br/>      })), [{}])<br/>      secondary_interfaces = optional(list(object({<br/>        secondary_subnet_id      = string<br/>        delete_on_termination    = optional(bool)<br/>        device_index             = optional(number)<br/>        interface_type           = optional(string)<br/>        network_card_index       = optional(number)<br/>        private_ip_address_count = optional(number)<br/>        private_ip_addresses     = optional(set(string))<br/>      })), [])<br/>      private_dns_name_options = optional(object({<br/>        enable_resource_name_dns_a_record    = optional(bool)<br/>        enable_resource_name_dns_aaaa_record = optional(bool)<br/>        hostname_type                        = optional(string)<br/>      }))<br/>      network_performance_options = optional(object({<br/>        bandwidth_weighting = string<br/>      }))<br/><br/>      iam_instance_profile = optional(string)<br/>      key_name             = optional(string)<br/>      metadata_options = optional(object({<br/>        http_endpoint               = optional(string, "enabled")<br/>        http_protocol_ipv6          = optional(string, "disabled")<br/>        http_put_response_hop_limit = optional(number, 1)<br/>        http_tokens                 = optional(string, "required")<br/>        instance_metadata_tags      = optional(string, "disabled")<br/>      }), {})<br/><br/>      user_data        = optional(string)<br/>      user_data_base64 = optional(string)<br/><br/>      root_block_device = optional(object({<br/>        device_name                = optional(string)<br/>        delete_on_termination      = optional(bool, true)<br/>        encrypted                  = optional(bool, true)<br/>        iops                       = optional(number)<br/>        kms_key_id                 = optional(string)<br/>        throughput                 = optional(number)<br/>        volume_initialization_rate = optional(number)<br/>        volume_size                = optional(number)<br/>        volume_type                = optional(string, "gp3")<br/>      }), {})<br/>      block_device_mappings = optional(list(object({<br/>        device_name  = string<br/>        no_device    = optional(string)<br/>        virtual_name = optional(string)<br/>        ebs = optional(object({<br/>          delete_on_termination      = optional(bool, true)<br/>          encrypted                  = optional(bool, true)<br/>          iops                       = optional(number)<br/>          kms_key_id                 = optional(string)<br/>          snapshot_id                = optional(string)<br/>          throughput                 = optional(number)<br/>          volume_initialization_rate = optional(number)<br/>          volume_size                = optional(number)<br/>          volume_type                = optional(string, "gp3")<br/>        }))<br/>      })), [])<br/><br/>      placement = optional(object({<br/>        affinity                = optional(string)<br/>        availability_zone       = optional(string)<br/>        group_id                = optional(string)<br/>        group_name              = optional(string)<br/>        host_id                 = optional(string)<br/>        host_resource_group_arn = optional(string)<br/>        partition_number        = optional(number)<br/>        spread_domain           = optional(string)<br/>        tenancy                 = optional(string)<br/>      }))<br/>      capacity_reservation_specification = optional(object({<br/>        capacity_reservation_preference = optional(string)<br/>        capacity_reservation_target = optional(object({<br/>          capacity_reservation_id                 = optional(string)<br/>          capacity_reservation_resource_group_arn = optional(string)<br/>        }))<br/>      }))<br/>      instance_market_options = optional(object({<br/>        market_type = optional(string, "spot")<br/>        spot_options = optional(object({<br/>          max_price = string<br/>        }))<br/>      }))<br/><br/>      disable_api_stop                     = optional(bool, false)<br/>      disable_api_termination              = optional(bool, false)<br/>      ebs_optimized                        = optional(bool)<br/>      hibernation                          = optional(bool, false)<br/>      instance_initiated_shutdown_behavior = optional(string)<br/>      kernel_id                            = optional(string)<br/>      license_configuration_arns           = optional(set(string), [])<br/>      monitoring                           = optional(bool, false)<br/>      ram_disk_id                          = optional(string)<br/><br/>      cpu_options = optional(object({<br/>        amd_sev_snp           = optional(string)<br/>        core_count            = optional(number)<br/>        nested_virtualization = optional(string)<br/>        threads_per_core      = optional(number)<br/>      }))<br/>      credit_specification = optional(object({<br/>        cpu_credits = string<br/>      }))<br/>      enclave_options = optional(object({<br/>        enabled = bool<br/>      }))<br/>      maintenance_options = optional(object({<br/>        auto_recovery = string<br/>      }))<br/><br/>      tag_specifications = optional(map(map(string)), {})<br/>    }))<br/><br/>    mixed_instances_policy = optional(object({<br/>      instances_distribution = optional(object({<br/>        on_demand_allocation_strategy            = optional(string)<br/>        on_demand_base_capacity                  = optional(number, 0)<br/>        on_demand_percentage_above_base_capacity = optional(number, 100)<br/>        spot_allocation_strategy                 = optional(string, "price-capacity-optimized")<br/>        spot_instance_pools                      = optional(number)<br/>        spot_max_price                           = optional(string)<br/>      }), {})<br/>      overrides = optional(list(object({<br/>        instance_type     = optional(string)<br/>        weighted_capacity = optional(string)<br/>        launch_template_specification = optional(object({<br/>          launch_template_id   = optional(string)<br/>          launch_template_name = optional(string)<br/>          version              = optional(string)<br/>        }))<br/>        instance_requirements = optional(object({<br/>          memory_mib = object({<br/>            min = number<br/>            max = optional(number)<br/>          })<br/>          vcpu_count = object({<br/>            min = number<br/>            max = optional(number)<br/>          })<br/>          accelerator_manufacturers                               = optional(set(string))<br/>          accelerator_names                                       = optional(set(string))<br/>          accelerator_types                                       = optional(set(string))<br/>          allowed_instance_types                                  = optional(set(string))<br/>          bare_metal                                              = optional(string)<br/>          burstable_performance                                   = optional(string)<br/>          cpu_manufacturers                                       = optional(set(string))<br/>          excluded_instance_types                                 = optional(set(string))<br/>          instance_generations                                    = optional(set(string))<br/>          local_storage                                           = optional(string)<br/>          local_storage_types                                     = optional(set(string))<br/>          max_spot_price_as_percentage_of_optimal_on_demand_price = optional(number)<br/>          on_demand_max_price_percentage_over_lowest_price        = optional(number)<br/>          require_hibernate_support                               = optional(bool)<br/>          spot_max_price_percentage_over_lowest_price             = optional(number)<br/>          accelerator_count = optional(object({<br/>            min = optional(number)<br/>            max = optional(number)<br/>          }))<br/>          accelerator_total_memory_mib = optional(object({<br/>            min = optional(number)<br/>            max = optional(number)<br/>          }))<br/>          baseline_ebs_bandwidth_mbps = optional(object({<br/>            min = optional(number)<br/>            max = optional(number)<br/>          }))<br/>          memory_gib_per_vcpu = optional(object({<br/>            min = optional(number)<br/>            max = optional(number)<br/>          }))<br/>          network_bandwidth_gbps = optional(object({<br/>            min = optional(number)<br/>            max = optional(number)<br/>          }))<br/>          network_interface_count = optional(object({<br/>            min = optional(number)<br/>            max = optional(number)<br/>          }))<br/>          total_local_storage_gb = optional(object({<br/>            min = optional(number)<br/>            max = optional(number)<br/>          }))<br/>        }))<br/>      })), [])<br/>    }))<br/><br/>    instance_refresh = optional(object({<br/>      enabled                      = optional(bool, true)<br/>      strategy                     = optional(string, "Rolling")<br/>      triggers                     = optional(set(string))<br/>      alarms                       = optional(list(string), [])<br/>      auto_rollback                = optional(bool, false)<br/>      checkpoint_delay             = optional(number)<br/>      checkpoint_percentages       = optional(list(number))<br/>      instance_warmup              = optional(number)<br/>      max_healthy_percentage       = optional(number)<br/>      min_healthy_percentage       = optional(number)<br/>      scale_in_protected_instances = optional(string, "Ignore")<br/>      skip_matching                = optional(bool, false)<br/>      standby_instances            = optional(string, "Ignore")<br/>    }), {})<br/>    instance_maintenance_policy = optional(object({<br/>      max_healthy_percentage = number<br/>      min_healthy_percentage = number<br/>    }))<br/>    instance_lifecycle_policy = optional(object({<br/>      terminate_hook_abandon = string<br/>    }))<br/><br/>    target_group_arns = optional(list(string), [])<br/>    load_balancers    = optional(list(string), [])<br/>    traffic_sources = optional(list(object({<br/>      identifier = string<br/>      type       = optional(string, "elbv2")<br/>    })), [])<br/><br/>    health_check_type         = optional(string)<br/>    health_check_grace_period = optional(number, 300)<br/><br/>    enabled_metrics     = optional(set(string))<br/>    metrics_granularity = optional(string, "1Minute")<br/><br/>    capacity_rebalance      = optional(bool, false)<br/>    default_cooldown        = optional(number, 300)<br/>    default_instance_warmup = optional(number)<br/>    max_instance_lifetime   = optional(number, 0)<br/>    protect_from_scale_in   = optional(bool, false)<br/>    suspended_processes     = optional(set(string), [])<br/>    termination_policies    = optional(list(string), ["Default"])<br/><br/>    wait_for_capacity_timeout        = optional(string, "10m")<br/>    wait_for_elb_capacity            = optional(number)<br/>    min_elb_capacity                 = optional(number)<br/>    ignore_failed_scaling_activities = optional(bool, false)<br/><br/>    force_delete            = optional(bool, false)<br/>    force_delete_warm_pool  = optional(bool, false)<br/>    service_linked_role_arn = optional(string)<br/>    context                 = optional(string)<br/><br/>    capacity_reservation_specification = optional(object({<br/>      capacity_reservation_preference = optional(string)<br/>      capacity_reservation_target = optional(object({<br/>        capacity_reservation_ids                 = optional(list(string))<br/>        capacity_reservation_resource_group_arns = optional(list(string))<br/>      }))<br/>    }))<br/>    warm_pool = optional(object({<br/>      max_group_prepared_capacity = optional(number)<br/>      min_size                    = optional(number, 0)<br/>      pool_state                  = optional(string, "Stopped")<br/>      instance_reuse_policy = optional(object({<br/>        reuse_on_scale_in = bool<br/>      }))<br/>    }))<br/><br/>    scaling_policies = optional(map(object({<br/>      policy_type               = optional(string, "TargetTrackingScaling")<br/>      enabled                   = optional(bool, true)<br/>      adjustment_type           = optional(string)<br/>      cooldown                  = optional(number)<br/>      estimated_instance_warmup = optional(number)<br/>      metric_aggregation_type   = optional(string)<br/>      min_adjustment_magnitude  = optional(number)<br/>      scaling_adjustment        = optional(number)<br/>      step_adjustments = optional(list(object({<br/>        scaling_adjustment          = number<br/>        metric_interval_lower_bound = optional(number)<br/>        metric_interval_upper_bound = optional(number)<br/>      })), [])<br/>      target_tracking_configuration = optional(object({<br/>        target_value     = number<br/>        disable_scale_in = optional(bool, false)<br/>        predefined_metric_specification = optional(object({<br/>          predefined_metric_type = string<br/>          resource_label         = optional(string)<br/>        }))<br/>        customized_metric_specification = optional(object({<br/>          metric_name       = optional(string)<br/>          namespace         = optional(string)<br/>          period            = optional(number)<br/>          statistic         = optional(string)<br/>          unit              = optional(string)<br/>          metric_dimensions = optional(map(string), {})<br/>          metrics = optional(list(object({<br/>            id          = string<br/>            expression  = optional(string)<br/>            label       = optional(string)<br/>            return_data = optional(bool, true)<br/>            metric_stat = optional(object({<br/>              metric_name = string<br/>              namespace   = string<br/>              stat        = string<br/>              period      = optional(number)<br/>              unit        = optional(string)<br/>              dimensions  = optional(map(string), {})<br/>            }))<br/>          })), [])<br/>        }))<br/>      }))<br/>      predictive_scaling_configuration = optional(object({<br/>        max_capacity_breach_behavior = optional(string, "HonorMaxCapacity")<br/>        max_capacity_buffer          = optional(number)<br/>        mode                         = optional(string, "ForecastOnly")<br/>        scheduling_buffer_time       = optional(number)<br/>        metric_specification = object({<br/>          target_value = number<br/>          predefined_metric_pair_specification = optional(object({<br/>            predefined_metric_type = string<br/>            resource_label         = optional(string)<br/>          }))<br/>          predefined_load_metric_specification = optional(object({<br/>            predefined_metric_type = string<br/>            resource_label         = optional(string)<br/>          }))<br/>          predefined_scaling_metric_specification = optional(object({<br/>            predefined_metric_type = string<br/>            resource_label         = optional(string)<br/>          }))<br/>          customized_load_metric_specification = optional(object({<br/>            metric_data_queries = list(object({<br/>              id          = string<br/>              expression  = optional(string)<br/>              label       = optional(string)<br/>              return_data = optional(bool, true)<br/>              metric_stat = optional(object({<br/>                metric_name = string<br/>                namespace   = string<br/>                stat        = string<br/>                unit        = optional(string)<br/>                dimensions  = optional(map(string), {})<br/>              }))<br/>            }))<br/>          }))<br/>          customized_scaling_metric_specification = optional(object({<br/>            metric_data_queries = list(object({<br/>              id          = string<br/>              expression  = optional(string)<br/>              label       = optional(string)<br/>              return_data = optional(bool, true)<br/>              metric_stat = optional(object({<br/>                metric_name = string<br/>                namespace   = string<br/>                stat        = string<br/>                unit        = optional(string)<br/>                dimensions  = optional(map(string), {})<br/>              }))<br/>            }))<br/>          }))<br/>          customized_capacity_metric_specification = optional(object({<br/>            metric_data_queries = list(object({<br/>              id          = string<br/>              expression  = optional(string)<br/>              label       = optional(string)<br/>              return_data = optional(bool, true)<br/>              metric_stat = optional(object({<br/>                metric_name = string<br/>                namespace   = string<br/>                stat        = string<br/>                unit        = optional(string)<br/>                dimensions  = optional(map(string), {})<br/>              }))<br/>            }))<br/>          }))<br/>        })<br/>      }))<br/>    })), {})<br/><br/>    schedules = optional(map(object({<br/>      min_size         = optional(number)<br/>      max_size         = optional(number)<br/>      desired_capacity = optional(number)<br/>      recurrence       = optional(string)<br/>      time_zone        = optional(string)<br/>      start_time       = optional(string)<br/>      end_time         = optional(string)<br/>    })), {})<br/><br/>    lifecycle_hooks = optional(map(object({<br/>      lifecycle_transition    = string<br/>      default_result          = optional(string, "ABANDON")<br/>      heartbeat_timeout       = optional(number, 3600)<br/>      notification_metadata   = optional(string)<br/>      notification_target_arn = optional(string)<br/>      role_arn                = optional(string)<br/>    })), {})<br/>    initial_lifecycle_hooks = optional(map(object({<br/>      lifecycle_transition    = string<br/>      default_result          = optional(string, "ABANDON")<br/>      heartbeat_timeout       = optional(number, 3600)<br/>      notification_metadata   = optional(string)<br/>      notification_target_arn = optional(string)<br/>      role_arn                = optional(string)<br/>    })), {})<br/><br/>    tags = optional(map(string), {})<br/><br/>    timeouts = optional(object({<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_launch_template_excluded_tag_keys"></a> [launch\_template\_excluded\_tag\_keys](#input\_launch\_template\_excluded\_tag\_keys) | Keys of tags that are left out of the launch templates, and so off the volumes: tags whose value changes at every run. In a template such a tag makes a new version at every apply, and with it an instance refresh. LastUpdated is the one that libre-devops/tags/aws writes. [] leaves nothing out. | `set(string)` | <pre>[<br/>  "LastUpdated"<br/>]</pre> | no |
| <a name="input_region"></a> [region](#input\_region) | Region to create the groups in. Unset means the provider's region. It has to be the Region of the subnets. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to the groups, their launch templates, their instances and their volumes. Each one also gets a Name tag: the group's name. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_arns"></a> [arns](#output\_arns) | Map of group name to ARN. |
| <a name="output_autoscaling_groups"></a> [autoscaling\_groups](#output\_autoscaling\_groups) | Map of group name to the full aws\_autoscaling\_group resource. |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of group name to id, which is the name. |
| <a name="output_launch_template_ids"></a> [launch\_template\_ids](#output\_launch\_template\_ids) | Map of group name to the id of the launch template made for it. |
| <a name="output_launch_template_latest_versions"></a> [launch\_template\_latest\_versions](#output\_launch\_template\_latest\_versions) | Map of group name to the number of the latest version of the launch template made for it. |
| <a name="output_launch_templates"></a> [launch\_templates](#output\_launch\_templates) | Map of group name to the full aws\_launch\_template resource. It holds the user data, which is not a place for secrets. |
| <a name="output_names"></a> [names](#output\_names) | Map of group name to the name AWS gives back. This is what a deployment group, an alarm's dimension and an ECS capacity provider take. |
| <a name="output_policy_arns"></a> [policy\_arns](#output\_policy\_arns) | Map of "<group>/<policy>" to the ARN of the scaling policy. This is what the alarm behind a step or simple scaling policy takes as its action. |
<!-- END_TF_DOCS -->
