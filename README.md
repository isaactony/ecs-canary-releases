# Canary releases on Amazon ECS

A release goes to a few customers first. If their errors rise, ECS moves everyone back. The shop, products and orders are invented.

- `app` the checkout service
- `.github` the pipeline, which tests, builds once, scans, and hands the release to ECS
- `smoke` the orders ECS places on a new version before customers can reach it
- `infra/shared` the image store and GitHub's access to AWS, made once
- `infra/app` the network, load balancer, alarms and service
- `load` the invented customers
- `releases` one good release and four bad ones to try. Apply `1-good.patch` first, then any one of the others
