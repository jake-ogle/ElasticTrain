import ray
import time
import socket
from collections import Counter

ray.init(address="auto")

@ray.remote(num_cpus=1)
def training_task(i):
    time.sleep(1)
    return socket.gethostname(), f"Task {i} completed"

futures = [training_task.options(scheduling_strategy="SPREAD").remote(i) for i in range(20)]
results = ray.get(futures)

print("Cluster resources:", ray.cluster_resources())
print("Task placement:", dict(Counter(host for host, _ in results)))
print([message for _, message in results])
