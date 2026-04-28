import argparse
import socket
import time
from collections import Counter

import ray


@ray.remote(num_cpus=1)
def training_step(task_id, seconds):
    start = time.time()
    time.sleep(seconds)
    return {
        "task": task_id,
        "host": socket.gethostname(),
        "duration": round(time.time() - start, 2),
    }


def main():
    parser = argparse.ArgumentParser(description="Generate Ray load for the Slurm scaling simulation.")
    parser.add_argument("--tasks", type=int, default=40)
    parser.add_argument("--seconds", type=int, default=20)
    parser.add_argument("--poll", type=int, default=2)
    args = parser.parse_args()

    ray.init(address="auto")

    futures = [
        training_step.options(scheduling_strategy="SPREAD").remote(task_id, args.seconds)
        for task_id in range(args.tasks)
    ]

    start = time.time()
    remaining = set(futures)
    results = []

    while remaining:
        ready, not_ready = ray.wait(list(remaining), timeout=args.poll, num_returns=len(remaining))
        if ready:
            results.extend(ray.get(ready))
        remaining = set(not_ready)

        placement = Counter(result["host"] for result in results)
        print(
            f"elapsed={time.time() - start:5.1f}s "
            f"done={len(results):3d}/{args.tasks} "
            f"running_or_pending={len(remaining):3d} "
            f"resources={ray.cluster_resources()} "
            f"completed_by_host={dict(placement)}",
            flush=True,
        )

    placement = Counter(result["host"] for result in results)
    print("Final task placement:", dict(placement), flush=True)


if __name__ == "__main__":
    main()
