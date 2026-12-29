#!/usr/bin/env bash
# Starts the invented customers next to the shop. Usage: load/run.sh start | load/run.sh stop TASK
set -euo pipefail
export AWS_REGION=us-east-1 AWS_PAGER=""
case "$1" in
  start)
    aws ecs run-task --cluster checkout-production --task-definition checkout-production-load --launch-type FARGATE \
      --network-configuration "$(terraform -chdir=infra/production output -raw load_network)" --query 'tasks[0].taskArn' --output text ;;
  stop)
    aws ecs stop-task --cluster checkout-production --task "$2" --query task.desiredStatus --output text
    aws ecs wait tasks-stopped --cluster checkout-production --tasks "$2"
    for try in {1..12}; do # the summary takes a few seconds to reach the logs
      sleep 5
      said=$(aws logs get-log-events --log-group-name /ecs/checkout-production/load --log-stream-name "k6/k6/${2##*/}" --no-start-from-head --query 'events[].message' --output text | tr '\t' '\n')
      if grep -q http_reqs <<<"$said"; then break; fi
    done
    grep -E 'orders_|http_reqs|http_req_failed|http_req_duration' <<<"$said" ;;
esac
