policytest {
  targets = ["autoscaling_group.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "aws_launch_template" "module_defaults" {
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "metadata_service_off" {
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "disabled", http_tokens = null }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "imdsv1_allowed" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "optional" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "http_tokens_left_out" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = null }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "no_metadata_options" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = []
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "two_encrypted_volumes" {
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }, { ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "instance_store_volume" {
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }, { ebs = [] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "volume_not_encrypted" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "false" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "second_volume_not_encrypted" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }, { ebs = [{ encrypted = "false" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "encryption_left_out" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = null }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "no_block_device_mappings" {
  expect_failure = true
  attrs = {
    block_device_mappings = []
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "false" }]
  }
}

resource "aws_launch_template" "two_network_interfaces" {
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = null }, { associate_public_ip_address = null }]
  }
}

resource "aws_launch_template" "public_address" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = "true" }]
  }
}

resource "aws_launch_template" "public_address_left_out" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = [{ associate_public_ip_address = null }]
  }
}

resource "aws_launch_template" "no_network_interfaces" {
  expect_failure = true
  attrs = {
    block_device_mappings = [{ ebs = [{ encrypted = "true" }] }]
    metadata_options      = [{ http_endpoint = "enabled", http_tokens = "required" }]
    network_interfaces    = []
  }
}

# What the module builds when two subnets are given.
resource "aws_autoscaling_group" "module_defaults" {
  attrs = {
    vpc_zone_identifier = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
  }
}

resource "aws_autoscaling_group" "one_subnet" {
  expect_failure = true
  attrs = {
    vpc_zone_identifier = ["subnet-0123456789abcdef0"]
  }
}

resource "aws_autoscaling_group" "no_subnets" {
  expect_failure = true
  attrs = {
    vpc_zone_identifier = []
  }
}

resource "aws_autoscaling_group" "subnets_left_out" {
  expect_failure = true
  attrs = {
    vpc_zone_identifier = null
  }
}
