<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

**Billed while it exists:** each instance is charged
[by the second](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-lifecycle.html), with a
minimum of a minute, and [its two volumes](https://aws.amazon.com/ebs/pricing/) as well. The
NAT gateway is charged for [each hour it exists and each gigabyte it processes](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html),
and its public address by the hour. The scaling policy has
[CloudWatch alarms](https://aws.amazon.com/cloudwatch/pricing/), which are charged too.

One to three web servers in private subnets, which follow their average CPU. Nothing can come in to them. The
environment comes from the Terraform workspace (`terraform.workspace`), not a variable. Run it with
`just e2e complete`, which applies the stack then always destroys it.

| Part | What it is for |
|------|----------------|
| Private subnets and NAT gateway | Two zones for the instances, and a way out with no way in. |
| Role and instance profile | `AmazonSSMManagedInstanceCore`, which lets Systems Manager manage the instances. |
| User data | Mounts the second volume on `/data`, then installs nginx and starts it. |
| Scaling policy | Keeps the average CPU near 50 percent, with one to three instances. |
| Schedule | One instance again at 20:00 in London. The policy can still add more. |
| Lifecycle hook | Gives a new instance a minute for its user data before it counts as in service. |

A few minutes after the apply, with the
[Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)
on your computer, the first web server answers on http://localhost:8080 while this runs:

```bash
instance_id=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$(terraform output -json names | jq -r '.[]')" \
  --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)

aws ssm start-session --target "$instance_id" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["80"],"localPortNumber":["8080"]}'
```

To see an instance refresh, change `user_data` and apply again. The apply ends before the refresh does.

The image is the one [the public parameter](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html) names today. A
newer image starts an instance refresh at the next apply: put an image id in `image_id` to stay on one.

The plan warns that the VPC has no flow log, which a test VPC can do without.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
data "aws_partition" "current" {}

# The newest Amazon Linux 2023 image, for the processor of the instance type. A newer image starts
# an instance refresh at the next apply: give the image a name here to stay on one.
module "ami" {
  source  = "libre-devops/ami-calculator/aws"
  version = "~> 6.0"

  images = {
    "AmazonLinux2023" = { instance_type = "t4g.nano" }
  }
}

# The zones of the region that every account has: Local Zones, which are opted in to, are left out.
data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  asg_name  = "asg-${var.short}-${var.loc}-${terraform.workspace}-001"
  role_name = "role-${var.short}-${terraform.workspace}-asg-complete"
  vpc_name  = "vpc-${var.short}-${var.loc}-${terraform.workspace}-001"

  # AWS refuses a name that begins sg-, so this one begins secgrp-.
  group_name = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-001"

  zone_a = data.aws_availability_zones.available.names[0]
  zone_b = data.aws_availability_zones.available.names[1]
}

module "tags" {
  source  = "libre-devops/tags/aws"
  version = "~> 6.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_tags = {
    Application = "terraform-aws-autoscaling-group"
    ManagedBy   = "Terraform"
  }
}

# The instances go in the two private subnets. The one NAT gateway, in a public subnet, is the way out of
# both.
module "vpc" {
  source  = "libre-devops/vpc/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  vpcs = {
    (local.vpc_name) = {
      cidr_block = var.cidr_block

      subnets = {
        "public-a"  = { cidr_block = cidrsubnet(var.cidr_block, 8, 0), availability_zone = local.zone_a, route_table = "public" }
        "public-b"  = { cidr_block = cidrsubnet(var.cidr_block, 8, 1), availability_zone = local.zone_b, route_table = "public" }
        "private-a" = { cidr_block = cidrsubnet(var.cidr_block, 8, 10), availability_zone = local.zone_a, route_table = "private" }
        "private-b" = { cidr_block = cidrsubnet(var.cidr_block, 8, 11), availability_zone = local.zone_b, route_table = "private" }
      }

      route_tables = {
        public  = { internet_gateway = true }
        private = { nat_gateway = "egress" }
      }

      nat_gateways = { egress = { subnet = "public-a" } }
    }
  }
}

# HTTPS out is all that Session Manager and the package repositories need. Nothing comes in.
module "security_group" {
  source  = "libre-devops/security-group/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  security_groups = {
    (local.group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "HTTPS out and nothing in"

      egress = {
        https = { cidr_ipv4 = "0.0.0.0/0", port = 443, description = "HTTPS to AWS and the package repositories" }
      }
    }
  }
}

module "iam_role" {
  source  = "libre-devops/iam-role/aws"
  version = "~> 6.0"

  tags = module.tags.tags

  roles = {
    (local.role_name) = {
      description         = "Lets Systems Manager manage the instances of ${local.asg_name}."
      trust               = { services = ["ec2.amazonaws.com"] }
      managed_policy_arns = ["arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"]
      instance_profile    = true
    }
  }
}

# Complete call: a group of one to three web servers that follows the average CPU.
module "autoscaling_group" {
  source = "../../"

  region = local.region
  tags   = module.tags.tags

  autoscaling_groups = {
    (local.asg_name) = {
      min_size            = 1
      max_size            = 3
      vpc_zone_identifier = module.vpc.subnet_ids_by_route_table["${local.vpc_name}/private"]

      launch_template = {
        image_id               = module.ami.ids["AmazonLinux2023"]
        instance_type          = "t4g.nano"
        vpc_security_group_ids = [module.security_group.ids[local.group_name]]
        iam_instance_profile   = module.iam_role.instance_profile_names[local.role_name]

        # Given, so that nothing about the image has to be read while other parts of the stack change.
        root_block_device = { device_name = module.ami.root_device_names["AmazonLinux2023"] }

        # Every instance gets an empty one of its own, which goes when the instance does.
        block_device_mappings = [
          { device_name = "/dev/sdf", ebs = { volume_size = 10 } }
        ]

        user_data = <<-EOT
          #!/bin/bash
          set -euo pipefail

          mkfs -t xfs /dev/sdf
          mkdir -p /data
          echo "UUID=$(blkid -s UUID -o value /dev/sdf) /data xfs defaults,nofail 0 2" >> /etc/fstab
          mount /data

          dnf install -y nginx
          systemctl enable --now nginx
        EOT
      }

      # An instance that has just started is busy with its user data. Its CPU counts after this time.
      default_instance_warmup = 120

      scaling_policies = {
        cpu = {
          target_tracking_configuration = {
            target_value                    = 50
            predefined_metric_specification = { predefined_metric_type = "ASGAverageCPUUtilization" }
          }
        }
      }

      # Back to one instance for the night. The minimum and the maximum stay as they are above.
      schedules = {
        night = { recurrence = "0 20 * * *", time_zone = "Europe/London", desired_capacity = 1 }
      }

      # Gives the user data a minute before a new instance counts as in service.
      lifecycle_hooks = {
        start = {
          lifecycle_transition = "autoscaling:EC2_INSTANCE_LAUNCHING"
          default_result       = "CONTINUE"
          heartbeat_timeout    = 60
        }
      }

      tags = { Role = "web" }
    }
  }

  # The way out and the role's policy have to be there when the first instance starts.
  depends_on = [module.vpc, module.security_group, module.iam_role]
}
```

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

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_ami"></a> [ami](#module\_ami) | libre-devops/ami-calculator/aws | ~> 6.0 |
| <a name="module_autoscaling_group"></a> [autoscaling\_group](#module\_autoscaling\_group) | ../../ | n/a |
| <a name="module_iam_role"></a> [iam\_role](#module\_iam\_role) | libre-devops/iam-role/aws | ~> 6.0 |
| <a name="module_security_group"></a> [security\_group](#module\_security\_group) | libre-devops/security-group/aws | ~> 6.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/aws | ~> 6.0 |
| <a name="module_vpc"></a> [vpc](#module\_vpc) | libre-devops/vpc/aws | ~> 6.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_availability_zones.available](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/availability_zones) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_cidr_block"></a> [cidr\_block](#input\_cidr\_block) | IPv4 range of the VPC. | `string` | `"10.0.0.0/16"` | no |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short AWS region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to AWS region names. | `map(string)` | <pre>{<br/>  "eun1": "eu-north-1",<br/>  "euw1": "eu-west-1",<br/>  "euw2": "eu-west-2",<br/>  "use1": "us-east-1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_launch_template_ids"></a> [launch\_template\_ids](#output\_launch\_template\_ids) | Map of group name to the id of its launch template. |
| <a name="output_launch_template_latest_versions"></a> [launch\_template\_latest\_versions](#output\_launch\_template\_latest\_versions) | Map of group name to the number of the latest version of its launch template. |
| <a name="output_names"></a> [names](#output\_names) | Map of group name to name, which is what the aws autoscaling commands take. |
<!-- END_TF_DOCS -->
