#!/usr/bin/env bash
# Simple server health check: CPU, memory, disk, and a web endpoint.

CPU_LIMIT=85
MEM_LIMIT=90
DISK_LIMIT=90
URL="http://localhost"
LOG="/var/log/healthcheck.log"

timestamp() { date '+%Y-%m-%d %H:%M:%S'; }
alert() { echo "$(timestamp) ALERT: $1" | tee -a "$LOG"; }

# CPU usage (100 - idle)
CPU=$(top -bn1 | awk '/Cpu\(s\)/ {print int(100 - $8)}')
[ "$CPU" -gt "$CPU_LIMIT" ] && alert "CPU at ${CPU}%"

# Memory usage
MEM=$(free | awk '/Mem:/ {print int($3/$2 * 100)}')
[ "$MEM" -gt "$MEM_LIMIT" ] && alert "Memory at ${MEM}%"

# Disk usage per mounted filesystem
df -P -x tmpfs -x devtmpfs | awk 'NR>1 {gsub("%","",$5); print $5, $6}' | \
while read -r USAGE MOUNT; do
  [ "$USAGE" -gt "$DISK_LIMIT" ] && alert "Disk ${MOUNT} at ${USAGE}%"
done

# HTTP endpoint check
CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$URL")
[ "$CODE" != "200" ] && alert "${URL} returned HTTP ${CODE}"

exit 0
