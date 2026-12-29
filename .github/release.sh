#!/usr/bin/env bash
# Hands the new version to ECS, then follows it to the end. Fails if ECS rolled it back.
# Waiting for a "stable" service isn't enough, because a service that has rolled back is stable too.
set -euo pipefail
export AWS_REGION=us-east-1 AWS_PAGER=""
service=(--cluster checkout --service checkout)

red=$(aws cloudwatch describe-alarms --alarm-name-prefix checkout- --state-value ALARM --query 'MetricAlarms[].AlarmName' --output text)
if [[ -n "$red" && "${RELEASE_WHILE_RED:-false}" != true ]]; then
  echo "::error::Not releasing. $red is already red, and ECS ignores its alarms for a release that starts that way."
  exit 1
fi

task=$(aws ecs register-task-definition --cli-input-json "file://$1" --query taskDefinition.taskDefinitionArn --output text)
newest() { aws ecs list-service-deployments "${service[@]}" --query 'serviceDeployments[0].serviceDeploymentArn' --output text; }
before=$(newest)
aws ecs update-service "${service[@]}" --task-definition "$task" --query service.status --output text >/dev/null
until now=$(newest) && [[ "$now" != "$before" ]]; do sleep 3; done

seen=""
while true; do
  read -r status stage < <(aws ecs describe-service-deployments --service-deployment-arns "$now" \
    --query 'serviceDeployments[0].[status,lifecycleStage]' --output text)
  [[ "$status $stage" == "$seen" ]] || echo "$(date -u +%T)  $status  $stage"
  seen="$status $stage"
  case "$status" in
    SUCCESSFUL) exit 0 ;;
    STOPPED | ROLLBACK_SUCCESSFUL | ROLLBACK_FAILED)
      why=$(aws ecs describe-service-deployments --service-deployment-arns "$now" \
        --query 'serviceDeployments[0].[statusReason,rollback.reason]' --output text)
      echo "::error::This release did not go out. $why"
      exit 1 ;;
  esac
  sleep 10
done
