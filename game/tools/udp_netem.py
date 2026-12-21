#!/usr/bin/env python3
"""A UDP relay that simulates network conditions between LAN clients and the host,
for tools/lan_net_bench.gd (not shipped in the game):
  python3 udp_netem.py --listen=28411 --target=28401 [--delay-ms=25] [--loss=0.03]
                       [--outage-file=<path>]
Clients connect to --listen; each client gets its own socket towards the host on
127.0.0.1:--target. Every packet, both ways, waits --delay-ms (one way: the round
trip grows by twice that) and is dropped with probability --loss. While
--outage-file exists, every packet is dropped (a temporary interruption).
Counts are printed on SIGTERM."""
import argparse, heapq, os, random, selectors, signal, socket, sys, time

ap = argparse.ArgumentParser()
ap.add_argument('--listen', type=int, required=True)
ap.add_argument('--target', type=int, required=True)
ap.add_argument('--delay-ms', type=float, default=0.0)
ap.add_argument('--loss', type=float, default=0.0)
ap.add_argument('--outage-file', default='')
ap.add_argument('--seed', type=int, default=1)
a = ap.parse_args()
random.seed(a.seed)

front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
front.bind(('127.0.0.1', a.listen))
front.setblocking(False)
sel = selectors.DefaultSelector()
sel.register(front, selectors.EVENT_READ, None)
upstream = {}   # client addr -> socket to the host
queue = []      # (due, seq, sock, data, dest)
seq = 0
stats = {'up': 0, 'down': 0, 'dropped': 0, 'outage_dropped': 0}
running = True


def stop(*_):
    global running
    running = False


signal.signal(signal.SIGTERM, stop)
signal.signal(signal.SIGINT, stop)


def send_later(sock, data, dest):
    global seq
    if a.outage_file and os.path.exists(a.outage_file):
        stats['outage_dropped'] += 1
        return
    if random.random() < a.loss:
        stats['dropped'] += 1
        return
    seq += 1
    heapq.heappush(queue, (time.monotonic() + a.delay_ms / 1000.0, seq, sock, data, dest))


while running:
    timeout = 0.002
    if queue:
        timeout = max(0.0, min(timeout, queue[0][0] - time.monotonic()))
    for key, _ in sel.select(timeout):
        sock = key.fileobj
        try:
            data, src = sock.recvfrom(65536)
        except BlockingIOError:
            continue
        if sock is front:
            up = upstream.get(src)
            if up is None:
                up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                up.bind(('127.0.0.1', 0))
                up.setblocking(False)
                upstream[src] = up
                sel.register(up, selectors.EVENT_READ, src)
            stats['up'] += 1
            send_later(up, data, ('127.0.0.1', a.target))
        else:
            stats['down'] += 1
            send_later(front, data, key.data)
    now = time.monotonic()
    while queue and queue[0][0] <= now:
        _, _, sock, data, dest = heapq.heappop(queue)
        try:
            sock.sendto(data, dest)
        except OSError:
            pass
print('netem', stats, flush=True)
