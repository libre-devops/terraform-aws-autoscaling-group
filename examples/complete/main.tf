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
