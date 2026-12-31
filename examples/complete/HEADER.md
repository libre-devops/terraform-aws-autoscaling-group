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

**Billed while it exists:** each instance is charged
[by the second](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-lifecycle.html), with a
minimum of a minute, and [its two volumes](https://aws.amazon.com/ebs/pricing/) as well. The
NAT gateway is charged for [each hour it exists and each gigabyte it processes](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html),
and its public address by the hour. The scaling policy has
[CloudWatch alarms](https://aws.amazon.com/cloudwatch/pricing/), which are charged too.

One to three web servers in private subnets, which follow their average CPU. Nothing can come in to them. The
environment comes from the Terraform workspace (`terraform.workspace`), not a variable. Run it with
`just e2e complete`, which applies the stack then always destroys it.

| Part | What it is for |
|------|----------------|
| Private subnets and NAT gateway | Two zones for the instances, and a way out with no way in. |
| Role and instance profile | `AmazonSSMManagedInstanceCore`, which lets Systems Manager manage the instances. |
| User data | Mounts the second volume on `/data`, then installs nginx and starts it. |
| Scaling policy | Keeps the average CPU near 50 percent, with one to three instances. |
| Schedule | One instance again at 20:00 in London. The policy can still add more. |
| Lifecycle hook | Gives a new instance a minute for its user data before it counts as in service. |

A few minutes after the apply, with the
[Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)
on your computer, the first web server answers on http://localhost:8080 while this runs:

```bash
instance_id=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$(terraform output -json names | jq -r '.[]')" \
  --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)

aws ssm start-session --target "$instance_id" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["80"],"localPortNumber":["8080"]}'
```

To see an instance refresh, change `user_data` and apply again. The apply ends before the refresh does.

The image is the one [the public parameter](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html) names today. A
newer image starts an instance refresh at the next apply: put an image id in `image_id` to stay on one.

The plan warns that the VPC has no flow log, which a test VPC can do without.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
