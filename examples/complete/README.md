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

One to three web servers behind a load balancer, which follow their average CPU, in private subnets with no way
to the internet. The environment comes from the Terraform workspace (`terraform.workspace`), not a variable.
Run it with `just e2e complete`, which applies the stack then always destroys it.

| Part | What it is for |
|------|----------------|
| `role` | The module's policy for Session Manager, and the policy that `ssm_parameter` has ready for reading the parameter. |
| User data | Mounts the second volume on `/data`, writes the parameter to a page there, and serves it with Python on port 8080. The image has all it needs, so nothing is downloaded. |
| Load balancer | Internal, and HTTPS only, with a self-signed certificate so that the example needs no domain. It decides whether an instance is healthy. |
| Security groups | HTTPS from the VPC to the load balancer, port 8080 from the load balancer to the instances, and HTTPS from the instances to the VPC endpoints. |
| VPC endpoints | [`ssm` and `ssmmessages`](https://docs.aws.amazon.com/systems-manager/latest/userguide/setup-create-vpc.html) for Session Manager. The instances read the parameter through the first. |
| Scaling policy | Keeps the average CPU near 50 percent, with one to three instances. |
| Schedule | One instance again at 20:00 in London. The policy can still add more. |
| Lifecycle hook | Gives a new instance a minute for its user data before it counts as in service. |
| Operator role | `connect_policy_json` and nothing else: a shell on the instances of this group. Whoever applied the stack may assume it. |

A few minutes after the apply, with the
[Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)
on your computer, run the command that this prints:

```bash
terraform output session_commands
```

In that shell, `curl http://localhost:8080` gets the page. To see it in a browser at http://localhost:8080,
leave this running, as the identity that applied the stack:

```bash
instance_id=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$(terraform output -json names | jq -r '.[]')" \
  --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)

aws ssm start-session --target "$instance_id" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["8080"],"localPortNumber":["8080"]}'
```

To see an instance refresh, change `user_data` and apply again. The apply ends before the refresh does.

**What it costs**, while it exists with one instance, in London (`eu-west-2`) in January 2027:

| Item | US dollars an hour |
|------|--------------------|
| [One `t4g.nano`](https://aws.amazon.com/ec2/pricing/on-demand/) | 0.0047 |
| [Two interface endpoints](https://aws.amazon.com/privatelink/pricing/) in one Availability Zone, at 0.011 each | 0.0220 |
| [One application load balancer](https://aws.amazon.com/elasticloadbalancing/pricing/) | 0.0265 |
| [Two `gp3` volumes](https://aws.amazon.com/ebs/pricing/), at 0.0928 a GiB each month, for 18 GiB | 0.0023 |
| [Two alarms](https://aws.amazon.com/cloudwatch/pricing/) of the scaling policy, at 0.10 each month | 0.0003 |
| **Together** | **0.0558** |

Each further instance adds 0.0070 with its volumes. The load balancer also charges 0.0084 for each capacity
unit it uses, and the endpoints 0.01 for each GB that goes through them. A standard parameter is free.

The image is the one [the public parameter](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html) names today. A
newer image starts an instance refresh at the next apply: give `images` in the `ami` module a name to stay on
one.

The plan warns that each endpoint is in one Availability Zone, that the VPC has no flow log, and that the load
balancer keeps no access logs and is not protected from deletion. A test can do without all of it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.71.0, < 7.0.0 |
| <a name="requirement_tls"></a> [tls](#requirement\_tls) | >= 4.0.0, < 5.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.71.0, < 7.0.0 |
| <a name="provider_tls"></a> [tls](#provider\_tls) | >= 4.0.0, < 5.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_acm"></a> [acm](#module\_acm) | libre-devops/acm-certificate/aws | ~> 6.0 |
| <a name="module_ami"></a> [ami](#module\_ami) | libre-devops/ami-calculator/aws | ~> 6.0 |
| <a name="module_autoscaling_group"></a> [autoscaling\_group](#module\_autoscaling\_group) | ../../ | n/a |
| <a name="module_lb"></a> [lb](#module\_lb) | libre-devops/lb/aws | ~> 6.0 |
| <a name="module_operator_role"></a> [operator\_role](#module\_operator\_role) | libre-devops/iam-role/aws | ~> 6.0 |
| <a name="module_security_group"></a> [security\_group](#module\_security\_group) | libre-devops/security-group/aws | ~> 6.0 |
| <a name="module_ssm_parameter"></a> [ssm\_parameter](#module\_ssm\_parameter) | libre-devops/ssm-parameter/aws | ~> 6.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/aws | ~> 6.0 |
| <a name="module_vpc"></a> [vpc](#module\_vpc) | libre-devops/vpc/aws | ~> 6.0 |
| <a name="module_vpc_endpoint"></a> [vpc\_endpoint](#module\_vpc\_endpoint) | libre-devops/vpc-endpoint/aws | ~> 6.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [tls_private_key.this](https://registry.terraform.io/providers/hashicorp/tls/latest/docs/resources/private_key) | resource |
| [tls_self_signed_cert.this](https://registry.terraform.io/providers/hashicorp/tls/latest/docs/resources/self_signed_cert) | resource |
| [aws_availability_zones.available](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/availability_zones) | data source |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_session_context.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_session_context) | data source |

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
| <a name="output_launch_template_latest_versions"></a> [launch\_template\_latest\_versions](#output\_launch\_template\_latest\_versions) | Map of group name to the number of the latest version of its launch template. |
| <a name="output_load_balancer_dns_name"></a> [load\_balancer\_dns\_name](#output\_load\_balancer\_dns\_name) | Name of the load balancer, which resolves to its private addresses. |
| <a name="output_names"></a> [names](#output\_names) | Map of group name to name, which is what the aws autoscaling commands take. |
| <a name="output_operator_role_name"></a> [operator\_role\_name](#output\_operator\_role\_name) | Name of the role that may open a shell on the instances and do nothing else. |
| <a name="output_parameter_name"></a> [parameter\_name](#output\_parameter\_name) | Name of the parameter that the instances' role may read. |
| <a name="output_role_names"></a> [role\_names](#output\_role\_names) | Map of group name to the name of the role of its instances. |
| <a name="output_security_group_id"></a> [security\_group\_id](#output\_security\_group\_id) | Id of the instances' security group. |
| <a name="output_session_commands"></a> [session\_commands](#output\_session\_commands) | Map of group name to the command that opens a shell on one of its instances. |
| <a name="output_target_group_arn"></a> [target\_group\_arn](#output\_target\_group\_arn) | ARN of the target group that the instances are registered in. |
<!-- END_TF_DOCS -->
