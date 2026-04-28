# Dockerfile
FROM ubuntu:22.04

# Avoid prompts during installation
ENV DEBIAN_FRONTEND=noninteractive

# Install Slurm, Munge, and dependencies
RUN apt-get update && apt-get install -y \
    slurmd \
    slurmctld \
    munge \
    vim \
    python3 \
    python3-pip \
    sudo \
    gosu \
    iputils-ping \
    && rm -rf /var/lib/apt/lists/*

# Install Ray and ML components
RUN pip3 install --no-cache-dir "ray[default,train]" torch

# Configure Munge (Slurm authentication).
# This deterministic key is only for the local Docker simulation; real clusters
# must use a private generated key distributed securely to all nodes.
RUN mkdir -p /var/run/munge && \
    python3 -c 'from pathlib import Path; Path("/etc/munge/munge.key").write_bytes((b"elastictrain-local-munge-key\n" * 40)[:1024])' && \
    chown munge:munge /etc/munge/munge.key && \
    chmod 400 /etc/munge/munge.key

# Set up Slurm user and directories
RUN mkdir -p /etc/slurm /var/spool/slurmctld /var/spool/slurmd /var/log/slurm && \
    chown slurm:slurm /var/spool/slurmctld /var/spool/slurmd /var/log/slurm

# Copy entrypoint script (created below)
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
