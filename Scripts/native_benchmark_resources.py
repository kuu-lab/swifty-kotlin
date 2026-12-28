"""Bounded, read-only runner limits and explicitly opted-in child-tree RSS."""

import os
from pathlib import Path, PurePosixPath
import resource
import shutil
import sys
import threading
import time


SAMPLE_METHOD = "linux-known-child-tree-sum-rss-v1"
SAMPLE_INTERVAL_SECONDS = 0.05
MAX_SAMPLE_PROCESSES = 4096
MAX_SAMPLE_THREADS_PER_PROCESS = 4096


def _finite_rlimit(name):
    if not hasattr(resource, name):
        return None
    try:
        soft, hard = resource.getrlimit(getattr(resource, name))
    except (OSError, ValueError):
        return None
    return {
        "soft": None if soft == resource.RLIM_INFINITY else soft,
        "hard": None if hard == resource.RLIM_INFINITY else hard,
    }


def cgroup_v2_limits(root=Path("/sys/fs/cgroup"), membership=Path("/proc/self/cgroup")):
    """Read only this process's cgroup-v2 resource ceilings and ancestors.

    A nonstandard/unmounted hierarchy is explicitly unavailable. No cgroups
    are created, reset, moved, or modified.
    """
    unavailable = {"status": "unavailable", "cpu_quota_cores": None, "memory_max_bytes": None}
    if sys.platform != "linux":
        return unavailable
    try:
        relative = next(line[3:] for line in membership.read_text().splitlines()
                        if line.startswith("0::"))
        path = PurePosixPath(relative)
        if not path.is_absolute() or ".." in path.parts:
            return unavailable
        root = root.resolve(strict=True)
        current = (root / path.relative_to("/")).resolve(strict=True)
        if not current.is_relative_to(root) or not (root / "cgroup.controllers").is_file():
            return unavailable
        cpu_caps, memory_caps = [], []
        cpu_seen = memory_seen = False
        while True:
            cpu = current / "cpu.max"
            memory = current / "memory.max"
            if cpu.is_file():
                quota, period = cpu.read_text().split()
                period = int(period)
                if period <= 0:
                    return unavailable
                if quota != "max":
                    quota = int(quota)
                    if quota <= 0:
                        return unavailable
                    cpu_caps.append(quota / period)
                cpu_seen = True
            if memory.is_file():
                value = memory.read_text().strip()
                if value != "max":
                    value = int(value)
                    if value < 0:
                        return unavailable
                    memory_caps.append(value)
                memory_seen = True
            if current == root:
                break
            current = current.parent
        if not (cpu_seen or memory_seen):
            return unavailable
        return {
            "status": "available",
            "cpu_status": "limited" if cpu_caps else ("unlimited" if cpu_seen else "unavailable"),
            "cpu_quota_cores": min(cpu_caps) if cpu_caps else None,
            "memory_status": "limited" if memory_caps else ("unlimited" if memory_seen else "unavailable"),
            "memory_max_bytes": min(memory_caps) if memory_caps else None,
        }
    except (OSError, ValueError, StopIteration):
        return unavailable


def runner_limits(output_parent):
    affinity_count = None
    if hasattr(os, "sched_getaffinity"):
        try:
            affinity_count = len(os.sched_getaffinity(0))
        except OSError:
            pass
    try:
        pages, page_size = os.sysconf("SC_PHYS_PAGES"), os.sysconf("SC_PAGE_SIZE")
        physical = pages * page_size if pages > 0 and page_size > 0 else None
    except (ValueError, OSError):
        physical = None
    try:
        fs = shutil.disk_usage(output_parent)
        filesystem = {"total_bytes": fs.total, "available_bytes": fs.free}
    except OSError:
        filesystem = None
    cgroup = cgroup_v2_limits()
    cpu_bounds = [value for value in (affinity_count or os.cpu_count(), cgroup["cpu_quota_cores"])
                  if value is not None]
    memory_bounds = [value for value in (physical, cgroup["memory_max_bytes"])
                     if value is not None]
    return {
        "logical_cpus": os.cpu_count(),
        "cpu_affinity_count": affinity_count,
        "visible_physical_memory_bytes": physical,
        "cgroup_v2": cgroup,
        "known_cpu_ceiling_cores": min(cpu_bounds) if cpu_bounds else None,
        "known_memory_ceiling_bytes": min(memory_bounds) if memory_bounds else None,
        "address_space_rlimit_bytes": _finite_rlimit("RLIMIT_AS"),
        "file_size_rlimit_bytes": _finite_rlimit("RLIMIT_FSIZE"),
        "output_filesystem": filesystem,
        "note": "known ceilings and filesystem availability, not guaranteed capacity or disk quota",
    }


class SamplingUnavailable(Exception):
    pass


def _read_at(fd, name):
    descriptor = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=fd)
    with os.fdopen(descriptor, "rb") as stream:
        return stream.read()


def _stat_at(fd):
    # comm can contain spaces and parentheses; only use numeric identity,
    # parent and resident-page fields after the closing parenthesis.
    # RSS is field 24 of stat, index 21 after comm. Leave trailing
    # fields unsplit; none is used for identity or residency.
    fields = _read_at(fd, "stat").rpartition(b")")[2].split(None, 22)
    return int(fields[1]), int(fields[19]), fields[0], max(0, int(fields[21]))


def _known_children(fd, pid):
    children = set()
    task_fd = os.open("task", os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=fd)
    try:
        threads = os.listdir(task_fd)
        if len(threads) > MAX_SAMPLE_THREADS_PER_PROCESS:
            raise SamplingUnavailable("known child thread count exceeds sampling bound")
        for tid in threads:
            if not tid.isascii() or not tid.isdecimal():
                continue
            try:
                thread_fd = os.open(tid, os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=task_fd)
                try:
                    contents = _read_at(thread_fd, "children")
                finally:
                    os.close(thread_fd)
            except FileNotFoundError:
                if tid == str(pid):
                    raise SamplingUnavailable("known child task children interface unavailable")
                # An individual thread can exit during a sample.
                continue
            for value in contents.split():
                child = int(value)
                if child > 0:
                    children.add(child)
        return children
    finally:
        os.close(task_fd)


def sample_owned_tree(root_pid, owner_pid, children_reader=_known_children):
    """Sample only a known caller-owned child and descendants it reports.

    Pin each process directory before reading its identity/children. Never
    enumerate global /proc, inspect argv/environment, or signal processes.
    A child reparented or exited before sampling is not counted.
    """
    pending = [(root_pid, owner_pid)]
    seen = set()
    total = count = 0
    page_size = os.sysconf("SC_PAGE_SIZE")
    check_root = True
    while pending:
        pid, parent = pending.pop()
        if pid in seen:
            continue
        seen.add(pid)
        if len(seen) > MAX_SAMPLE_PROCESSES:
            raise SamplingUnavailable("known child tree exceeds sampling bound")
        try:
            fd = os.open(f"/proc/{pid}", os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
        except FileNotFoundError:
            if check_root:
                raise SamplingUnavailable("owned root child disappeared")
            continue
        try:
            before = _stat_at(fd)
            if before[0] != parent:
                if check_root:
                    raise SamplingUnavailable("owned root child identity changed")
                continue
            if before[2] == b"Z":
                continue
            ids = children_reader(fd, pid)
            after = _stat_at(fd)
            if before[:2] != after[:2] or after[2] == b"Z":
                continue
            total += after[3] * page_size
            count += 1
            pending.extend((child, pid) for child in sorted(ids) if child not in seen)
        except FileNotFoundError:
            if check_root:
                raise SamplingUnavailable("owned root child disappeared")
        finally:
            os.close(fd)
            check_root = False
    return total, count


class ChildTreeSampler:
    def __init__(self, pid, owner_pid):
        self.pid = pid
        self.owner_pid = owner_pid
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.run, name="owned-child-rss")
        self.samples = 0
        self.peak = 0
        self.max_processes = 0
        self.error = None

    def run(self):
        while not self.stop.is_set():
            try:
                rss, count = sample_owned_tree(self.pid, self.owner_pid)
                if count:
                    self.samples += 1
                    self.peak = max(self.peak, rss)
                    self.max_processes = max(self.max_processes, count)
                else:
                    return
            except SamplingUnavailable as error:
                self.error = str(error)
                return
            except (OSError, ValueError, IndexError):
                self.error = "owned child tree metadata unavailable"
                return
            self.stop.wait(SAMPLE_INTERVAL_SECONDS)

    def finish(self):
        self.stop.set()
        self.thread.join()
        if not self.samples:
            return {"status": "unavailable", "reason": self.error or "no live child sample",
                    "samples": 0, "peak_sum_rss_bytes": None}
        return {
            "status": "partial" if self.error else "sampled",
            "reason": self.error,
            "samples": self.samples,
            "peak_sum_rss_bytes": self.peak,
            "max_sampled_processes": self.max_processes,
        }


def wait_for_child(child, requested):
    """Preserve wait4 child accounting; sample before reaping when requested."""
    if not requested:
        _, status, usage = os.wait4(child.pid, 0)
        return status, usage, {"status": "not-requested"}, None
    report = {"method": SAMPLE_METHOD, "interval_seconds": SAMPLE_INTERVAL_SECONDS}
    if sys.platform != "linux" or not hasattr(os, "waitid") or not hasattr(os, "WNOWAIT"):
        _, status, usage = os.wait4(child.pid, 0)
        return status, usage, {**report, "status": "unavailable",
                               "reason": "known-child sampler unsupported"}, None
    sampler = ChildTreeSampler(child.pid, os.getpid())
    try:
        sampler.thread.start()
    except RuntimeError:
        _, status, usage = os.wait4(child.pid, 0)
        return status, usage, {**report, "status": "unavailable",
                               "reason": "sampler thread unavailable"}, None
    completed_at = None
    try:
        # WNOWAIT holds the root child PID until its sampler stops. It does
        # not reap, signal, or alter the child's process group.
        os.waitid(os.P_PID, child.pid, os.WEXITED | os.WNOWAIT)
        completed_at = time.monotonic()
    except OSError:
        # No waitid support: stop before the ordinary wait4 reaps the PID.
        report["reason"] = "non-reaping wait unavailable"
    finally:
        observed = sampler.finish()
    _, status, usage = os.wait4(child.pid, 0)
    if completed_at is None:
        return status, usage, {**report, "status": "unavailable"}, None
    return status, usage, {**report, **observed}, completed_at
