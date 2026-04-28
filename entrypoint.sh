#!/bin/bash
set -euo pipefail

# 1. Fix Munge permissions at runtime
mkdir -p /run/munge /var/lib/munge /var/log/slurm /var/spool/slurmctld /var/spool/slurmd
chown -R munge:munge /etc/munge /run/munge /var/lib/munge
chown -R slurm:slurm /var/log/slurm /var/spool/slurmctld /var/spool/slurmd
chmod 0700 /etc/munge
chmod 0755 /run/munge /var/lib/munge
chmod 0400 /etc/munge/munge.key

# 2. Start Munge
sudo -u munge /usr/sbin/munged --force
sleep 1

# 3. Role-based startup
if [ "$ROLE" = "controller" ]; then
    echo "Starting Slurm Controller..."
    exec slurmctld -D -vvv
elif [ "$ROLE" = "worker" ]; then
    echo "Starting Slurm Worker..."
    exec slurmd -D -vvv
else
    exec "$@"
fi
