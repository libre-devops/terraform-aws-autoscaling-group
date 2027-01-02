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
