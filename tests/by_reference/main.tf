# A caller of the module whose references are not known until apply: two subnets, a security group, an
# instance profile, a managed policy, a queue and a key are made in the same run. The provider is declared
# here so that the mocked one is passed down.
terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.57.1, < 7.0.0"
    }
  }
}

resource "aws_vpc" "this" {
  cidr_block = "10.0.0.0/16"
}

resource "aws_subnet" "this" {
  count = 2

  vpc_id     = aws_vpc.this.id
  cidr_block = "10.0.${count.index}.0/24"
}

resource "aws_security_group" "this" {
  name        = "ldo-euw2-tst-shared"
  description = "Brought by the caller"
  vpc_id      = aws_vpc.this.id
}

resource "aws_iam_role" "this" {
  name               = "role-ldo-tst-shared"
  assume_role_policy = module.autoscaling_group.assume_role_policy_json
}

resource "aws_iam_role_policy" "this" {
  name   = "session-manager"
  role   = aws_iam_role.this.name
  policy = module.autoscaling_group.session_manager_policy_json
}

# A name that AWS makes up, so that it is not known at plan either.
resource "aws_iam_instance_profile" "this" {
  name_prefix = "profile-ldo-tst-"
  role        = aws_iam_role.this.name
}

resource "aws_iam_policy" "this" {
  name   = "policy-ldo-tst-shared"
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "ec2:DescribeTags", Resource = "*" }] })
}

resource "aws_sqs_queue" "this" {
  name                    = "sqs-ldo-euw2-tst-work"
  sqs_managed_sse_enabled = true
}

resource "aws_kms_key" "this" {
  description         = "The key of the volumes."
  enable_key_rotation = true
}

# Who may open a session, made from the module's own outputs. Whether there is a policy has to be known
# at plan: libre-devops/iam-role/aws asks the same.
resource "aws_iam_role" "caller" {
  name               = "role-ldo-tst-caller"
  assume_role_policy = module.autoscaling_group.assume_role_policy_json
}

resource "aws_iam_role_policy" "caller" {
  for_each = { for name, json in module.autoscaling_group.connect_policy_json_by_group : name => json if json != null }

  name   = each.key
  role   = aws_iam_role.caller.name
  policy = each.value
}

module "autoscaling_group" {
  source = "../../"

  autoscaling_groups = {
    # Brings an instance profile.
    brings = {
      min_size            = 1
      max_size            = 1
      vpc_zone_identifier = aws_subnet.this[*].id

      launch_template = {
        image_id               = "ami-0123456789abcdef0"
        instance_type          = "t4g.nano"
        vpc_security_group_ids = [aws_security_group.this.id]
        iam_instance_profile   = aws_iam_instance_profile.this.name
        role                   = { create = false }
      }
    }

    # Has the module's role, and refers to everything.
    makes = {
      min_size            = 1
      max_size            = 1
      vpc_zone_identifier = aws_subnet.this[*].id

      launch_template = {
        image_id               = "ami-0123456789abcdef0"
        instance_type          = "t4g.nano"
        vpc_security_group_ids = [aws_security_group.this.id]
        root_block_device      = { kms_key_id = aws_kms_key.this.arn }

        role = {
          policy_arns = [aws_iam_policy.this.arn]
          policies = {
            read-queue = jsonencode({
              Version   = "2012-10-17"
              Statement = [{ Sid = "ReadQueue", Effect = "Allow", Action = "sqs:ReceiveMessage", Resource = aws_sqs_queue.this.arn }]
            })
          }
          policy_statements = {
            SendBack = { actions = ["sqs:SendMessage"], resources = [aws_sqs_queue.this.arn] }
          }
        }
      }
    }
  }
}

output "caller_policy_names" {
  description = "The names of the policies that the caller's role was given."
  value       = keys(aws_iam_role_policy.caller)
}

output "launch_templates" {
  description = "The module's launch_templates output."
  value       = module.autoscaling_group.launch_templates
}

output "role_names" {
  description = "The module's role_names output."
  value       = module.autoscaling_group.role_names
}
