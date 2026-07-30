#!/usr/bin/env bash

set -euo pipefail

usage() {
  echo "Usage: $0 [OPTIONS] [targets.csv]"
  echo
  echo "Deploy filtered Amazon CloudWatch Metric Streams to Bronto across multiple AWS accounts and Regions."
  echo
  echo "Options:"
  echo "  -h, --help       Show this help message and exit"
  echo "  --dry-run        Validate the template and create a Change Set without executing it"
  echo
  echo "Arguments:"
  echo "  targets.csv      CSV file containing deployment targets (default: targets.csv)"
}

DRY_RUN=false
targets_file="targets.csv"

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      usage
      exit 0
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [[ -n "${1:-}" ]]; then
        targets_file="$1"
      fi
      shift
      ;;
  esac
done

template_file="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/bronto-cloudwatch-metrics.yaml"

if [[ ! -f "$targets_file" ]]; then
  echo "Targets file not found: $targets_file" >&2
  echo "Copy targets.example.csv to targets.csv and edit it first." >&2
  exit 1
fi

if ! command -v aws >/dev/null 2>&1; then
  echo "AWS CLI v2 is required." >&2
  exit 1
fi

line_number=0
processed_count=0
pids=()
declare -A pid_target_map

while IFS=, read -r profile aws_region stack_name bronto_region secret_name include_linked_accounts filter_mode namespace_1 namespace_2 namespace_3 namespace_4 namespace_5 namespace_6 namespace_7 namespace_8 namespace_9 namespace_10 || [[ -n "${profile:-}" ]]; do
  line_number=$((line_number + 1))

  if [[ "$line_number" -eq 1 && "$profile" == "profile" ]]; then
    continue
  fi

  if [[ -z "$profile" || "$profile" == \#* ]]; then
    continue
  fi

  processed_count=$((processed_count + 1))
  target_label="${profile}/${aws_region}/${stack_name}"

  if [[ -z "$aws_region" || -z "$secret_name" ]]; then
    echo "Line $line_number: aws_region and secret_name are required." >&2
    exit 1
  fi

  case "$bronto_region" in
    eu|us) ;;
    *)
      echo "Line $line_number: bronto_region must be eu or us." >&2
      exit 1
      ;;
  esac

  case "$include_linked_accounts" in
    true|false) ;;
    *)
      echo "Line $line_number: include_linked_accounts must be true or false." >&2
      exit 1
      ;;
  esac

  case "$filter_mode" in
    All) ;;
    Include|Exclude)
      if [[ -z "$namespace_1" ]]; then
        echo "Line $line_number: namespace_1 is required for $filter_mode mode." >&2
        exit 1
      fi
      ;;
    *)
      echo "Line $line_number: filter_mode must be All, Include, or Exclude." >&2
      exit 1
      ;;
  esac

  if [[ ! "$stack_name" =~ ^[a-zA-Z][-a-zA-Z0-9]{0,39}$ ]]; then
    echo "Line $line_number: stack_name must start with a letter and contain 1-40 letters, numbers, or hyphens." >&2
    exit 1
  fi

  namespace_1="${namespace_1:-__NONE__}"
  namespace_2="${namespace_2:-__NONE__}"
  namespace_3="${namespace_3:-__NONE__}"
  namespace_4="${namespace_4:-__NONE__}"
  namespace_5="${namespace_5:-__NONE__}"
  namespace_6="${namespace_6:-__NONE__}"
  namespace_7="${namespace_7:-__NONE__}"
  namespace_8="${namespace_8:-__NONE__}"
  namespace_9="${namespace_9:-__NONE__}"
  namespace_10="${namespace_10:-__NONE__}"

  # Deploy function
  deploy_target() {
    local profile=$1
    local aws_region=$2
    local stack_name=$3
    local bronto_region=$4
    local secret_name=$5
    local include_linked_accounts=$6
    local filter_mode=$7
    local target_label="${profile}/${aws_region}/${stack_name}"
    
    echo "Starting deployment for $target_label..."
    
    # Pre-flight secret check
    if ! aws --profile "$profile" --region "$aws_region" secretsmanager describe-secret --secret-id "$secret_name" >/dev/null 2>&1; then
      echo "Error: Secret '$secret_name' not found in $aws_region for profile $profile." >&2
      return 1
    fi

    local extra_args=""
    if [[ "$DRY_RUN" == "true" ]]; then
      extra_args="--no-execute-changeset"
      echo "Dry-run enabled: Will create a change set without executing it."
    fi

    if aws --profile "$profile" --region "$aws_region" cloudformation deploy \
        --template-file "$template_file" \
        --stack-name "$stack_name" \
        --capabilities CAPABILITY_IAM \
        --no-fail-on-empty-changeset \
        $extra_args \
        --tags Integration=BrontoCloudWatchMetrics ManagedBy=CloudFormation \
        --parameter-overrides \
          "BrontoRegion=$bronto_region" \
          "BrontoApiKeySecretName=$secret_name" \
          "ResourceNamePrefix=$stack_name" \
          "IncludeLinkedAccountsMetrics=$include_linked_accounts" \
          "MetricFilterMode=$filter_mode" \
          "FilterNamespace1=${namespace_1}" \
          "FilterNamespace2=${namespace_2}" \
          "FilterNamespace3=${namespace_3}" \
          "FilterNamespace4=${namespace_4}" \
          "FilterNamespace5=${namespace_5}" \
          "FilterNamespace6=${namespace_6}" \
          "FilterNamespace7=${namespace_7}" \
          "FilterNamespace8=${namespace_8}" \
          "FilterNamespace9=${namespace_9}" \
          "FilterNamespace10=${namespace_10}"; then
      echo "Success: $target_label"
      return 0
    else
      echo "Failed: $target_label (deployment failed)" >&2
      return 1
    fi
  }

  deploy_target "$profile" "$aws_region" "$stack_name" "$bronto_region" "$secret_name" "$include_linked_accounts" "$filter_mode" &
  pid=$!
  pids+=($pid)
  pid_target_map[$pid]="$target_label"

done < <(tr -d '\r' < "$targets_file")

if [[ "$processed_count" -eq 0 ]]; then
  echo "No deployment targets were found in $targets_file." >&2
  exit 1
fi

success_count=0
failed_targets=()

for pid in "${pids[@]}"; do
  if wait "$pid"; then
    success_count=$((success_count + 1))
  else
    failed_targets+=("${pid_target_map[$pid]}")
  fi
done

echo
echo "Deployment summary: $success_count succeeded, ${#failed_targets[@]} failed."

if [[ "${#failed_targets[@]}" -gt 0 ]]; then
  printf '  - %s\n' "${failed_targets[@]}" >&2
  exit 1
fi
