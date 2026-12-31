# The newest Amazon Linux 2023 image, for the processor of the instance type.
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

  vpc_name = "vpc-${var.short}-${var.loc}-${terraform.workspace}-001"

  # AWS refuses a name that begins sg-, so this one begins secgrp-.
  group_name = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-001"
}

# Two private subnets in two zones, with no way in or out.
module "vpc" {
  source  = "libre-devops/vpc/aws"
  version = "~> 6.0"

  vpcs = {
    (local.vpc_name) = {
      cidr_block = var.cidr_block

      subnets = {
        "private-a" = { cidr_block = cidrsubnet(var.cidr_block, 8, 0), availability_zone = data.aws_availability_zones.available.names[0] }
        "private-b" = { cidr_block = cidrsubnet(var.cidr_block, 8, 1), availability_zone = data.aws_availability_zones.available.names[1] }
      }
    }
  }
}

# A group with no rules lets nothing in and nothing out.
module "security_group" {
  source  = "libre-devops/security-group/aws"
  version = "~> 6.0"

  security_groups = {
    (local.group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "Nothing in and nothing out"
    }
  }
}

# Minimal call: a group of one instance, required inputs only. The instance takes IMDSv2 only, its disk
# is encrypted, and it has no public address and no SSH key. AWS replaces it when it fails, and a change
# of the launch template replaces it as well. The environment comes from the Terraform workspace
# (terraform.workspace), not a variable.
module "autoscaling_group" {
  source = "../../"

  autoscaling_groups = {
    # The name of a group and of its launch template is unique in an account and Region, and the
    # complete example has -001.
    "asg-${var.short}-${var.loc}-${terraform.workspace}-min-001" = {
      min_size            = 1
      max_size            = 1
      vpc_zone_identifier = values(module.vpc.subnet_ids)

      launch_template = {
        image_id               = module.ami.ids["AmazonLinux2023"]
        instance_type          = "t4g.nano"
        vpc_security_group_ids = [module.security_group.ids[local.group_name]]
      }
    }
  }
}
