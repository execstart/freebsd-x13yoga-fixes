#!/usr/local/bin/python3
"""Kill webcamd while its device nodes are being opened in a tight loop. Run as root.
Stops at the first driver that fails to exit."""
import os, subprocess, sys, threading, time

DEV, ROUNDS = sys.argv[1], int(sys.argv[2])
stop, opens = threading.Event(), [0, 0]

def hammer(node):
    while not stop.is_set():
        try:
            os.close(os.open(node, os.O_RDWR | os.O_NONBLOCK))
            opens[0] += 1
        except OSError:
            opens[1] += 1
            time.sleep(0.0001)

def pids(i):
    out = subprocess.run(["pgrep", "-f", f"webcamd -i {i} .*-d {DEV}"], capture_output=True, text=True).stdout
    return [int(p) for p in out.split()]

for n in range(ROUNDS):
    i = n % 2
    node = f"/dev/video{i * 2}"
    stop.clear()
    threads = [threading.Thread(target=hammer, args=(node,)) for _ in range(8)]
    for t in threads:
        t.start()
    time.sleep(0.5)
    victims = pids(i)
    for p in victims:
        os.kill(p, 15)
    end = time.time() + 15
    while pids(i) and time.time() < end:
        time.sleep(0.2)
    stop.set()
    for t in threads:
        t.join()
    if pids(i):
        sys.exit(f"round {n + 1}: driver {pids(i)} did NOT exit")
    args = ["webcamd", "-i", str(i), "-B", "-U", "webcamd", "-G", "webcamd", "-d", DEV] + (["-v", "2"] if i else [])
    subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True, env={"PATH": "/usr/local/sbin:/usr/bin:/bin"})
    end = time.time() + 15
    while not os.path.exists(node) and time.time() < end:
        time.sleep(0.2)
    print(f"round {n + 1}: camera {i} exited and restarted", flush=True)
print(f"all {ROUNDS} rounds passed; successful opens {opens[0]}, refused {opens[1]}")
