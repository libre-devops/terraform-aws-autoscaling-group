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

EC2 Auto Scaling groups keyed by name, each with its launch template and the role of its instances: reached with Session Manager and through no open port, with an instance refresh when the template changes.

[![CI](https://github.com/libre-devops/terraform-aws-autoscaling-group/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-aws-autoscaling-group/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-aws-autoscaling-group?sort=semver&label=release)](https://github.com/libre-devops/terraform-aws-autoscaling-group/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-aws-autoscaling-group)](./LICENSE)

---

## Overview

The key of the `autoscaling_groups` map is the group's name, which its launch template and the `Name` tag of its
instances take as well. A group needs `min_size`, `max_size`, subnets, and a `launch_template` with an image, a
type and a security group, or a template made elsewhere. The module makes the role of the instances and its
instance profile, and [Session Manager](#getting-onto-an-instance) opens a shell on them.

| Setting | Default | Why |
|---------|---------|-----|
| `launch_template.role.create` | true | A role for the instances of this group, which [holds only what it is given](#role). Set it to false to bring an instance profile in `iam_instance_profile`. |
| `launch_template.role.session_manager` | true | The five actions that Session Manager needs. Set it to false where the [whole account](#getting-onto-an-instance) has that already. |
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

The outputs are maps keyed by the group's name (`names`, `arns`, `launch_template_ids`, `role_arns`,
`role_names`, `instance_profile_names`), and those of scaling policies by `"<group>/<policy>"`.
`session_commands` has the command that opens a shell on an instance of each group, and
`connect_policy_json` the policy of whoever may use it. `autoscaling_groups` and `launch_templates` hold the
full resources.

### Upgrading from 6.0.1

A launch template that has an `iam_instance_profile` needs one more line, and then plans as before:

```hcl
      launch_template = {
        iam_instance_profile = module.iam_role.instance_profile_names[local.role_name]
        role                 = { create = false }
        # The rest stays as it is.
      }
```

Without it the plan stops with an error that names the group and the line.

A launch template that had no instance profile gets no error. It gets a role for Session Manager, which is a
new version of the template, so an [instance refresh](#what-replaces-the-instances) replaces the instances.
Give it `role = { create = false }` to leave it as it is. A group with a template made elsewhere does not
change.

To take up the module's role instead, take `iam_instance_profile` out and put the workload's policies in
[`role`](#role). That is a new version of the template too. Keep the old role until the instance refresh is
over, because the running instances still use it.

### What replaces the instances

| Change | What happens |
|--------|--------------|
| `launch_template`, or the version of a template made elsewhere | An [instance refresh](https://docs.aws.amazon.com/autoscaling/ec2/userguide/asg-instance-refresh.html): new instances take over a few at a time. A parameter that always gives the newest image does this whenever AWS publishes one. |
| `role.name`, `role.path`, or another `iam_instance_profile` | The same, because the template names the instance profile. |
| `mixed_instances_policy`, or an argument named in `instance_refresh.triggers` | The same. |
| Sizes, scaling policies, schedules, health checks, target groups, the policies in `role` | Changed in place. The instances stay. |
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
[terraform-aws-tags](https://github.com/libre-devops/terraform-aws-tags) writes. The group and its instances
have it. The role and its instance profile take the module's tags and those in `role.tags`.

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

[Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html) opens a
shell with no inbound rule, no bastion and no SSH key. The instances of a group come and go, so the command in
the output `session_commands` looks up the first one that is in service. For a certain one:

```bash
aws ssm start-session --region eu-west-2 --target <instance id>
```

Your computer needs the
[Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html).
An instance [needs](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-prerequisites.html):

- **SSM Agent**, which [Amazon Linux 2023 and some other images have](https://docs.aws.amazon.com/systems-manager/latest/userguide/ami-preinstalled-agent.html).
- **Permission**, which the group's role has. The
  [five actions](https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-create-iam-instance-profile.html)
  do for Session Manager. The managed policy
  [`AmazonSSMManagedInstanceCore`](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html)
  is for the rest of Systems Manager, such as State Manager, Patch Manager and Inventory, and also reads
  every parameter in the account's Parameter Store: give it in `role.policy_arns` when you use them.
- **A way out over HTTPS**. In a private subnet that is an
  [interface endpoint](https://github.com/libre-devops/terraform-aws-vpc-endpoint) for
  [`ssm` and one for `ssmmessages`](https://docs.aws.amazon.com/systems-manager/latest/userguide/setup-create-vpc.html),
  as in the [easy example](./examples/easy). SSM Agent older than 3.3.40.0 needs
  [`ec2messages`](https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-setting-up-messageAPIs.html)
  as well.
- **A security group** that lets HTTPS out to those endpoints. It needs no rule in, because SSM Agent opens
  every connection itself. [terraform-aws-security-group](https://github.com/libre-devops/terraform-aws-security-group)
  makes both groups in one call:

```hcl
  security_groups = {
    (local.group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "Instances"
      egress      = { endpoints = { security_group = local.endpoints_group, port = 443, description = "HTTPS to the VPC endpoints" } }
    }
    (local.endpoints_group) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "VPC endpoints"
      ingress     = { instances = { security_group = local.group_name, port = 443, description = "HTTPS from the instances" } }
    }
  }
```

DNS and the metadata service need no rule:
[security groups do not filter them](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html).

An agent that finds no way out when the instance starts [tries again after five minutes](https://github.com/aws/amazon-ssm-agent/blob/mainline/agent/hibernation/hibernation.go).
`depends_on` with the security groups and the endpoints on the module call saves that wait. Give
`root_block_device.device_name` beside it, as the examples do: the module then has nothing to read about the
image, which the plan would put off to the apply.

**Who may open a session.** `connect_policy_json` is an IAM policy for the people who work on these
instances, and `connect_policy_json_by_group` has one for each group. It allows a shell on the instances of
the groups in this call and on no other, and lets nobody into
[somebody else's session](https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-restrict-access-examples.html).
It knows an instance by the tag `aws:autoscaling:groupName`, which
[Auto Scaling puts on each one](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-tagging.html)
and nobody can write. It also lets its holder list the Auto Scaling groups of the account, to find an
instance: that action [takes no narrower resource](https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazonec2autoscaling.html).

It allows [no other session document](https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-specify-session-document.html),
so no port forwarding and no SSH:
[terraform-aws-ssm-session](https://github.com/libre-devops/terraform-aws-ssm-session) has those. The list of
instances in the console takes
[more permissions](https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-restrict-access-quickstart.html).

```hcl
module "operators" {
  source  = "libre-devops/iam-role/aws"
  version = "~> 6.0"

  roles = {
    "role-ldo-prd-operator" = {
      trust           = { aws_principals = [local.sign_in_role_arn] }
      inline_policies = { connect = { json = module.autoscaling_group.connect_policy_json } }
    }
  }
}
```

Where the account encrypts sessions with a KMS key of its own, the instances' role
[needs `kms:Decrypt`](https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-create-iam-instance-profile.html)
with that key and the person `kms:GenerateDataKey`. Where it keeps session logs, the role needs to write to
the bucket or log group. Both go in `role.policy_statements`.

**For the whole account.**
[Default Host Management Configuration](https://docs.aws.amazon.com/systems-manager/latest/userguide/fleet-manager-default-host-management-configuration.html)
lets Systems Manager manage every instance of an account and Region that takes IMDSv2, with no instance
profile. `ssm.default_host_management` in
[terraform-aws-account-baseline](https://github.com/libre-devops/terraform-aws-account-baseline) turns it on.
The agent tries the instance's own role first, so in such an account set
`role = { session_manager = false }`: the role is then for the workload alone, and the account's
configuration does the rest. It can take up to 30 minutes to reach an instance.

### Role

The role trusts `ec2.amazonaws.com` and has the policy for Session Manager. What the workload calls goes in
`role`. Some modules have the policy ready as an output, and `role.policies` takes it:

```hcl
        role = {
          policies = {
            read-uploads  = module.s3.read_policy_json_by_bucket[local.bucket_name]
            read-settings = module.ssm_parameter.read_policy_json_by_parameter[local.parameter_name]
          }
          policy_statements = {
            ReadOrders = { actions = ["dynamodb:GetItem", "dynamodb:Query"], resources = [local.orders_table_arn] }
          }
          policy_arns = ["arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"]
        }
```

The role and its instance profile are named after the group. IAM has
[one set of names for the whole account](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_iam-quotas.html),
whatever the Region, and takes 64 characters without spaces or parentheses there. So a group of the same name
in a second Region needs a `role.name`, and so does one with a longer name. Whoever runs the apply needs
permission to make roles, and to
[pass them to EC2](https://docs.aws.amazon.com/autoscaling/ec2/userguide/us-iam-role.html).

With an instance profile of your own, the output `session_manager_policy_json` is the policy for Session
Manager and `assume_role_policy_json` the trust policy.

A new `role.name`, or `role = { create = false }`, deletes the old role in the same apply, and
[a running instance cannot do without its role](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_manage_delete.html):
its workload has no permissions until the instance refresh has replaced it. To change over without that gap,
start a second group beside this one.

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
| System-assigned managed identity | The role and instance profile that the module makes | `launch_template.role`, on by default. |
| User-assigned managed identity | An instance profile that you bring | `iam_instance_profile`, from [terraform-aws-iam-role](https://github.com/libre-devops/terraform-aws-iam-role). |
| Azure Bastion, Microsoft Entra ID SSH login | Session Manager | `session_commands`. No bastion to deploy. |
| Virtual Machine Administrator Login role | IAM policy for Session Manager | `connect_policy_json`. |
| Network interface and NSG of the scale set | Security groups in the launch template | `vpc_security_group_ids`, from [terraform-aws-security-group](https://github.com/libre-devops/terraform-aws-security-group). |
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
  version = "~> 6.1"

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
        role                   = { policies = { read-settings = module.ssm_parameter.read_policy_json } }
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

- [`examples/easy`](./examples/easy) - a group of one instance in private subnets with no way to the internet,
  and the two VPC endpoints through which Session Manager reaches it.
- [`examples/minimal`](./examples/minimal) - the smallest call for a group that brings its own instance
  profile.
- [`examples/complete`](./examples/complete) - one to three web servers behind an internal load balancer that
  follow the average CPU, with a role that reads a parameter, a second volume, a schedule, a lifecycle hook,
  tags, and a role for a person who may open a session.

All three are billed while they exist. Each README has what an hour costs.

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
`easy`, so nothing is left running). Releasing is also `just`:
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
