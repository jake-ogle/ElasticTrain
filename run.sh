#!/bin/bash
set -euo pipefail

if docker compose version >/dev/null 2>&1; then
    COMPOSE=(docker compose)
else
    COMPOSE=(docker-compose)
fi

echo "--- Stopping any existing cluster ---"
"${COMPOSE[@]}" down -v

echo "--- Building and starting the containers ---"
"${COMPOSE[@]}" up -d --build

echo "--- Waiting for Slurm nodes to register ---"
SLURM_READY=0
for _ in {1..30}; do
    if docker exec slurm-head timeout 2 sinfo -h -N -o '%T' 2>/dev/null | grep -Eq 'idle|alloc|mix'; then
        SLURM_READY=1
        break
    fi
    sleep 1
done
if [ "$SLURM_READY" -ne 1 ]; then
    echo "Slurm nodes did not become ready." >&2
    docker exec slurm-head timeout 2 sinfo -Nel || true
    exit 1
fi

echo "--- Resuming Slurm nodes ---"
if docker exec slurm-head sinfo -h -N -o '%T' | grep -Eiq 'down|drain|fail'; then
    docker exec slurm-head scontrol update nodename=worker-[1-2] state=RESUME >/dev/null 2>&1 || true
fi

echo "--- Starting Ray Head Node ---"
# Get the IP of the head node dynamically
HEAD_IP=$(docker exec slurm-head hostname -i | awk '{print $1}')
docker exec -d slurm-head ray start --head --node-ip-address=$HEAD_IP --dashboard-host=0.0.0.0 --port=6379 --num-cpus=0

echo "--- Orchestrating Burst Workers via Slurm ---"
# --block keeps the Ray worker processes owned by the Slurm allocation.
docker exec -d slurm-head srun --job-name=ray-workers --nodes=2 --ntasks=2 ray start --address=$HEAD_IP:6379 --block

echo "--- Waiting for Ray workers to join ---"
RAY_READY=0
for _ in {1..30}; do
    if docker exec slurm-head ray status 2>/dev/null | grep -Eq '[0-9.]+/[1-9][0-9]*(\.0)? CPU'; then
        RAY_READY=1
        break
    fi
    sleep 1
done
if [ "$RAY_READY" -ne 1 ]; then
    echo "Ray workers did not join with CPU capacity." >&2
    docker exec slurm-head ray status || true
    exit 1
fi

echo "--- Cluster is Ready! ---"
echo "1. Ray Dashboard: http://localhost:8265"
echo "2. Run tasks: docker exec -it slurm-head python3 /data/elastic_task.py"
