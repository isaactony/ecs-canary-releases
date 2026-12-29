# Canary releases on Amazon ECS

Every change is reviewed, tried in staging, then given to a few customers first. If their errors rise, ECS moves everyone back and sends an alert. The shop, products and orders are invented.

1. A pull request runs the tests. Main only accepts changes that passed.
2. After the merge, one image is built, scanned and released to staging, where practice customers order for a minute.
3. The same image goes to 10% of production for 5 minutes, then to everyone.

- `app` the checkout service
- `.github` the pipeline
- `smoke` the orders ECS places on a new version before customers can reach it
- `infra/shared` the image store and GitHub's access to AWS, one role per environment
- `infra/shop` the network, load balancer, alarms, alerts and service
- `infra/staging` and `infra/production` two copies of that shop, with their own settings
- `load` the invented customers
- `releases` one good release, five bad ones, and the fix for the last. Each applies on its own
- `releases/send.sh` sends one of them through a pull request
- `.github/main-rules.json` the rules that protect main
- `measure` what each release did to customers, from AWS's own records
- `results` what happened to each release on AWS on 29 December 2026
- `results/first-run` an earlier run on AWS on 29 December 2026, before staging was added
