#!/usr/bin/env bash
# Stop running, EBS-backed EC2 instances in us-east-1.
# Usage: ./stop-all-ec2-us-east-1.sh [--preview]
set -euo pipefail

REGION="us-east-1"
PROFILE="labaws"
export AWS_PAGER=""

if [[ $# -gt 1 || ( $# -eq 1 && ${1:-} != "--preview" ) ]]; then
    echo "Usage: $0 [--preview]" >&2
    exit 2
fi

for cmd in aws jq; do
    command -v "$cmd" >/dev/null || { echo "Missing command: $cmd" >&2; exit 1; }
done

aws_cli=(aws --profile "$PROFILE" --region "$REGION" --no-cli-pager)

# Check authentication and display the account before any changes.
account=$("${aws_cli[@]}" sts get-caller-identity --query Account --output text)
printf 'AWS account: %s\nProfile: %s\nRegion: %s\n\n' "$account" "$PROFILE" "$REGION"

# Take one snapshot of all running instances (AWS CLI auto-paginates).
instances=$("${aws_cli[@]}" ec2 describe-instances \
    --filters "Name=instance-state-name,Values=running" \
    --query 'Reservations[].Instances[]' --output json)

if [[ $(jq 'length' <<< "$instances") -eq 0 ]]; then
    echo "No running EC2 instances found."
    exit 0
fi

echo "Running instances (ID | Name | Type | Root device | Auto Scaling group):"
jq -r '.[] | [
    .InstanceId,
    ((.Tags // []) | map(select(.Key == "Name") | .Value) | first // "(unnamed)"),
    .InstanceType,
    .RootDeviceType,
    ((.Tags // []) | map(select(.Key == "aws:autoscaling:groupName") | .Value) | first // "-")
] | @tsv' <<< "$instances"

# Instance-store root volumes cannot be stopped through the EC2 API.
mapfile -t ids < <(jq -r '.[] | select(.RootDeviceType == "ebs") | .InstanceId' <<< "$instances")
skipped=$(jq -r '.[] | select(.RootDeviceType != "ebs") | .InstanceId' <<< "$instances")
if [[ -n "$skipped" ]]; then
    printf '\nCannot stop these non-EBS-backed instances:\n%s\n' "$skipped"
fi

echo
echo "Warning: Auto Scaling or other managed services may replace stopped instances."
echo "EBS storage and other resources may continue to incur charges."

if [[ ${1:-} == "--preview" ]]; then
    echo "Preview only: no instances were stopped."
    exit 0
fi

if (( ${#ids[@]} == 0 )); then
    echo "No stoppable running instances found."
    exit 1
fi

read -r -p "Stop ${#ids[@]} EC2 instance(s) in $REGION? Type STOP to confirm: " answer || exit 1
if [[ "$answer" != "STOP" ]]; then
    echo "Cancelled. No changes made."
    exit 0
fi

failed=0
requested=()
for id in "${ids[@]}"; do
    echo "Stopping $id..."
    if "${aws_cli[@]}" ec2 stop-instances --instance-ids "$id" --output table; then
        requested+=("$id")
    else
        echo "Stop request failed for $id." >&2
        failed=1
    fi
done

if (( ${#requested[@]} > 0 )); then
    echo "Waiting for requested instances to reach stopped state..."
    if "${aws_cli[@]}" ec2 wait instance-stopped --instance-ids "${requested[@]}"; then
        echo "All successfully requested instances are now stopped."
    else
        echo "Could not confirm all instances stopped. Check the EC2 console." >&2
        failed=1
    fi
fi

if [[ -n "$skipped" ]]; then failed=1; fi
exit "$failed"
