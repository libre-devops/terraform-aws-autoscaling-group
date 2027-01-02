# Plan-time tests for what the module makes for the instances of a group (their role and instance profile)
# and for the policy of whoever opens a session on them. The aws provider is mocked, so no credentials and
# no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_data "aws_ami" {
    defaults = {
      root_device_name = "/dev/xvda"
    }
  }

  mock_resource "aws_autoscaling_group" {
    override_during = plan
    defaults = {
      arn    = "arn:aws:autoscaling:eu-west-2:111122223333:autoScalingGroup:01234567-89ab-cdef-0123-456789abcdef:autoScalingGroupName/asg-ldo-euw2-tst-001"
      region = "eu-west-2"
    }
  }

  mock_resource "aws_iam_role" {
    override_during = plan
    defaults = {
      arn = "arn:aws:iam::111122223333:role/made"
      id  = "made"
    }
  }

  mock_resource "aws_launch_template" {
    override_during = plan
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 7
    }
  }
}

# The same answers, given after apply as AWS does.
mock_provider "aws" {
  alias = "applies"

  mock_data "aws_ami" {
    defaults = {
      root_device_name = "/dev/xvda"
    }
  }

  mock_resource "aws_autoscaling_group" {
    defaults = {
      arn    = "arn:aws:autoscaling:eu-west-2:111122223333:autoScalingGroup:01234567-89ab-cdef-0123-456789abcdef:autoScalingGroupName/asg-ldo-euw2-tst-001"
      region = "eu-west-2"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111122223333:role/made"
      id  = "made"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 7
    }
  }

  mock_resource "aws_iam_instance_profile" {
    defaults = {
      name = "profile-ldo-tst-made"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111122223333:policy/policy-ldo-tst-made"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"
    }
  }

  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0aaaaaaaaaaaaaaaa"
    }
  }

  mock_resource "aws_sqs_queue" {
    defaults = {
      arn = "arn:aws:sqs:eu-west-2:111122223333:sqs-ldo-euw2-tst-work"
    }
  }

  mock_resource "aws_subnet" {
    defaults = {
      id = "subnet-0123456789abcdef0"
    }
  }
}

variables {
  autoscaling_groups = {
    "asg-ldo-euw2-tst-001" = {
      min_size            = 1
      max_size            = 3
      vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

      launch_template = {
        image_id               = "ami-0123456789abcdef0"
        instance_type          = "t4g.nano"
        vpc_security_group_ids = ["sg-0123456789abcdef0"]
      }
    }
  }
}

run "makes_the_role_and_the_instance_profile" {
  command = plan

  assert {
    condition     = aws_iam_role.this["asg-ldo-euw2-tst-001"].name == "asg-ldo-euw2-tst-001" && aws_iam_role.this["asg-ldo-euw2-tst-001"].path == "/" && aws_iam_role.this["asg-ldo-euw2-tst-001"].max_session_duration == 3600 && aws_iam_role.this["asg-ldo-euw2-tst-001"].force_detach_policies && aws_iam_role.this["asg-ldo-euw2-tst-001"].permissions_boundary == null
    error_message = "The module should make a role named after the group."
  }

  assert {
    condition     = jsondecode(aws_iam_role.this["asg-ldo-euw2-tst-001"].assume_role_policy) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"EC2\",\"Effect\":\"Allow\",\"Action\":[\"sts:AssumeRole\"],\"Principal\":{\"Service\":[\"ec2.amazonaws.com\"]}}]}") && output.assume_role_policy_json == aws_iam_role.this["asg-ldo-euw2-tst-001"].assume_role_policy
    error_message = "Only EC2 should be able to assume the role."
  }

  assert {
    condition     = keys(aws_iam_role_policy.this) == ["asg-ldo-euw2-tst-001/session-manager"] && length(aws_iam_role_policy_attachment.this) == 0 && jsondecode(aws_iam_role_policy.this["asg-ldo-euw2-tst-001/session-manager"].policy) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"SessionManager\",\"Effect\":\"Allow\",\"Action\":[\"ssm:UpdateInstanceInformation\",\"ssmmessages:CreateControlChannel\",\"ssmmessages:CreateDataChannel\",\"ssmmessages:OpenControlChannel\",\"ssmmessages:OpenDataChannel\"],\"Resource\":[\"*\"]}]}")
    error_message = "The role should hold the five actions of Session Manager and nothing else."
  }

  assert {
    condition     = output.session_manager_policy_json == aws_iam_role_policy.this["asg-ldo-euw2-tst-001/session-manager"].policy
    error_message = "The policy for a role that is brought should be the one that the module attaches."
  }

  assert {
    condition     = aws_iam_instance_profile.this["asg-ldo-euw2-tst-001"].name == "asg-ldo-euw2-tst-001" && aws_iam_instance_profile.this["asg-ldo-euw2-tst-001"].role == "asg-ldo-euw2-tst-001" && aws_iam_instance_profile.this["asg-ldo-euw2-tst-001"].path == "/" && aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].name == "asg-ldo-euw2-tst-001"
    error_message = "The launch template should have an instance profile that holds the role."
  }

  assert {
    condition     = output.role_names == { "asg-ldo-euw2-tst-001" = "asg-ldo-euw2-tst-001" } && output.role_arns == { "asg-ldo-euw2-tst-001" = "arn:aws:iam::111122223333:role/made" } && output.instance_profile_names == { "asg-ldo-euw2-tst-001" = "asg-ldo-euw2-tst-001" }
    error_message = "What was made should be in the outputs, keyed by group."
  }
}

run "who_may_open_a_session" {
  command = plan

  assert {
    condition     = output.session_commands == { "asg-ldo-euw2-tst-001" = "aws ssm start-session --region eu-west-2 --target $(aws autoscaling describe-auto-scaling-groups --region eu-west-2 --auto-scaling-group-names 'asg-ldo-euw2-tst-001' --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`]|[0].InstanceId' --output text)" }
    error_message = "There should be a command that opens a session on an instance that is in service."
  }

  assert {
    condition     = jsondecode(output.connect_policy_json) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"FindInstances\",\"Effect\":\"Allow\",\"Action\":[\"autoscaling:DescribeAutoScalingGroups\"],\"Resource\":[\"*\"]},{\"Sid\":\"ReachInstances\",\"Effect\":\"Allow\",\"Action\":[\"ssm:GetConnectionStatus\",\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ec2:eu-west-2:111122223333:instance/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:autoscaling:groupName\":[\"asg-ldo-euw2-tst-001\"]}}},{\"Sid\":\"OpenShell\",\"Effect\":\"Allow\",\"Action\":[\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:document/SSM-SessionManagerRunShell\"]},{\"Sid\":\"UseOwnSessions\",\"Effect\":\"Allow\",\"Action\":[\"ssm:ResumeSession\",\"ssm:TerminateSession\",\"ssmmessages:OpenDataChannel\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:session/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:ssmmessages:session-id\":\"$${aws:userid}\"}}}]}") && output.connect_policy_json_by_group == { "asg-ldo-euw2-tst-001" = output.connect_policy_json }
    error_message = "The policy should allow a shell on the instances of this group and the holder's own sessions, and nothing else."
  }
}

run "who_may_open_a_session_on_which" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
        }
      }
      "asg-ldo-euw2-tst-002" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
        }
      }
    }
  }

  assert {
    condition     = jsondecode(output.connect_policy_json) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"FindInstances\",\"Effect\":\"Allow\",\"Action\":[\"autoscaling:DescribeAutoScalingGroups\"],\"Resource\":[\"*\"]},{\"Sid\":\"ReachInstances\",\"Effect\":\"Allow\",\"Action\":[\"ssm:GetConnectionStatus\",\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ec2:eu-west-2:111122223333:instance/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:autoscaling:groupName\":[\"asg-ldo-euw2-tst-001\",\"asg-ldo-euw2-tst-002\"]}}},{\"Sid\":\"OpenShell\",\"Effect\":\"Allow\",\"Action\":[\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:document/SSM-SessionManagerRunShell\"]},{\"Sid\":\"UseOwnSessions\",\"Effect\":\"Allow\",\"Action\":[\"ssm:ResumeSession\",\"ssm:TerminateSession\",\"ssmmessages:OpenDataChannel\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:session/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:ssmmessages:session-id\":\"$${aws:userid}\"}}}]}")
    error_message = "One policy should be for every group, each resource named once."
  }

  assert {
    condition     = jsondecode(output.connect_policy_json_by_group["asg-ldo-euw2-tst-001"]) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"FindInstances\",\"Effect\":\"Allow\",\"Action\":[\"autoscaling:DescribeAutoScalingGroups\"],\"Resource\":[\"*\"]},{\"Sid\":\"ReachInstances\",\"Effect\":\"Allow\",\"Action\":[\"ssm:GetConnectionStatus\",\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ec2:eu-west-2:111122223333:instance/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:autoscaling:groupName\":[\"asg-ldo-euw2-tst-001\"]}}},{\"Sid\":\"OpenShell\",\"Effect\":\"Allow\",\"Action\":[\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:document/SSM-SessionManagerRunShell\"]},{\"Sid\":\"UseOwnSessions\",\"Effect\":\"Allow\",\"Action\":[\"ssm:ResumeSession\",\"ssm:TerminateSession\",\"ssmmessages:OpenDataChannel\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:session/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:ssmmessages:session-id\":\"$${aws:userid}\"}}}]}") && jsondecode(output.connect_policy_json_by_group["asg-ldo-euw2-tst-002"]) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"FindInstances\",\"Effect\":\"Allow\",\"Action\":[\"autoscaling:DescribeAutoScalingGroups\"],\"Resource\":[\"*\"]},{\"Sid\":\"ReachInstances\",\"Effect\":\"Allow\",\"Action\":[\"ssm:GetConnectionStatus\",\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ec2:eu-west-2:111122223333:instance/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:autoscaling:groupName\":[\"asg-ldo-euw2-tst-002\"]}}},{\"Sid\":\"OpenShell\",\"Effect\":\"Allow\",\"Action\":[\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:document/SSM-SessionManagerRunShell\"]},{\"Sid\":\"UseOwnSessions\",\"Effect\":\"Allow\",\"Action\":[\"ssm:ResumeSession\",\"ssm:TerminateSession\",\"ssmmessages:OpenDataChannel\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:session/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:ssmmessages:session-id\":\"$${aws:userid}\"}}}]}")
    error_message = "The policy of one group should not name the other."
  }
}

run "no_groups_no_policy" {
  command = plan

  variables {
    autoscaling_groups = {
    }
  }

  expect_failures = [check.has_autoscaling_groups]

  assert {
    condition     = output.connect_policy_json == null && length(output.connect_policy_json_by_group) == 0 && length(output.session_commands) == 0
    error_message = "Without groups there should be nothing to open a session on."
  }
}

# What is brought

run "brings_an_instance_profile" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false }
        }
      }
    }
  }

  assert {
    condition     = length(aws_iam_role.this) == 0 && length(aws_iam_role_policy.this) == 0 && length(aws_iam_instance_profile.this) == 0
    error_message = "No role should be made for a template that brings its own instance profile."
  }

  assert {
    condition     = aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].name == "role-ldo-tst-web" && output.instance_profile_names == { "asg-ldo-euw2-tst-001" = "role-ldo-tst-web" } && length(output.role_arns) == 0 && length(output.role_names) == 0
    error_message = "The template and the outputs should have the profile that was brought."
  }
}

run "brings_no_instance_profile" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { create = false }
        }
      }
    }
  }

  expect_failures = [check.instances_have_profiles]

  assert {
    condition     = length(aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile) == 0 && output.instance_profile_names["asg-ldo-euw2-tst-001"] == null
    error_message = "A template should be able to do without a profile, with a warning."
  }
}

run "a_template_made_elsewhere" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size                = 1
        max_size                = 3
        vpc_zone_identifier     = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        launch_template_id      = "lt-0fedcba9876543210"
        launch_template_version = "3"
      }
    }
  }

  assert {
    condition     = length(aws_iam_role.this) == 0 && length(output.instance_profile_names) == 0 && jsondecode(output.connect_policy_json) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"FindInstances\",\"Effect\":\"Allow\",\"Action\":[\"autoscaling:DescribeAutoScalingGroups\"],\"Resource\":[\"*\"]},{\"Sid\":\"ReachInstances\",\"Effect\":\"Allow\",\"Action\":[\"ssm:GetConnectionStatus\",\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ec2:eu-west-2:111122223333:instance/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:autoscaling:groupName\":[\"asg-ldo-euw2-tst-001\"]}}},{\"Sid\":\"OpenShell\",\"Effect\":\"Allow\",\"Action\":[\"ssm:StartSession\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:document/SSM-SessionManagerRunShell\"]},{\"Sid\":\"UseOwnSessions\",\"Effect\":\"Allow\",\"Action\":[\"ssm:ResumeSession\",\"ssm:TerminateSession\",\"ssmmessages:OpenDataChannel\"],\"Resource\":[\"arn:aws:ssm:eu-west-2:111122223333:session/*\"],\"Condition\":{\"StringEquals\":{\"ssm:resourceTag/aws:ssmmessages:session-id\":\"$${aws:userid}\"}}}]}")
    error_message = "A template made elsewhere has its own profile, and its group should have a policy for sessions all the same."
  }
}

# A call written for 6.0.1 meets these until it has the lines that the README gives for the upgrade.
run "refuses_an_instance_profile_beside_a_made_role" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_group_name_that_is_no_role_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo(web)" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

# Every value that can be brought comes from a resource of the same run, so none is known at plan.
run "takes_references_from_the_same_run" {
  command = apply

  providers = { aws = aws.applies }

  module {
    source = "./tests/by_reference"
  }

  assert {
    condition     = output.launch_templates["brings"].iam_instance_profile[0].name == "profile-ldo-tst-made" && output.launch_templates["brings"].network_interfaces[0].security_groups == toset(["sg-0aaaaaaaaaaaaaaaa"]) && keys(output.role_names) == ["makes"]
    error_message = "A group should be able to bring an instance profile and a security group made in the same run."
  }

  assert {
    condition     = output.caller_policy_names == ["brings", "makes"]
    error_message = "A caller should be able to attach a policy for each group in the same run."
  }
}

# The role

run "role_settings" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role = {
            name                  = "role-ldo-tst-web"
            path                  = "/service/web/"
            description           = "Runs the web server."
            permissions_boundary  = "arn:aws:iam::111122223333:policy/boundary"
            max_session_duration  = 7200
            force_detach_policies = false
            policy_arns           = ["arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"]
            tags                  = { Team = "web" }
            policies = {
              read-settings = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "ssm:GetParameter", Resource = "arn:aws:ssm:eu-west-2:111122223333:parameter/web" }] })
            }
            policy_statements = {
              ReadObjects = {
                actions   = ["s3:GetObject"]
                resources = ["arn:aws:s3:::s3-ldo-tst/*"]
                conditions = [
                  { test = "StringEquals", variable = "s3:ResourceAccount", values = ["111122223333"] },
                  { test = "StringEquals", variable = "aws:PrincipalTag/Team", values = ["web"] },
                ]
              }
              NoUploads = { effect = "Deny", actions = ["s3:PutObject"], not_resources = ["arn:aws:s3:::s3-ldo-tst/out/*"] }
            }
          }
        }
      }
    }
  }

  assert {
    condition     = aws_iam_role.this["asg-ldo-euw2-tst-001"].name == "role-ldo-tst-web" && aws_iam_role.this["asg-ldo-euw2-tst-001"].path == "/service/web/" && aws_iam_role.this["asg-ldo-euw2-tst-001"].description == "Runs the web server." && aws_iam_role.this["asg-ldo-euw2-tst-001"].permissions_boundary == "arn:aws:iam::111122223333:policy/boundary" && aws_iam_role.this["asg-ldo-euw2-tst-001"].max_session_duration == 7200 && !aws_iam_role.this["asg-ldo-euw2-tst-001"].force_detach_policies && aws_iam_role.this["asg-ldo-euw2-tst-001"].tags == tomap({ Team = "web" })
    error_message = "The settings of the role should pass through."
  }

  assert {
    condition     = aws_iam_instance_profile.this["asg-ldo-euw2-tst-001"].name == "role-ldo-tst-web" && aws_iam_instance_profile.this["asg-ldo-euw2-tst-001"].path == "/service/web/" && aws_iam_instance_profile.this["asg-ldo-euw2-tst-001"].tags == tomap({ Team = "web" }) && aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].name == "role-ldo-tst-web"
    error_message = "The instance profile should have the name, the path and the tags of its role."
  }

  assert {
    condition     = keys(aws_iam_role_policy.this) == ["asg-ldo-euw2-tst-001/policy-statements", "asg-ldo-euw2-tst-001/read-settings", "asg-ldo-euw2-tst-001/session-manager"] && aws_iam_role_policy.this["asg-ldo-euw2-tst-001/read-settings"].name == "read-settings" && aws_iam_role_policy_attachment.this["asg-ldo-euw2-tst-001/0"].policy_arn == "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
    error_message = "The role should have the policies that were given beside the module's own."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.this["asg-ldo-euw2-tst-001/policy-statements"].policy) == jsondecode("{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"NoUploads\",\"Effect\":\"Deny\",\"Action\":[\"s3:PutObject\"],\"NotResource\":[\"arn:aws:s3:::s3-ldo-tst/out/*\"]},{\"Sid\":\"ReadObjects\",\"Effect\":\"Allow\",\"Action\":[\"s3:GetObject\"],\"Resource\":[\"arn:aws:s3:::s3-ldo-tst/*\"],\"Condition\":{\"StringEquals\":{\"aws:PrincipalTag/Team\":[\"web\"],\"s3:ResourceAccount\":[\"111122223333\"]}}}]}")
    error_message = "The statements should make one policy, with conditions of the same test in one block."
  }
}

# For an account with Default Host Management Configuration: a role that has nothing, and no warning.
run "session_manager_is_done_for_the_account" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { session_manager = false }
        }
      }
    }
  }

  assert {
    condition     = length(aws_iam_role_policy.this) == 0 && aws_launch_template.this["asg-ldo-euw2-tst-001"].iam_instance_profile[0].name == "asg-ldo-euw2-tst-001"
    error_message = "The role should have no policy."
  }
}

run "refuses_policies_for_a_role_that_is_brought" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          iam_instance_profile   = "role-ldo-tst-web"
          role                   = { create = false, policy_arns = ["arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"] }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_role_name_with_a_space" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { name = "web server" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_path_without_a_slash" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { path = "service" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_description_iam_does_not_take" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { description = "Runs the web server ✓" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_session_of_half_an_hour" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { max_session_duration = 1800 }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_policy_name_in_place_of_its_arn" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_arns = ["CloudWatchAgentServerPolicy"] }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_boundary_that_is_not_a_policy" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { permissions_boundary = "arn:aws:iam::111122223333:role/boundary" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_the_same_policy_twice" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_arns = ["arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy", "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"] }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_the_name_of_the_modules_own_policy" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policies = { session-manager = jsonencode({ Version = "2012-10-17", Statement = [] }) } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_policy_that_is_not_json" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policies = { read-settings = "arn:aws:iam::aws:policy/ReadOnlyAccess" } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_sid_with_a_hyphen" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_statements = { read-objects = { actions = ["s3:GetObject"], resources = ["*"] } } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_an_effect_iam_does_not_have" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_statements = { ReadObjects = { effect = "allow", actions = ["s3:GetObject"], resources = ["*"] } } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_statement_without_resources" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_statements = { ReadObjects = { actions = ["s3:GetObject"] } } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_actions_and_not_actions" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_statements = { ReadObjects = { actions = ["s3:GetObject"], not_actions = ["s3:PutObject"], resources = ["*"] } } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_a_condition_without_values" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_statements = { ReadObjects = { actions = ["s3:GetObject"], resources = ["*"], conditions = [{ test = "StringEquals", variable = "s3:ResourceAccount", values = [] }] } } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_the_same_condition_twice" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { policy_statements = { ReadObjects = { actions = ["s3:GetObject"], resources = ["*"], conditions = [{ test = "StringEquals", variable = "s3:ResourceAccount", values = ["111122223333"] }, { test = "StringEquals", variable = "s3:resourceaccount", values = ["444455556666"] }] } } }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}

run "refuses_two_roles_of_the_same_name" {
  command = plan

  variables {
    autoscaling_groups = {
      "asg-ldo-euw2-tst-001" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { name = "role-ldo-tst-web" }
        }
      }
      "asg-ldo-euw2-tst-002" = {
        min_size            = 1
        max_size            = 3
        vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]

        launch_template = {
          image_id               = "ami-0123456789abcdef0"
          instance_type          = "t4g.nano"
          vpc_security_group_ids = ["sg-0123456789abcdef0"]
          role                   = { name = "Role-LDO-tst-web" }
        }
      }
    }
  }

  expect_failures = [var.autoscaling_groups]
}
