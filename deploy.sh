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
while IFS=, read -r profile aws_region stack_name bronto_region secret_name filter_mode namespace_1 namespace_2 namespace_3 namespace_4 namespace_5; do
  line_number=$((line_number + 1))

  if [[ "$line_number" -eq 1 && "$profile" == "profile" ]]; then
    continue
  fi

  if [[ -z "$profile" || "$profile" == \#* ]]; then
    continue
  fi

  case "$bronto_region" in
    eu|us) ;;
    *)
      echo "Line $line_number: bronto_region must be eu or us." >&2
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

  echo "Deploying $stack_name with profile $profile in $aws_region"

  aws --profile "$profile" --region "$aws_region" cloudformation deploy \
    --template-file "$template_file" \
    --stack-name "$stack_name" \
    --capabilities CAPABILITY_IAM \
    --no-fail-on-empty-changeset \
    --parameter-overrides \
      "BrontoRegion=$bronto_region" \
      "BrontoApiKeySecretName=$secret_name" \
      "ResourceNamePrefix=$stack_name" \
      "MetricFilterMode=$filter_mode" \
      "FilterNamespace1=$namespace_1" \
      "FilterNamespace2=$namespace_2" \
      "FilterNamespace3=$namespace_3" \
      "FilterNamespace4=$namespace_4" \
      "FilterNamespace5=$namespace_5"
done < "$targets_file"
