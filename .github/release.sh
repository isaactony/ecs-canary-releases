#!/usr/bin/env bash
# Hands the new version to ECS, then follows it to the end. Fails if ECS rolled it back.
# Usage: release.sh staging|production TASK-DEFINITION-FILE
# Waiting for a "stable" service isn't enough, because a service that has rolled back is stable too.
set -euo pipefail
export AWS_REGION=us-east-1 AWS_PAGER=""
shop=checkout-$1
service=(--cluster "$shop" --service "$shop")

# The last release may have left an alarm red. Give it five minutes to clear before refusing.
red() { aws cloudwatch describe-alarms --alarm-name-prefix "$shop-" --state-value ALARM --query 'MetricAlarms[].AlarmName' --output text; }
if [[ "${RELEASE_WHILE_RED:-false}" != true ]]; then
  for try in {1..20}; do
    alarm=$(red)
    [[ -n "$alarm" ]] || break
    echo "$(date -u +%T)  waiting for $alarm to clear"
    sleep 15
  done
  if [[ -n "$alarm" ]]; then
    echo "::error::Not releasing. $alarm is still red, and ECS ignores its alarms for a release that starts that way."
    exit 1
  fi
fi

task=$(aws ecs register-task-definition --cli-input-json "file://$2" --query taskDefinition.taskDefinitionArn --output text)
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
