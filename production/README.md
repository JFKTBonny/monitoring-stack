# Production

Everything needed to run this stack in production. It is self-contained: the
files in the rest of the repo are for development, and changing them never
affects production.

```text
production/
├── docker/        # one server: Compose, alerts, dashboards, HTTPS
├── kubernetes/    # a cluster: Helm values and deploy script
└── scripts/       # validate.sh, backup.sh
```

**Which one?** Use `docker/` to monitor one server. Use `kubernetes/` if your
applications already run in a cluster. Don't create a cluster just for this.

## What changes from development, and why

| Topic         | Development             | Production                          | Why                                                        |
| ------------- | ----------------------- | ----------------------------------- | ---------------------------------------------------------- |
| Versions      | `latest`                | Pinned                              | A restart must never be a surprise upgrade                 |
| Access        | All ports open          | Only Grafana, over HTTPS            | Prometheus and node-exporter have no login                 |
| Secrets       | Environment variables   | Mounted files / Kubernetes Secrets  | `docker inspect` displays environment variables            |
| Alerts        | Visible in the UI only  | Sent to Slack                       | Nobody watches a UI at 3 am                                |
| Dead server   | Unnoticed               | External dead man's switch          | A dead server cannot report its own death                  |
| Retention     | Time limit              | Time **and** size limit             | Monitoring must not be what fills the disk                 |
| Resources     | Unlimited               | Memory limits, rotated logs         | Monitoring must not take down what it monitors             |
| Admin APIs    | Reload endpoint open    | Off, reload by signal               | Any container on the network could call it                 |
| Alert rules   | Syntax checked          | Behaviour tested                    | A valid rule can still never fire                          |

## Docker: first deployment

You need Docker Compose 2.24+, a DNS name pointing at the server, and ports 80
and 443 reachable (Caddy uses them to get its certificate).

1. **Dead man's switch.** Create a check on a service such as healthchecks.io,
   with a period of 5 minutes and a grace time of 10. Copy its ping URL. It must
   run somewhere other than this server.
2. **Settings.** `cd production/docker && cp .env.example .env`, then edit it.
3. **Secrets.** Follow [docker/secrets/README.md](docker/secrets/README.md).
4. **Validate and start:**

   ```bash
   SKIP_HELM=1 ../scripts/validate.sh
   docker compose up -d --wait
   ```

5. **Firewall.** node-exporter runs on the host network, so a host firewall can
   block Prometheus from reaching it (you would get an `InstanceDown` alert for
   job `node`). With ufw:

   ```bash
   sudo ufw allow from 172.31.250.0/24 to 172.31.250.1 port 9100 proto tcp
   ```

6. **Prove that alerts arrive.** Don't skip this. A message must reach Slack:

   ```bash
   docker compose exec alertmanager amtool --alertmanager.url=http://localhost:9093 \
     alert add TestAlert severity=critical host=test --annotation='summary="Test"'
   ```

   Also check that the dead man's switch shows a recent ping.

Prometheus and Alertmanager listen on the server's loopback only. To open them:

```bash
ssh -L 9090:localhost:9090 -L 9093:localhost:9093 user@server
```

## Docker: operations

Run these from `production/docker`.

**Change config or alerts:** edit, run `validate.sh`, then reload without downtime:

```bash
docker compose kill -s SIGHUP prometheus alertmanager
```

**Upgrade:** read the release notes, run `backup.sh`, change **one** version in
`docker-compose.yml`, then `docker compose up -d --wait`.

**Roll back:** restore the old version and run the same command. Grafana also
needs its backup restored, because upgrades migrate its database one way.

**Back up nightly** (as a user who can run Docker), then copy the files off the server:

```cron
15 3 * * * /path/to/monitoring-stack/production/scripts/backup.sh
```

Old backups are not deleted for you. Metrics are not backed up: they expire
anyway. If you need them for longer, use `remote_write` to external storage.

**Restore Grafana** (this deletes its current data):

```bash
docker compose rm -sf grafana
docker volume rm monitoring-prod_grafana-data
docker compose create grafana
gunzip -c ../backups/grafana-<date>.tar.gz | docker cp - "$(docker compose ps -aq grafana)":/var/lib/
docker compose up -d --wait
```

**Change the Grafana password:** the secret file only applies on first start.
Afterwards, change it in Grafana.

## Kubernetes

You need 2+ nodes, a default StorageClass, an ingress controller and
cert-manager.

1. Replace every `CHANGE_ME` in `kubernetes/values.yaml`. On a managed cluster,
   also disable the three control-plane monitors at the top of that file.
2. Create the secrets:

   ```bash
   kubectl create namespace monitoring
   kubectl -n monitoring create secret generic grafana-admin \
     --from-literal=admin-user=admin \
     --from-literal=admin-password="$(openssl rand -base64 24)"

   read -rsp 'Slack webhook: ' slack; echo
   read -rsp 'Dead man URL: ' deadman; echo
   kubectl -n monitoring create secret generic alertmanager-urls \
     --from-literal=slack="$slack" --from-literal=deadman="$deadman"
   ```

3. Review, then deploy. The script shows the target cluster and asks you to
   type its name:

   ```bash
   kubernetes/deploy.sh render    # writes rendered/manifests.yaml
   kubernetes/deploy.sh deploy
   ```

**Roll back:** `helm history monitoring -n monitoring`, then
`helm rollback monitoring <revision> -n monitoring --wait`.

**Upgrade the chart:** change `CHART_VERSION` in `deploy.sh`. Helm does not
upgrade CRDs, so for a new major version follow the chart's upgrade notes first.

## Known limits

- The Docker setup is one server. If it dies, monitoring dies with it: the dead
  man's switch tells you, but nothing takes over.
- The two Kubernetes Prometheus replicas each keep their own copy of the data,
  so graphs can show small gaps after a restart. Thanos or Mimir solve this, at
  a real cost in complexity.
- Everyone signs in with Grafana accounts. For a team, set up SSO.
- Thresholds are starting points. If an alert fires and nobody needs to act,
  change it or delete it: ignored alerts hide the real ones.
