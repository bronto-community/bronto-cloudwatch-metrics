#!/usr/bin/env bash

set -euo pipefail

targets_file="${1:-targets.csv}"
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
success_count=0
processed_count=0
failed_targets=()

while IFS=, read -r profile aws_region stack_name bronto_region secret_name include_linked_accounts filter_mode namespace_1 namespace_2 namespace_3 namespace_4 namespace_5 || [[ -n "${profile:-}" ]]; do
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
    failed_targets+=("$target_label (invalid target)")
    continue
  fi

  case "$bronto_region" in
    eu|us) ;;
    *)
      echo "Line $line_number: bronto_region must be eu or us." >&2
      failed_targets+=("$target_label (invalid Bronto region)")
      continue
      ;;
  esac

  case "$include_linked_accounts" in
    true|false) ;;
    *)
      echo "Line $line_number: include_linked_accounts must be true or false." >&2
      failed_targets+=("$target_label (invalid linked-account setting)")
      continue
      ;;
  esac

  case "$filter_mode" in
    All) ;;
    Include|Exclude)
      if [[ -z "$namespace_1" ]]; then
        echo "Line $line_number: namespace_1 is required for $filter_mode mode." >&2
        failed_targets+=("$target_label (missing namespace filter)")
        continue
      fi
      ;;
    *)
      echo "Line $line_number: filter_mode must be All, Include, or Exclude." >&2
      failed_targets+=("$target_label (invalid filter mode)")
      continue
      ;;
  esac

  if [[ ! "$stack_name" =~ ^[a-zA-Z][-a-zA-Z0-9]{0,39}$ ]]; then
    echo "Line $line_number: stack_name must start with a letter and contain 1-40 letters, numbers, or hyphens." >&2
    failed_targets+=("$target_label (invalid stack name)")
    continue
  fi

  namespace_1="${namespace_1:-__NONE__}"
  namespace_2="${namespace_2:-__NONE__}"
  namespace_3="${namespace_3:-__NONE__}"
  namespace_4="${namespace_4:-__NONE__}"
  namespace_5="${namespace_5:-__NONE__}"

  echo "Deploying $stack_name with profile $profile in $aws_region"

  if aws --profile "$profile" --region "$aws_region" cloudformation deploy \
      --template-file "$template_file" \
      --stack-name "$stack_name" \
      --capabilities CAPABILITY_IAM \
      --no-fail-on-empty-changeset \
      --tags Integration=BrontoCloudWatchMetrics ManagedBy=CloudFormation \
      --parameter-overrides \
        "BrontoRegion=$bronto_region" \
        "BrontoApiKeySecretName=$secret_name" \
        "ResourceNamePrefix=$stack_name" \
        "IncludeLinkedAccountsMetrics=$include_linked_accounts" \
        "MetricFilterMode=$filter_mode" \
        "FilterNamespace1=$namespace_1" \
        "FilterNamespace2=$namespace_2" \
        "FilterNamespace3=$namespace_3" \
        "FilterNamespace4=$namespace_4" \
        "FilterNamespace5=$namespace_5"; then
    success_count=$((success_count + 1))
  else
    failed_targets+=("$target_label (deployment failed)")
  fi
done < <(tr -d '\r' < "$targets_file")

echo
echo "Deployment summary: $success_count succeeded, ${#failed_targets[@]} failed."

if [[ "$processed_count" -eq 0 ]]; then
  echo "No deployment targets were found in $targets_file." >&2
  exit 1
fi

if [[ "${#failed_targets[@]}" -gt 0 ]]; then
  printf '  - %s\n' "${failed_targets[@]}" >&2
  exit 1
fi
