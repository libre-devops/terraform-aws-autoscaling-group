terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # network_interfaces.ena_queue_count of a launch template came in 6.57.1, and so did the
    # reservations-then-balanced distribution of a group's instances over its zones.
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.57.1, < 7.0.0"
    }
  }
}
