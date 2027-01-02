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

  asg_name = "asg-${var.short}-${var.loc}-${terraform.workspace}-easy"
  vpc_name = "vpc-${var.short}-${var.loc}-${terraform.workspace}-asg-easy"

  # AWS refuses a name that begins sg-, so these begin secgrp-.
  group_name      = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-asg-easy"
  endpoints_group = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-asg-easy-endpoints"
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

# The newest Amazon Linux 2023 image, for the processor of the instance type.
module "ami" {
  source  = "libre-devops/ami-calculator/aws"
  version = "~> 6.0"

  images = {
    "AmazonLinux2023" = { instance_type = "t4g.nano" }
  }
}

# --- The network: two private subnets with no way to the internet ---------------------------------------

module "vpc" {
  source  = "libre-devops/vpc/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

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

# Nothing comes in to the instances. They reach the VPC endpoints over HTTPS and nothing else.
module "security_group" {
  source  = "libre-devops/security-group/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  security_groups = {
    (local.group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "Instances"

      egress = {
        endpoints = { security_group = local.endpoints_group, port = 443, description = "HTTPS to the VPC endpoints" }
      }
    }

    (local.endpoints_group) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "VPC endpoints"

      ingress = {
        instances = { security_group = local.group_name, port = 443, description = "HTTPS from the instances" }
      }
    }
  }
}

# What Session Manager needs where there is no way to the internet: its API, and the channel that a
# session runs through. One zone has them, and the instances of both zones use them.
module "vpc_endpoint" {
  source  = "libre-devops/vpc-endpoint/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  vpc_endpoints = {
    for service in ["ssm", "ssmmessages"] : "vpce-${var.short}-${var.loc}-${terraform.workspace}-asg-easy-${service}" => {
      vpc_id             = module.vpc.ids[local.vpc_name]
      service            = service
      subnet_ids         = [module.vpc.subnet_ids["${local.vpc_name}/private-a"]]
      security_group_ids = [module.security_group.ids[local.endpoints_group]]
    }
  }
}

# --- The group ----------------------------------------------------------------------------------------

# Easy call: a group of one instance, from an image, a type, two subnets and a security group. The module
# makes the launch template, the instances' role and its instance profile, and Session Manager reaches
# them through no open port. The environment comes from the Terraform workspace (terraform.workspace), not
# a variable.
module "autoscaling_group" {
  source = "../../"

  region = local.region
  tags   = module.tags.tags

  autoscaling_groups = {
    (local.asg_name) = {
      min_size            = 1
      max_size            = 1
      vpc_zone_identifier = values(module.vpc.subnet_ids)

      launch_template = {
        image_id               = module.ami.ids["AmazonLinux2023"]
        instance_type          = "t4g.nano"
        vpc_security_group_ids = [module.security_group.ids[local.group_name]]

        # Beside depends_on, so that the module has nothing to read about the image, which the plan would
        # put off to the apply.
        root_block_device = { device_name = module.ami.root_device_names["AmazonLinux2023"] }
      }
    }
  }

  # With the way to the endpoints there first, an instance is ready for a session within a minute or two.
  depends_on = [module.security_group, module.vpc_endpoint]
}
