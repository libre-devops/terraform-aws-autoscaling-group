data "aws_caller_identity" "current" {}

# The role or user Terraform is running as, without the session's name: who may assume the operator
# role below.
data "aws_iam_session_context" "current" {
  arn = data.aws_caller_identity.current.arn
}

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

  # The name of a load balancer or a target group is up to 32 characters.
  asg_name          = "asg-${var.short}-${var.loc}-${terraform.workspace}-complete"
  certificate_name  = "acm-${var.short}-${var.loc}-${terraform.workspace}-asg"
  lb_name           = "alb-${var.short}-${var.loc}-${terraform.workspace}-asg"
  operator_role     = "role-${var.short}-${var.loc}-${terraform.workspace}-asg-operator"
  role_name         = "role-${var.short}-${var.loc}-${terraform.workspace}-asg-complete"
  settings_name     = "/${var.short}/${terraform.workspace}/asg/index"
  target_group_name = "tg-${var.short}-${var.loc}-${terraform.workspace}-asg"
  vpc_name          = "vpc-${var.short}-${var.loc}-${terraform.workspace}-asg-complete"

  # AWS refuses a name that begins sg-, so these begin secgrp-.
  endpoints_group = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-asg-complete-endpoints"
  group_name      = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-asg-complete"
  lb_group        = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-asg-complete-alb"

  private_subnets = module.vpc.subnet_ids_by_route_table["${local.vpc_name}/private"]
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

# The load balancer takes HTTPS from the VPC, and the instances take HTTP from the load balancer and from
# nothing else. They reach the VPC endpoints over HTTPS and nothing else.
module "security_group" {
  source  = "libre-devops/security-group/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  security_groups = {
    (local.lb_group) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "Load balancer"

      ingress = {
        https = { cidr_ipv4 = module.vpc.cidr_blocks[local.vpc_name], port = 443, description = "HTTPS from the VPC" }
      }
      egress = {
        instances = { security_group = local.group_name, port = 8080, description = "HTTP to the instances" }
      }
    }

    (local.group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "Instances"

      ingress = {
        load-balancer = { security_group = local.lb_group, port = 8080, description = "HTTP from the load balancer" }
      }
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

# What Session Manager needs: its API, and the channel that a session runs through. The instances read the
# parameter through the first one. One zone has them, and the instances of both zones use them.
module "vpc_endpoint" {
  source  = "libre-devops/vpc-endpoint/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  vpc_endpoints = {
    for service in ["ssm", "ssmmessages"] : "vpce-${var.short}-${var.loc}-${terraform.workspace}-asg-complete-${service}" => {
      vpc_id             = module.vpc.ids[local.vpc_name]
      service            = service
      subnet_ids         = [module.vpc.subnet_ids["${local.vpc_name}/private-a"]]
      security_group_ids = [module.security_group.ids[local.endpoints_group]]
    }
  }
}

# --- The load balancer: private addresses, and HTTPS only -----------------------------------------------

# A self-signed certificate, only so that the example needs no domain. Its key is in this state,
# because tls_private_key keeps it there: a real certificate is requested from ACM, not made here.
resource "tls_private_key" "this" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "this" {
  private_key_pem = tls_private_key.this.private_key_pem

  subject {
    common_name = "app.example.com"
  }

  dns_names             = ["app.example.com"]
  validity_period_hours = 720
  allowed_uses          = ["digital_signature", "key_encipherment", "server_auth"]
}

module "acm" {
  source  = "libre-devops/acm-certificate/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  certificates = {
    (local.certificate_name) = { certificate_body = tls_self_signed_cert.this.cert_pem }
  }

  private_keys = {
    (local.certificate_name) = tls_private_key.this.private_key_pem
  }
}

module "lb" {
  source  = "libre-devops/lb/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  # No targets here: the Auto Scaling group registers its instances.
  target_groups = {
    (local.target_group_name) = {
      port                 = 8080
      vpc_id               = module.vpc.ids[local.vpc_name]
      deregistration_delay = 30
    }
  }

  load_balancers = {
    (local.lb_name) = {
      subnets         = local.private_subnets
      security_groups = [module.security_group.ids[local.lb_group]]

      # Port 80 stays closed, with nothing there to send a client on to HTTPS.
      redirect_http_to_https = false

      listeners = {
        https = {
          certificate_arn = module.acm.arns[local.certificate_name]
          forward         = { target_group = local.target_group_name }
        }
      }
    }
  }
}

# --- The group ------------------------------------------------------------------------------------------

# The page that the web servers have.
module "ssm_parameter" {
  source  = "libre-devops/ssm-parameter/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  parameters = {
    (local.settings_name) = { type = "String", insecure_value = "Built with terraform-aws-autoscaling-group" }
  }
}

# Complete call: a group of one to three web servers behind a load balancer, which follows the average CPU.
module "autoscaling_group" {
  source = "../../"

  region = local.region
  tags   = module.tags.tags

  autoscaling_groups = {
    (local.asg_name) = {
      min_size            = 1
      max_size            = 3
      vpc_zone_identifier = local.private_subnets

      # An instance that stops answering the load balancer is replaced.
      target_group_arns = [module.lb.target_group_arns[local.target_group_name]]

      launch_template = {
        image_id               = module.ami.ids["AmazonLinux2023"]
        instance_type          = "t4g.nano"
        vpc_security_group_ids = [module.security_group.ids[local.group_name]]

        # The policy for Session Manager is there already. A policy for the workload is one line.
        role = {
          name        = local.role_name
          description = "Role of the instances of ${local.asg_name}."
          policies    = { read-settings = module.ssm_parameter.read_policy_json }
        }

        # Beside depends_on, so that the module has nothing to read about the image, which the plan would
        # put off to the apply.
        root_block_device = { device_name = module.ami.root_device_names["AmazonLinux2023"] }

        # Every instance gets an empty one of its own, which goes when the instance does.
        block_device_mappings = [
          { device_name = "/dev/sdf", ebs = { volume_size = 10 } }
        ]

        # The image has Python and the AWS CLI, so nothing is downloaded. The role is as new as the first
        # instance, so the script asks for the parameter until the role may read it.
        user_data = <<-EOT
          #!/bin/bash
          set -euo pipefail

          mkfs -t xfs /dev/sdf
          mkdir -p /data
          echo "UUID=$(blkid -s UUID -o value /dev/sdf) /data xfs defaults,nofail 0 2" >> /etc/fstab
          mount /data

          mkdir /data/www
          for _ in $(seq 30); do
            aws ssm get-parameter --region ${local.region} --name ${local.settings_name} \
              --query Parameter.Value --output text > /data/www/index.html && break
            sleep 5
          done

          cat > /etc/systemd/system/web.service <<'UNIT'
          [Unit]
          Description=Web server
          RequiresMountsFor=/data

          [Service]
          DynamicUser=yes
          ExecStart=/usr/bin/python3 -m http.server 8080 --directory /data/www
          Restart=always

          [Install]
          WantedBy=multi-user.target
          UNIT

          systemctl daemon-reload
          systemctl enable --now web.service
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

  # An instance needs the way to the endpoints and the parameter when it starts, and the load balancer has
  # to be there to find it healthy.
  depends_on = [module.lb, module.security_group, module.ssm_parameter, module.vpc_endpoint]
}

# --- Who may open a session -----------------------------------------------------------------------------

# A person who works on these instances: a role that holds the module's policy for sessions and nothing
# else. Whoever runs this apply may assume it. The self-test does, to show that the policy is enough and
# lets through nothing else.
module "operator_role" {
  source  = "libre-devops/iam-role/aws"
  version = "~> 6.0"

  tags = module.tags.tags

  roles = {
    (local.operator_role) = {
      description     = "Opens a shell on the instances of ${local.asg_name}, and nothing else."
      trust           = { aws_principals = [data.aws_iam_session_context.current.issuer_arn] }
      inline_policies = { connect = { json = module.autoscaling_group.connect_policy_json } }
    }
  }
}
