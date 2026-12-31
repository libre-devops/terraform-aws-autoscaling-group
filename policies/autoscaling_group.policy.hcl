# The secure defaults of this module's Auto Scaling groups. In an HCP Terraform or Terraform Enterprise policy set they
# check every aws_launch_template and aws_autoscaling_group in a plan, whichever module or resource block it comes from.
policy {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.57.1, < 7.0.0"
    }
  }
}

resource_policy "aws_launch_template" "imdsv2_required" {
  enforcement_level = "advisory"

  enforce {
    # With the endpoint off there is nothing to ask. With no metadata_options the image or the account decides.
    condition     = core::anytrue([for options in attrs.metadata_options : options.http_tokens == "required" || options.http_endpoint == "disabled"])
    error_message = "Set http_tokens to required in metadata_options, so that the metadata service of the instances answers IMDSv2 requests only."
  }
}

# The provider keeps true and false as text in the nested blocks of a launch template.
resource_policy "aws_launch_template" "volumes_encrypted" {
  enforcement_level = "advisory"

  enforce {
    # With no block_device_mappings the image decides. An instance store volume has no ebs block.
    condition     = core::length(attrs.block_device_mappings) > 0 ? core::alltrue([for mapping in attrs.block_device_mappings : core::alltrue([for volume in mapping.ebs : volume.encrypted == "true"])]) : false
    error_message = "Set encrypted to true in the ebs block of every one of block_device_mappings, the root volume too, so that the volumes and their snapshots are encrypted. Ignore this where the account has EBS encryption by default."
  }
}

resource_policy "aws_launch_template" "no_public_address" {
  enforcement_level = "advisory"

  enforce {
    # Left out, the subnet decides. AWS gives no public address to an instance that starts with several interfaces.
    condition     = core::length(attrs.network_interfaces) > 1 ? true : core::anytrue([for interface in attrs.network_interfaces : interface.associate_public_ip_address == "false"])
    error_message = "Set associate_public_ip_address to false in network_interfaces, so that the instances have no public address. Ignore this for instances that are meant to be public, or whose network interface is made elsewhere."
  }
}

resource_policy "aws_autoscaling_group" "more_than_one_subnet" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.vpc_zone_identifier != null ? core::length(attrs.vpc_zone_identifier) > 1 : false
    error_message = "Set vpc_zone_identifier to subnets in two or more Availability Zones, so that the group outlives the loss of one. Ignore this for a group that has availability_zones instead."
  }
}
