#!/usr/bin/env bash
# Live proof that Session Manager reaches the instances of the easy and the complete example's groups
# through no port that is open for it, and that connect_policy_json lets its holder onto the instances of
# the groups it names and no others. The self-test runs it once the examples are applied, signed in as the
# identity that applied them. It needs terraform, aws, jq and session-manager-plugin.
#
#   session_live.sh <the easy example's directory> <the complete one's>
#
# As the identity that applied the examples, for an instance of each group:
#
#   1. it is online in Systems Manager;
#   2. it has no public address, and one security group. That has no rule in, or in the complete example
#      the one from the load balancer's group, and lets HTTPS out to the VPC endpoints and nothing else;
#   3. it runs with the role that the module made, which has the policies it should and no others;
#   4. the load balancer of the complete example finds it healthy.
#
# As the complete example's operator role, which holds connect_policy_json and nothing else:
#
#   5. the command in session_commands opens a shell on an instance of the complete example's group, where
#      the web server has the parameter that role.policies lets the instances read;
#   6. it is refused a session on the easy example's instance, whose group the policy does not name;
#   7. it is refused port forwarding and Run Command on the instance of the group that it does name.
#
# Exit: 0 when all of it holds, 1 when something does not. No account id, identity or credential is
# printed. It leaves nothing behind.
set -euo pipefail

easy="$(cd "${1:?Give the directory of the easy example.}" && pwd)"
complete="$(cd "${2:?Give the directory of the complete example.}" && pwd)"

for tool in aws jq session-manager-plugin terraform timeout; do
  command -v "$tool" >/dev/null || {
    echo "$tool is not installed." >&2
    exit 1
  }
done

: "${AWS_REGION:?Set AWS_REGION to the Region of the examples.}"
export AWS_PAGER=""

# How often, and how many seconds apart, it asks again for what takes a moment to be true everywhere. An
# instance has longer: an agent that found no way out when it started tries again after five minutes.
tries="${PROOF_TRIES:-24}"
pause="${PROOF_PAUSE:-5}"
online_tries="${PROOF_ONLINE_TRIES:-60}"
online_pause="${PROOF_ONLINE_PAUSE:-15}"

failed=0
redact() { sed -E 's/[0-9]{12}/<account id>/g; s/([Ss]ession[Ii]d:? )[^[:space:]]+/\1<session>/g' | tr '\r\n' '  ' | cut -c1-400; }
proved() { printf 'PROVED: %s\n' "$*"; }
wrong() {
  printf 'WRONG:  %s\n' "$*" >&2
  failed=$((failed + 1))
}

# The session of the operator role, once become has assumed it.
operator_key=""
operator_secret=""
operator_token=""
as_operator() {
  AWS_ACCESS_KEY_ID="$operator_key" AWS_SECRET_ACCESS_KEY="$operator_secret" AWS_SESSION_TOKEN="$operator_token" "$@"
}

# become <role>: assumes it, and keeps the session for as_operator.
become() {
  local account partition session=""
  account="$(aws sts get-caller-identity --query Account --output text)"
  partition="$(aws sts get-caller-identity --query Arn --output text | cut -d: -f2)"
  for _ in $(seq "$tries"); do
    if session="$(aws sts assume-role --role-arn "arn:${partition}:iam::${account}:role/$1" \
      --role-session-name connect-policy-proof --duration-seconds 900 --query Credentials --output json 2>/dev/null)"; then
      operator_key="$(jq -r .AccessKeyId <<<"$session")"
      operator_secret="$(jq -r .SecretAccessKey <<<"$session")"
      operator_token="$(jq -r .SessionToken <<<"$session")"
      if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
        printf '::add-mask::%s\n' "$operator_key" "$operator_secret" "$operator_token"
      fi
      return 0
    fi
    sleep "$pause"
  done
  wrong "Could not assume the role $1."
  return 1
}

# instance_of <group>: the id of an instance of it that is in service.
instance_of() {
  local id=""
  for _ in $(seq "$online_tries"); do
    # The backticks are JMESPath's, not the shell's.
    # shellcheck disable=SC2016
    id="$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$1" \
      --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`]|[0].InstanceId' --output text 2>/dev/null || true)"
    if [[ "$id" == i-* ]]; then
      printf '%s\n' "$id"
      return 0
    fi
    sleep "$online_pause"
  done
}

# expect_online <example> <instance id>
expect_online() {
  local status=""
  for _ in $(seq "$online_tries"); do
    status="$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$2" \
      --query 'InstanceInformationList[0].PingStatus' --output text 2>&1 || true)"
    if [[ "$status" == Online ]]; then
      proved "$1: the instance is online in Systems Manager."
      return 0
    fi
    sleep "$online_pause"
  done
  wrong "$1: the instance should be online in Systems Manager, and is $(redact <<<"$status")"
}

# expect_closed <example> <instance id> <security group id> <how many rules in it should have>
expect_closed() {
  local instance rules
  instance="$(aws ec2 describe-instances --instance-ids "$2" --query 'Reservations[0].Instances[0]' --output json)"
  if jq -e --arg id "$3" '(.PublicIpAddress // "") == "" and [.SecurityGroups[].GroupId] == [$id]' <<<"$instance" >/dev/null; then
    proved "$1: the instance has no public address, and its own security group and no other."
  else
    wrong "$1: the instance should have no public address and the one security group, and has $(jq -c '{PublicIpAddress, SecurityGroups}' <<<"$instance")."
  fi

  # A rule that names a group has no range of addresses.
  rules="$(aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$3" --output json)"
  if jq -e --argjson in "$4" '.SecurityGroupRules
      | ([.[] | select(.IsEgress | not)] | length) == $in
      and ([.[] | select(.IsEgress)] | map(.FromPort) == [443])
      and all(.[]; .CidrIpv4 == null and .CidrIpv6 == null and .ReferencedGroupInfo != null)' <<<"$rules" >/dev/null; then
    proved "$1: its security group has $4 in and 1 out, for HTTPS, and every rule names another group."
  else
    wrong "$1: its security group has other rules: $(jq -c '[.SecurityGroupRules[] | {IsEgress, FromPort, CidrIpv4, CidrIpv6, PrefixListId, ReferencedGroupInfo}]' <<<"$rules" | redact)"
  fi
}

# expect_role <example> <instance id> <role> <the inline policies, sorted, with commas between them>
expect_role() {
  local profile role inline attached
  profile="$(aws ec2 describe-instances --instance-ids "$2" \
    --query 'Reservations[0].Instances[0].IamInstanceProfile.Arn' --output text)"
  role="$(aws iam get-instance-profile --instance-profile-name "${profile##*/}" \
    --query 'InstanceProfile.Roles[].RoleName' --output text 2>&1 || true)"
  inline="$(aws iam list-role-policies --role-name "$3" --query 'PolicyNames' --output json | jq -r 'sort | join(",")')"
  attached="$(aws iam list-attached-role-policies --role-name "$3" --query 'AttachedPolicies[].PolicyName' --output json | jq -r 'sort | join(",")')"
  if [[ "$role" == "$3" && "$inline" == "$4" && -z "$attached" ]]; then
    proved "$1: the instance runs with the role that the module made, which has the policies $4 and nothing attached."
  else
    wrong "$1: the instance should run with the role $3 and the policies $4. It runs with $(redact <<<"$role") and that role has ${inline:-none}, with ${attached:-nothing} attached."
  fi
}

# expect_healthy <target group ARN> <instance id>
expect_healthy() {
  local state=""
  for _ in $(seq "$online_tries"); do
    state="$(aws elbv2 describe-target-health --target-group-arn "$1" --targets "Id=$2" \
      --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text 2>&1 || true)"
    if [[ "$state" == healthy ]]; then
      proved "complete: the load balancer finds the instance healthy."
      return 0
    fi
    sleep "$online_pause"
  done
  wrong "complete: the load balancer should find the instance healthy, and finds it $(redact <<<"$state")"
}

# in_shell <the command that opens a session> <command>: types the command into the shell that the first
# one opens, as the operator, and prints what came back. The input stays open until the answer had time to
# arrive.
in_shell() {
  {
    sleep 10
    printf '%s\n' "$2"
    sleep 15
    printf 'exit\n'
    sleep 5
  } | as_operator timeout 60 bash -c "$1" 2>&1 || true
}

# expect_in_shell <what is proved> <text to look for, which is not in the command> <the command that opens a session> <command>
expect_in_shell() {
  local said=""
  for _ in 1 2 3 4; do
    said="$(in_shell "$3" "$4")"
    if [[ "$said" == *"$2"* ]]; then
      proved "$1."
      return 0
    fi
    sleep "$pause"
  done
  wrong "$1: got $(redact <<<"$said")"
}

# expect_refused <what is proved> <command, run as the operator>
expect_refused() {
  local claim="$1" said="" session=""
  shift
  said="$(as_operator timeout 30 "$@" </dev/null 2>&1 || true)"
  if [[ "$said" == *AccessDenied* ]]; then
    proved "$claim."
    return 0
  fi
  wrong "$claim: got $(redact <<<"$said")"
  # A session that started after all is ended.
  session="$(sed -n 's/.*SessionId: *\([^ ]*\).*/\1/p' <<<"$said" | head -n 1)"
  [[ -z "$session" ]] || aws ssm terminate-session --session-id "$session" >/dev/null 2>&1 || true
}

# output <example's directory> <output>: the value, or the one value of a map.
output() { terraform -chdir="$1" output -json "$2" | jq -r 'if type == "object" then .[] else . end'; }

easy_name="$(output "$easy" names)"
easy_role="$(output "$easy" role_names)"
easy_group="$(output "$easy" security_group_id)"
complete_name="$(output "$complete" names)"
complete_role="$(output "$complete" role_names)"
complete_group="$(output "$complete" security_group_id)"
operator="$(output "$complete" operator_role_name)"
parameter="$(output "$complete" parameter_name)"
session_command="$(output "$complete" session_commands)"
target_group="$(output "$complete" target_group_arn)"
for value in "$easy_name" "$easy_role" "$easy_group" "$complete_name" "$complete_role" "$complete_group" \
  "$operator" "$parameter" "$session_command" "$target_group"; do
  [[ -n "$value" && "$value" != null ]] || {
    echo "The examples' outputs do not name everything that this proof looks at." >&2
    exit 1
  }
done

easy_id="$(instance_of "$easy_name")"
complete_id="$(instance_of "$complete_name")"
[[ -n "$easy_id" && -n "$complete_id" ]] || {
  echo "A group of the examples has no instance in service." >&2
  exit 1
}

# --- As the identity that applied the examples ---------------------------------------------------------

expect_online "easy" "$easy_id"
expect_closed "easy" "$easy_id" "$easy_group" 0
expect_role "easy" "$easy_id" "$easy_role" "session-manager"

expect_online "complete" "$complete_id"
expect_closed "complete" "$complete_id" "$complete_group" 1
expect_role "complete" "$complete_id" "$complete_role" "read-settings,session-manager"
expect_healthy "$target_group" "$complete_id"

setting="$(aws ssm get-parameter --name "$parameter" --query Parameter.Value --output text)"

# --- As the operator role --------------------------------------------------------------------------------

# What is refused is asked only after the same role got a shell, so a refusal is not a policy that has yet
# to arrive.
if become "$operator"; then
  # The shell works the answer out, so the command that the terminal echoes is not taken for it.
  # shellcheck disable=SC2016
  expect_in_shell "operator: the command in session_commands opens a shell on an instance of the complete example's group" "proof-42" \
    "$session_command" 'echo "proof-$((6 * 7))"'
  expect_in_shell "operator: in that shell the web server answers with the parameter that the instance's role reads" "$setting" \
    "$session_command" "curl --silent --max-time 10 http://localhost:8080/"
  expect_refused "operator: a session on the instance of the easy example's group is refused" \
    aws ssm start-session --target "$easy_id"
  expect_refused "operator: port forwarding on the instance of the complete example's group is refused" \
    aws ssm start-session --target "$complete_id" --document-name AWS-StartPortForwardingSession \
    --parameters '{"portNumber": ["22"], "localPortNumber": ["10022"]}'
  expect_refused "operator: Run Command on the instance of the complete example's group is refused" \
    aws ssm send-command --instance-ids "$complete_id" --document-name AWS-RunShellScript --parameters 'commands=["true"]'
fi

if [[ "$failed" -gt 0 ]]; then
  echo "$failed of the checks did not hold." >&2
  exit 1
fi
echo "All of it holds."
