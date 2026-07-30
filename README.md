# Bronto CloudWatch Metrics

Deploy filtered Amazon CloudWatch Metric Streams to Bronto across multiple AWS accounts and Regions.

The package contains:

- `bronto-cloudwatch-metrics.yaml` — a reusable CloudFormation template
- `deploy.sh` — an idempotent multi-account deployment wrapper
- `targets.example.csv` — example per-account, per-Region configuration

Each target creates its own encrypted Firehose delivery stream, encrypted S3 failure-backup bucket, CloudWatch delivery logs, IAM roles, and CloudWatch Metric Stream using the OpenTelemetry 1.0 output format.

## Prerequisites

- AWS CLI v2
- One configured AWS CLI profile for each target account, or profiles that assume roles into those accounts
- A Bronto API key with the ingestion role
- A Secrets Manager JSON secret containing an `apiKey` field in every target account and Region

Use the same secret name in each account when practical. The deployment never reads or copies the API key; CloudFormation resolves it inside the target account.

## Configure targets

Copy `targets.example.csv` and add one row for each metric stream:

```csv
profile,aws_region,stack_name,bronto_region,secret_name,include_linked_accounts,filter_mode,namespace_1,namespace_2,namespace_3,namespace_4,namespace_5,namespace_6,namespace_7,namespace_8,namespace_9,namespace_10
production,eu-west-1,bronto-metrics-production,eu,bronto/ingestion,false,Include,AWS/EC2,AWS/RDS,AWS/ApplicationELB,,,,,,,
staging,eu-west-1,bronto-metrics-staging,eu,bronto/ingestion,false,Include,AWS/Lambda,AWS/ECS,ContainerInsights,,,,,,,
monitoring,us-east-1,bronto-metrics-monitoring,us,bronto/ingestion,true,Exclude,AWS/Usage,,,,,,,,,,
```

`filter_mode` supports:

- `All` — stream every CloudWatch namespace; namespace columns are ignored
- `Include` — stream only the listed namespaces
- `Exclude` — stream every namespace except those listed

Set `include_linked_accounts` to `true` only when deploying in a CloudWatch monitoring account that should stream metrics from its linked source accounts. This setting applies to the target Region.

CloudWatch Metric Streams always include `Minimum`, `Maximum`, `SampleCount`, and `Sum`. Additional statistics can be configured separately in CloudWatch and incur additional charges; this template does not enable them.

> [!WARNING]
> CloudWatch charges per metric update streamed, and Firehose charges for the data it processes. `All` can be an expensive default in accounts with many metrics. Prefer `Include` when you know which namespaces you need.

The template supports up to 10 namespaces per stack. If you need to stream more than 10 namespaces, deploy a second stack with a different `ResourceNamePrefix` in the same region. The stack name is also used as the resource-name prefix, so it must be unique.

## Deploy

You can view the deployment script help menu with `./deploy.sh --help`. To preview CloudFormation changes without executing them, use `--dry-run`.

```bash
cp targets.example.csv targets.csv
./deploy.sh targets.csv
```

The script runs deployments in parallel across your target accounts. It creates missing stacks and updates existing stacks, making repeated runs safe. A failed or invalid target does not prevent other parallel deployments from running; the script prints a summary and exits non-zero if any target failed.

The template uses Firehose server-side encryption with an AWS-owned key. Failed HTTP deliveries are written to an encrypted S3 bucket and expire after 90 days by default. The bucket is retained if the stack is deleted; set the `FailedDeliveryRetentionDays` template parameter directly if you need a different retention period.

## Troubleshooting delivery

The template enables Firehose delivery logging in the `/aws/kinesisfirehose/<stack-name>` CloudWatch log group. Check the `HttpEndpointDelivery` stream for the HTTP response code and Bronto response details before inspecting the failed records in S3.

Firehose considers a response successful only when the endpoint returns HTTP `200`, an uncompressed `application/json` body, and the required response fields. The response `requestId` must match the request and `timestamp` must be a number. See [Firehose HTTP endpoint request and response specifications](https://docs.aws.amazon.com/firehose/latest/dev/httpdeliveryrequestresponse.html) and [HTTP endpoint troubleshooting](https://docs.aws.amazon.com/firehose/latest/dev/http_troubleshooting.html).

## API key rotation

Updating only a Secrets Manager value does not cause CloudFormation to update the existing Firehose destination. After rotating a Bronto API key, change a stack parameter or resource and rerun the deployment so CloudFormation resolves the new value.

## Enterprise deployments

For large AWS Organizations deployments, maintaining a CSV of accounts can be tedious. 

- **StackSets**: The same template can be distributed centrally with [CloudFormation StackSets](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/what-is-cfnstacksets.html) to automatically deploy to entire Organizational Units (OUs).
- **Cross-Account Observability**: You can leverage CloudWatch Cross-Account Observability (OAM) to sink metrics to a central monitoring account first, and then deploy this Bronto template just once in that central account. This drastically reduces the number of Firehose streams and S3 buckets required.

## Testing & validation

To verify that metrics are flowing correctly:
1. Trigger a synthetic metric in AWS (e.g., invoke a Lambda function or cause a minor error).
2. Wait a few minutes for CloudWatch and Firehose to buffer and deliver the records.
3. Check the `HttpEndpointDelivery` stream in the `/aws/kinesisfirehose/<stack-name>` CloudWatch log group. If Firehose successfully delivered to Bronto, you will see a success log event.
4. If you see HTTP `4xx` or `5xx` errors, inspect the Firehose S3 backup bucket for the failed delivery payload to troubleshoot.

- [Send CloudWatch metrics to Bronto](https://docs.bronto.io/integrations/aws-firehose-cloudwatch-metrics)
- [AWS CloudWatch Metric Streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Metric-Streams.html)

## License

MIT
