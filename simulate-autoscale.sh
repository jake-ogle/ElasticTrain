#!/bin/bash
set -euo pipefail

TASKS="${TASKS:-40}"
SECONDS_PER_TASK="${SECONDS_PER_TASK:-20}"
OBSERVE_SECONDS="${OBSERVE_SECONDS:-8}"

require_cluster() {
    for _ in {1..30}; do
        if docker exec slurm-head timeout 3 ray status >/dev/null 2>&1; then
            return
        fi
        sleep 1
    done

    echo "Ray is not running. Start the cluster first with ./run.sh" >&2
    exit 1
}

head_ip() {
    docker exec slurm-head hostname -i | awk '{print $1}'
}

print_state() {
    local title="$1"
    echo
    echo "=== ${title} ==="
    docker exec slurm-head squeue || true
    docker exec slurm-head timeout 5 ray status || true
}

wait_for_cpu_capacity() {
    local expected="$1"
    local ready=0

    for _ in {1..30}; do
        if docker exec slurm-head timeout 3 ray status 2>/dev/null | grep -Eq "0.0/${expected}(\\.0)? CPU"; then
            ready=1
            break
        fi
        sleep 1
    done

    if [ "$ready" -ne 1 ]; then
        echo "Ray did not reach ${expected} CPUs." >&2
        docker exec slurm-head timeout 5 ray status || true
        exit 1
    fi
}

scale_down_existing_workers() {
    docker exec slurm-head scancel --name=ray-workers >/dev/null 2>&1 || true
    docker exec slurm-head scancel --name=ray-scale-1 >/dev/null 2>&1 || true
    docker exec slurm-head scancel --name=ray-scale-2 >/dev/null 2>&1 || true
    sleep 3
}

start_worker() {
    local job_name="$1"
    local node_name="$2"
    local address="$3"

    docker exec -d slurm-head \
        srun \
        --job-name="${job_name}" \
        --nodes=1 \
        --ntasks=1 \
        --nodelist="${node_name}" \
        ray start --address="${address}:6379" --block
}

require_cluster

HEAD_IP="$(head_ip)"
LOG_PATH="/data/autoscale-load.log"

echo "--- Resetting worker allocations so scaling is visible ---"
scale_down_existing_workers
print_state "after scale down"

echo "--- Starting load: ${TASKS} tasks x ${SECONDS_PER_TASK}s each ---"
docker exec slurm-head sh -lc "python3 /data/autoscale_load.py --tasks ${TASKS} --seconds ${SECONDS_PER_TASK} > ${LOG_PATH} 2>&1 & echo \$! > /tmp/autoscale-load.pid"
sleep "${OBSERVE_SECONDS}"
print_state "load submitted with no workers"

echo "--- Scaling up to 1 Slurm worker ---"
start_worker "ray-scale-1" "worker-1" "${HEAD_IP}"
wait_for_cpu_capacity 10
sleep "${OBSERVE_SECONDS}"
print_state "one worker active"

echo "--- Scaling up to 2 Slurm workers ---"
start_worker "ray-scale-2" "worker-2" "${HEAD_IP}"
wait_for_cpu_capacity 20
sleep "${OBSERVE_SECONDS}"
print_state "two workers active"

echo "--- Streaming load progress until the simulation completes ---"
docker exec slurm-head sh -lc "tail -f ${LOG_PATH} & tail_pid=\$!; while ! grep -q 'Final task placement:' ${LOG_PATH}; do sleep 1; done; sleep 1; kill \$tail_pid >/dev/null 2>&1 || true; tail -n 20 ${LOG_PATH}"

echo "--- Scaling back down ---"
scale_down_existing_workers
print_state "after final scale down"

echo "--- Done ---"
