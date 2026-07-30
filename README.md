# Bronto CloudWatch Metrics

Deploy filtered Amazon CloudWatch Metric Streams to Bronto across multiple AWS accounts and Regions.

The package contains:

- `bronto-cloudwatch-metrics.yaml` — a reusable CloudFormation template
- `deploy.sh` — an idempotent multi-account deployment wrapper
- `targets.example.csv` — example per-account, per-Region configuration

Each target creates its own Firehose delivery stream, encrypted S3 failure-backup bucket, IAM roles, and CloudWatch Metric Stream using the OpenTelemetry 1.0 output format.

## Prerequisites

- AWS CLI v2
- One configured AWS CLI profile for each target account, or profiles that assume roles into those accounts
- A Bronto API key with the ingestion role
- A Secrets Manager JSON secret containing an `apiKey` field in every target account and Region

Use the same secret name in each account when practical. The deployment never reads or copies the API key; CloudFormation resolves it inside the target account.

## Configure targets

Copy `targets.example.csv` and add one row for each metric stream:

```csv
profile,aws_region,stack_name,bronto_region,secret_name,filter_mode,namespace_1,namespace_2,namespace_3,namespace_4,namespace_5
production,eu-west-1,bronto-metrics-production,eu,bronto/ingestion,Include,AWS/EC2,AWS/RDS,AWS/ApplicationELB,,
staging,eu-west-1,bronto-metrics-staging,eu,bronto/ingestion,Include,AWS/Lambda,AWS/ECS,ContainerInsights,,
audit,us-east-1,bronto-metrics-audit,us,bronto/ingestion,Exclude,AWS/Usage,,,,
```

`filter_mode` supports:

- `All` — stream every CloudWatch namespace; namespace columns are ignored
- `Include` — stream only the listed namespaces
- `Exclude` — stream every namespace except those listed

The stack name is also used as the resource-name prefix, so it must be unique when you create more than one stream in the same account and Region.

## Deploy

```bash
cp targets.example.csv targets.csv
./deploy.sh targets.csv
```

The script runs `aws cloudformation deploy` once per row. It creates missing stacks and updates existing stacks, making repeated runs safe.

## API key rotation

Updating only a Secrets Manager value does not cause CloudFormation to update the existing Firehose destination. After rotating a Bronto API key, change a stack parameter or resource and rerun the deployment so CloudFormation resolves the new value.

For large AWS Organizations deployments, the same template can also be distributed with [CloudFormation StackSets](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/what-is-cfnstacksets.html).

## Documentation

- [Send CloudWatch metrics to Bronto](https://docs.bronto.io/integrations/aws-firehose-cloudwatch-metrics)
- [AWS CloudWatch Metric Streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Metric-Streams.html)

## License

MIT
