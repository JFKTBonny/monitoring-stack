# Secrets (everything here except this file is git-ignored)

| File                     | Content                                              |
| ------------------------ | ---------------------------------------------------- |
| `grafana_admin_password` | Initial Grafana admin password                       |
| `slack_webhook_url`      | Slack incoming-webhook URL                           |
| `deadman_url`            | Ping URL of an external dead man's switch            |

Create them from `production/docker`:

```bash
chmod 700 secrets
printf '%s' "$(openssl rand -base64 24)" > secrets/grafana_admin_password
read -rsp 'Slack webhook: ' v && printf '%s' "$v" > secrets/slack_webhook_url
read -rsp 'Dead man URL: ' v && printf '%s' "$v" > secrets/deadman_url
chmod 644 secrets/*
```

Why 644? Compose mounts these files with their host permissions, and the
containers run as non-root users that must be able to read them. The `700` on
the directory is what keeps other host users out.
