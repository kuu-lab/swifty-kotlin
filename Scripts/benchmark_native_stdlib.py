#!/usr/bin/env python3
"""Record one explicitly configured Native stdlib producer (or tiny KIR smoke)."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import stat
import subprocess
import sys
import time

sys.dont_write_bytecode = True
from compare_native_codegen_benchmarks import decode_receipt, read_phases

# Bound temporary read buffers used by complete file identity SHA-256 scans.
FILE_HASH_CHUNK_BYTES = 256 * 1024


def file_identity(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(FILE_HASH_CHUNK_BYTES), b""):
            digest.update(chunk)
    return {"path": str(path), "sha256": digest.hexdigest()}


def artifact_tree_identity(root):
    """Hash all regular files and directory names in a produced artifact.

    This is a content snapshot, not a loader, manifest-schema, or ABI check.
    Include empty directories and refuse links/special files so no external
    payload can be mistaken for captured artifact bytes.
    """
    if root.is_symlink() or not root.is_dir():
        raise ValueError(f"invalid stdlib artifact directory: {root}")

    def fail(error):
        raise error

    def stamp(info):
        # Reading may change atime; it is not part of the content snapshot.
        return (info.st_dev, info.st_ino, info.st_mode, info.st_size,
                info.st_mtime_ns, info.st_ctime_ns)

    root_stamp = stamp(root.lstat())
    membership = {}
    entries = []
    for directory, dirs, files in os.walk(root, onerror=fail, followlinks=False):
        names = dirs + files
        membership[directory] = set(names)
        entries.extend(os.fsencode((Path(directory) / name).relative_to(root))
                       for name in names)
    digest = hashlib.sha256()
    file_count = 0
    directory_count = 0
    manifest_sha256 = None
    # Retain the exact sort keys, not every absolute Path. On POSIX the
    # encoded relative path is also the framed path; keep other path
    # separators normalized as before.
    ordered_entries = sorted(entries)
    observed = []
    for encoded_path in ordered_entries:
        path = root / os.fsdecode(encoded_path)
        relative = encoded_path if os.sep == "/" else os.fsencode(path.relative_to(root).as_posix())
        before = path.lstat()
        observed.append(stamp(before))
        if stat.S_ISLNK(before.st_mode):
            raise ValueError(f"stdlib artifact contains a symlink: {path}")
        if stat.S_ISDIR(before.st_mode):
            digest.update(b"D")
            directory_count += 1
        elif stat.S_ISREG(before.st_mode):
            digest.update(b"F")
            file_count += 1
        else:
            raise ValueError(f"stdlib artifact contains a special file: {path}")
        digest.update(len(relative).to_bytes(8, "big"))
        digest.update(relative)
        if stat.S_ISREG(before.st_mode):
            sha256 = file_identity(path)["sha256"]
            after = path.lstat()
            # Ignore access time, which reading can itself change.
            if (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns,
                    before.st_ctime_ns) != (after.st_dev, after.st_ino, after.st_size,
                                            after.st_mtime_ns, after.st_ctime_ns):
                raise ValueError(f"stdlib artifact changed while hashing: {path}")
            digest.update(bytes.fromhex(sha256))
            if path == root / "manifest.json":
                manifest_sha256 = sha256
    if manifest_sha256 is None:
        raise ValueError("stdlib artifact manifest.json missing from tree")
    # Recheck membership without reconverting or sorting relative paths.
    # Also revisit already-hashed files and directories, not just the file
    # currently being read. This detects observed changes, not an atomic
    # snapshot or a synchronized producer lease.
    for directory, dirs, files in os.walk(root, onerror=fail, followlinks=False):
        if membership.pop(directory, None) != set(dirs + files):
            raise ValueError(f"stdlib artifact membership changed while hashing: {root}")
    if membership:
        raise ValueError(f"stdlib artifact membership changed while hashing: {root}")
    for encoded_path, expected in zip(ordered_entries, observed):
        path = root / os.fsdecode(encoded_path)
        if stamp(path.lstat()) != expected:
            raise ValueError(f"stdlib artifact changed while hashing: {path}")
    if stamp(root.lstat()) != root_stamp:
        raise ValueError(f"stdlib artifact changed while hashing: {root}")
    return {"path": str(root), "algorithm": "sha256-framed-type-path-content-v1",
            "sha256": digest.hexdigest(), "files": file_count,
            "directories": directory_count, "manifest_sha256": manifest_sha256}


def tree_identity(root):
    digest = hashlib.sha256()
    count = 0

    def fail(error):
        raise error

    def directory_entries():
        # Keep the previous empty-tree result for missing/non-directory roots,
        # but never silently omit a directory that cannot be enumerated.
        if root.is_dir():
            for directory, dirs, files in os.walk(root, onerror=fail, followlinks=False):
                yield Path(directory), dirs + files

    def ordered_paths():
        if os.sep != "/":
            # Preserve Path ordering and framing on other path flavors.
            for path in sorted(directory / name for directory, names in directory_entries() for name in names):
                yield path, None
            return
        # POSIX Path ordering compares components, not the joined path.
        # Retain only the sorted relative components, not every Path.
        prefix = len(root.parts)
        for parts in sorted(directory.parts[prefix:] + (name,)
                            for directory, names in directory_entries() for name in names):
            yield root.joinpath(*parts), parts

    for path, parts in ordered_paths():
        if path.is_symlink():
            raise ValueError(f"resource tree contains a symlink: {path}")
        if not path.is_file():
            continue
        relative = (path.relative_to(root).as_posix() if parts is None else "/".join(parts)).encode("utf-8")
        digest.update(len(relative).to_bytes(8, "big"))
        digest.update(relative)
        digest.update(bytes.fromhex(file_identity(path)["sha256"]))
        count += 1
    if count == 0:
        raise ValueError("empty stdlib resource tree")
    return {"path": str(root), "sha256": digest.hexdigest(), "files": count}


def changed_declared_inputs(provenance):
    changed = []
    for name in ("compiler", "declared_stdlib_resources", "declared_lean_library",
                 "llvm_library_override", "fixture"):
        if name not in provenance:
            continue
        expected = provenance[name]
        try:
            path = Path(expected["path"])
            actual = tree_identity(path) if name == "declared_stdlib_resources" else file_identity(path)
        except (OSError, ValueError):
            changed.append(name)
            continue
        if actual != expected:
            changed.append(name)
    return changed


def write_receipt(output, receipt):
    # Preserve the previous complete JSON receipt if an external guard
    # terminates the recorder while it is writing the next checkpoint.
    pending = output / "receipt.json.tmp"
    with pending.open("x") as stream:
        stream.write(json.dumps(receipt, indent=2) + "\n")
    pending.replace(output / "receipt.json")


def positive(value):
    number = int(value)
    if not 1 <= number <= sys.maxsize:
        raise argparse.ArgumentTypeError("must be positive and fit in a native integer")
    return number


def runtime_cache_identity(root):
    """Record a warm cache content snapshot; does not establish a cache hit.

    SwiftPM can create links within its build directory. Capture their target
    spelling without following them, and reject links escaping the cache.
    Detect changes while reading without clearing or locking a caller's cache.
    """
    if root.is_symlink() or not root.is_dir():
        raise ValueError(f"runtime cache directory is missing or a symlink: {root}")

    def fail(error):
        raise error

    def entries():
        if os.sep != "/":
            paths = [Path(directory) / name
                     for directory, dirs, files in os.walk(root, onerror=fail, followlinks=False)
                     for name in dirs + files]
            return sorted(paths, key=lambda path: os.fsencode(path.relative_to(root).as_posix()))
        # os.walk joins names to the same lexical root. Encode each directory
        # prefix once and retain the exact relative byte sort keys, not Paths.
        root_name = os.fspath(root)
        root_prefix = root_name if root_name.endswith(os.sep) else root_name + os.sep
        paths = []
        for directory, dirs, files in os.walk(root, onerror=fail, followlinks=False):
            if directory == root_name:
                prefix = b""
            elif directory.startswith(root_prefix):
                prefix = os.fsencode(directory[len(root_prefix):]) + b"/"
            else:
                # Keep the original lexical relative-path check if a walker
                # supplies an unexpected directory spelling.
                relative = Path(directory).relative_to(root)
                prefix = os.fsencode(relative.as_posix()) + b"/" if relative.parts else b""
            paths.extend(prefix + os.fsencode(name) for name in dirs + files)
        return sorted(paths)

    def entry_path(entry):
        return root / os.fsdecode(entry) if os.sep == "/" else entry

    def stamp(info):
        # Reading can change access time; it is not cache content.
        return (info.st_dev, info.st_ino, info.st_mode, info.st_size,
                info.st_mtime_ns, info.st_ctime_ns)

    root_stamp = stamp(root.lstat())
    paths = entries()
    observed = {}
    digest = hashlib.sha256()
    counts = {"files": 0, "directories": 0, "symlinks": 0}
    for entry in paths:
        path = entry_path(entry)
        info = path.lstat()
        observed[entry] = stamp(info)
        relative = entry if os.sep == "/" else os.fsencode(path.relative_to(root).as_posix())
        if stat.S_ISLNK(info.st_mode):
            kind = b"L"
            counts["symlinks"] += 1
            target = os.fsencode(os.readlink(path))
            try:
                resolved = path.resolve(strict=True)
            except (OSError, RuntimeError) as error:
                raise ValueError(f"dangling or cyclic runtime cache symlink: {path}") from error
            if not resolved.is_relative_to(root):
                raise ValueError(f"runtime cache symlink escapes the cache: {path}")
            payload = len(target).to_bytes(8, "big") + target
        elif stat.S_ISDIR(info.st_mode):
            kind = b"D"
            counts["directories"] += 1
            payload = b""
        elif stat.S_ISREG(info.st_mode):
            kind = b"F"
            counts["files"] += 1
            content = hashlib.sha256()
            # Refuse to follow a link or block on a special file replacing
            # this regular file between the directory scan and open.
            fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
            with os.fdopen(fd, "rb") as stream:
                if stamp(os.fstat(stream.fileno())) != observed[entry]:
                    raise ValueError(f"runtime cache changed while opening: {path}")
                for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                    content.update(chunk)
            payload = content.digest()
        else:
            raise ValueError(f"runtime cache contains a special file: {path}")
        digest.update(kind)
        digest.update(len(relative).to_bytes(8, "big"))
        digest.update(relative)
        digest.update(payload)
    # Recheck membership and metadata to catch observed concurrent changes.
    # This remains a snapshot, not a synchronized cache lease.
    if (entries() != paths or stamp(root.lstat()) != root_stamp
            or any(stamp(entry_path(entry).lstat()) != observed[entry] for entry in paths)):
        raise ValueError("runtime cache changed while hashing")
    return {"algorithm": "sha256-framed-type-path-content-link-v1",
            "sha256": digest.hexdigest(), **counts,
            "state": "populated" if counts["files"] or counts["symlinks"] else "empty"}


def revision(value):
    if not re.fullmatch(r"[0-9a-fA-F]{40}", value):
        raise argparse.ArgumentTypeError("provide the full compiler source commit SHA")
    return value.lower()


def existing_file(value):
    path = Path(value).resolve(strict=True)
    if not path.is_file():
        raise argparse.ArgumentTypeError("not a file")
    return path


def existing_directory(value):
    path = Path(value).resolve(strict=True)
    if not path.is_dir():
        raise argparse.ArgumentTypeError("not a directory")
    return path


def existing_runtime_cache(value):
    if Path(value).is_symlink():
        raise argparse.ArgumentTypeError("runtime cache root must not be a symlink")
    return existing_directory(value)


def explicit_native_partition_targets(requested):
    # Restrict the measurement to the unambiguous ASCII native component
    # subset of ParserProofs.CLITargetTriple.parse. Native component spelling
    # is preserved; only Wasm has special aliases (already excluded here).
    # CodegenPhase stores arch-vendor-os in the manifest; the backend plan
    # appends the separate optional osVersion without another hyphen.
    if requested is None:
        return None
    parts = requested.split("-")
    if len(parts) not in (3, 4) or any(
        not re.fullmatch(r"[A-Za-z0-9._+]+", part) for part in parts
    ):
        raise ValueError("explicit serial partition target must have 3 or 4 unambiguous ASCII components")
    manifest_target = "-".join(parts[:3])
    return manifest_target, manifest_target + (parts[3] if len(parts) == 4 else "")


def validate_partition_target(facts, requested, manifest_path, manifest_sha256):
    # Bind the comparison to the same manifest bytes as the artifact snapshot.
    raw = manifest_path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != manifest_sha256:
        raise ValueError("Native partition manifest changed after artifact hashing")
    manifest = decode_receipt(raw)
    target = manifest.get("target") if isinstance(manifest, dict) else None
    if not isinstance(target, str) or not re.fullmatch(r"[A-Za-z0-9._+\-]+", target):
        raise ValueError("missing or unsupported Native partition manifest target")
    expected = explicit_native_partition_targets(requested)
    if expected is None:
        # TargetTriple.hostDefault has no separate OS version. Do not infer
        # the architecture of the compiler executable from Python's process.
        expected = target, target
    if (target, facts["target"]) != expected:
        raise ValueError("Native partition target disagrees with artifact or explicit request")
    return {"manifest_target": target,
            "observed_target": facts["target"],
            "basis": "manifest-and-explicit-request" if requested else "manifest-and-compiler-report"}


def read_serial_partition_plan(path, opt):
    """Observe actual serial partition selection, not only the requested CLI flag."""
    prefix = b"kswiftk-native-partition-plan\t"
    observed = None
    with path.open("rb") as stream:
        for line in stream:
            if line.startswith(prefix):
                if observed is not None:
                    raise ValueError("expected exactly one Native partition plan")
                if len(line) > 4096:
                    raise ValueError("oversized Native partition plan")
                observed = line.removesuffix(b"\n")
    if observed is None:
        raise ValueError("expected exactly one Native partition plan")
    try:
        pairs = [field.split("=", 1) for field in observed.decode("ascii").split("\t")[1:]]
        facts = dict(pairs)
    except (UnicodeError, ValueError) as error:
        raise ValueError("malformed Native partition plan") from error
    expected = {"mode", "target", "opt", "schedule", "bodyWorkers", "functions",
                "primaryObjects", "bodyPartitions", "startupPartitions", "optimizedPartitions",
                "instructionBudget", "totalCost", "maxFunctionCost", "minBucketCost",
                "maxBucketCost", "overBudgetBuckets"}
    if len(pairs) != len(facts) or facts.keys() != expected:
        raise ValueError("incomplete or duplicate Native partition plan fields")
    if (facts["mode"] != "partitioned" or facts["schedule"] != "serial"
            or facts["bodyWorkers"] != "1" or facts["opt"] != opt[1:]
            or facts["primaryObjects"] != "1"
            or not re.fullmatch(r"[A-Za-z0-9.%_+\-]+", facts["target"])):
        raise ValueError("Native serial partition configuration not observed")
    numeric = ("functions", "bodyPartitions", "startupPartitions", "optimizedPartitions",
               "instructionBudget", "maxFunctionCost", "overBudgetBuckets")
    costs = ("totalCost", "minBucketCost", "maxBucketCost")
    if (any(not re.fullmatch(r"[0-9]{1,20}", facts[key]) for key in numeric)
            or any(facts[key] != "overflow" and not re.fullmatch(r"[0-9]{1,20}", facts[key])
                   for key in costs)):
        raise ValueError("invalid Native partition plan counts")
    counts = {key: int(facts[key]) for key in numeric}
    if (counts["functions"] < 1 or counts["bodyPartitions"] < 1
            or counts["instructionBudget"] < 1 or counts["maxFunctionCost"] < 1
            or counts["startupPartitions"] + counts["optimizedPartitions"] != counts["bodyPartitions"]
            or counts["overBudgetBuckets"] > counts["bodyPartitions"]):
        raise ValueError("inconsistent Native partition plan counts")
    return facts


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=existing_file, required=True)
    parser.add_argument("--compiler-revision", type=revision, required=True)
    parser.add_argument("--compiler-build", required=True, help="e.g. release or debug")
    parser.add_argument("--stdlib-root", type=existing_directory, required=True,
                        help="actual compiler resource Stdlib directory")
    parser.add_argument("--lean-library", type=existing_file, required=True)
    parser.add_argument("--package-root", type=existing_directory, required=True)
    parser.add_argument("--output-dir", type=Path, required=True, help="must not exist")
    parser.add_argument("--profile", choices=("full", "minimal"), default="full")
    parser.add_argument("--target", help="Native target triple; default is compiler host")
    frontend = parser.add_mutually_exclusive_group(required=True)
    frontend.add_argument("--jobs", type=positive)
    frontend.add_argument("--cli-default", action="store_true",
                          help="use the packaged Native producer's default CLI flags")
    parser.add_argument("--opt", choices=("O0", "O1", "O2", "O3"), default="O0")
    parser.add_argument("--codegen-parallel", action="store_true")
    parser.add_argument("--codegen-serial-partitions", action="store_true",
                        help="request sequential Native library partitions and record the actual partition plan")
    parser.add_argument("--codegen-jobs", type=positive,
                        help="cap Native function-body workers (requires --jobs and --codegen-parallel)")
    parser.add_argument("--sema-serial", action="store_true")
    parser.add_argument("--no-phase-timing", action="store_true")
    parser.add_argument("--warm-runtime-cache", type=existing_runtime_cache,
                        help="explicitly reuse this existing runtime cache")
    parser.add_argument("--llvm-library", type=existing_file,
                        help="explicit LLVM dynamic library override (otherwise compiler discovery)")
    parser.add_argument("--fixture", type=existing_file,
                        help="measure only stdlib-free KIR emission, not the producer")
    parser.add_argument("--sample-child-rss", action="store_true",
                        help="sample aggregate known-child-tree RSS on supported Linux hosts")
    return parser.parse_args()


def run(args):
    if sys.platform not in ("darwin", "linux"):
        raise ValueError("this recorder supports macOS and Linux")

    sys.dont_write_bytecode = True
    from native_benchmark_resources import SAMPLE_METHOD, SAMPLE_INTERVAL_SECONDS, runner_limits, wait_for_child

    if not os.access(args.compiler, os.X_OK):
        raise ValueError("compiler is not executable")
    if args.target and any(name in args.target.lower() for name in ("wasm", "jvm")):
        raise ValueError("this recorder measures the Native backend")
    if args.codegen_serial_partitions and (args.cli_default or args.fixture
                                           or args.codegen_parallel or args.codegen_jobs is not None):
        raise ValueError("--codegen-serial-partitions requires explicit Native library production without parallel Codegen")
    if args.codegen_serial_partitions:
        explicit_native_partition_targets(args.target)
    if args.codegen_jobs is not None and (args.cli_default or not args.codegen_parallel):
        raise ValueError("--codegen-jobs requires --jobs and --codegen-parallel")
    if args.cli_default and (args.profile != "full" or args.target or args.opt != "O0"
                             or args.codegen_parallel or args.sema_serial or args.fixture):
        raise ValueError("--cli-default models the packaged full Native producer; do not mix overrides")
    if args.output_dir.is_symlink():
        raise ValueError("output directory must not be a symlink")
    output = args.output_dir.resolve()
    if output.is_relative_to(args.stdlib_root):
        raise ValueError("output directory cannot be inside the stdlib resource tree")
    if args.warm_runtime_cache and output.is_relative_to(args.warm_runtime_cache):
        raise ValueError("output directory cannot be inside the warm runtime cache")

    # These identities are explicit caller-supplied compiler inputs; the
    # recorder does not claim to inspect what the dynamic loader resolved.
    provenance = {
        "compiler": file_identity(args.compiler),
        "compiler_revision": args.compiler_revision,
        "compiler_build": args.compiler_build,
        "declared_stdlib_resources": tree_identity(args.stdlib_root),
        "declared_lean_library": file_identity(args.lean_library),
        "package_root": str(args.package_root),
    }
    head = subprocess.run(
        ["git", "-C", str(args.package_root), "rev-parse", "HEAD"],
        capture_output=True, text=True, check=False,
    )
    dirty = subprocess.run(
        ["git", "-C", str(args.package_root), "status", "--porcelain"],
        capture_output=True, text=True, check=False,
    )
    if head.returncode == 0:
        provenance["package_head"] = head.stdout.strip()
    if dirty.returncode == 0:
        provenance["package_dirty"] = bool(dirty.stdout)

    cache = args.warm_runtime_cache or (output / "runtime-cache")
    env = os.environ.copy()
    env["KSWIFTK_PACKAGE_ROOT"] = str(args.package_root)
    env["KSWIFTK_RUNTIME_CACHE_DIR"] = str(cache)
    if args.llvm_library:
        env["KSWIFTK_LLVM_DYLIB"] = str(args.llvm_library)
        provenance["llvm_library_override"] = file_identity(args.llvm_library)
    elif env.get("KSWIFTK_LLVM_DYLIB"):
        # An implicit caller override would make the receipt ambiguous.
        raise ValueError("pass --llvm-library when KSWIFTK_LLVM_DYLIB is set")

    command = [str(args.compiler)]
    if not args.cli_default:
        command += ["--no-incremental", "-" + args.opt, "-Xfrontend", f"jobs={args.jobs}"]
    if not args.no_phase_timing:
        command += ["-Xfrontend", "time-phases"]
    if args.sema_serial:
        command += ["-Xfrontend", "sema-serial"]
    if args.codegen_parallel:
        command += ["-Xfrontend", "codegen-parallel"]
    if args.codegen_serial_partitions:
        command += ["-Xfrontend", "codegen-serial-partitions",
                    "-Xfrontend", "report-native-partition-plan"]
    if args.codegen_jobs is not None:
        command += ["-Xfrontend", f"codegen-jobs={args.codegen_jobs}"]
    if args.target:
        command += ["--target", args.target]

    if args.fixture:
        # Prevent an accidental default stdlib producer on a smoke run.
        env["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] = "1"
        artifact = output / "fixture.kir"
        provenance["fixture"] = file_identity(args.fixture)
        command += ["--no-stdlib", "--emit", "kir", str(args.fixture), "-o", str(artifact)]
    else:
        artifact = output / "KSwiftKStdlib.kklib"
        command += ["--stdlib-only"]
        if not args.cli_default:
            command += ["--profile", args.profile]
        command += ["--emit", "library", "-o", str(artifact)]

    # Record only recognized, numeric compiler controls; never dump the
    # inherited environment or arbitrary values.
    controls = {}
    for key in ("KSWIFTK_KIR_VERIFY", "KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS",
                "KSWIFTK_STDLIB_JOBS", "KSWIFTK_STDLIB_SERIAL", "KSWIFTK_RUNTIME_BUILD_TIMEOUT"):
        value = env.get(key)
        if value is not None:
            controls[key] = value if re.fullmatch(r"[0-9]{1,10}", value) else "non-numeric value set"

    host = {
        "os": platform.system(), "release": platform.release(),
        "arch": platform.machine(), "logical_cpus": os.cpu_count(),
    }
    if sys.platform == "linux":
        # The child inherits this allowed CPU mask. os.cpu_count() alone
        # cannot distinguish taskset/cpuset restrictions on the same host.
        host["cpu_affinity"] = sorted(os.sched_getaffinity(0))

    receipt = {
        "schema": 1,
        "mode": "fixture-no-stdlib" if args.fixture else "stdlib-producer",
        "provenance": provenance,
        "host": host,
        "profile": args.profile if not args.fixture else None,
        "target": args.target or "compiler-host-default",
        "jobs": args.jobs,
        "frontend_jobs_mode": "compiler-default" if args.cli_default else "explicit",
        "opt": args.opt,
        "sema_serial": args.sema_serial,
        "codegen_parallel": args.codegen_parallel,
        "codegen_serial_partitions": args.codegen_serial_partitions,
        # Configured cap, not an observation of actual workers. The independent
        # primary-globals task and KIR-only fixture execution are unchanged.
        "codegen_jobs_requested": args.codegen_jobs,
        "codegen_jobs_effective": (
            min(args.jobs, args.codegen_jobs or args.jobs) if args.codegen_parallel else 1
        ),
        "phase_timing": not args.no_phase_timing,
        "incremental": "compiler-default" if args.cli_default else False,
        "runtime_cache": {"path": str(cache), "mode": "warm-explicit" if args.warm_runtime_cache else "fresh"},
        "compiler_environment_controls": controls,
        "argv": command,
        "runner_limits": runner_limits(output.parent),
        "stdout": "stdout.log",
        "stderr": "stderr.log",
    }

    if args.warm_runtime_cache is not None:
        # A cold/fresh run retains its existing receipt and avoids scanning
        # a newly generated scratch tree. Only explicit warm reuse needs a
        # content identity. Capture it before starting the child timer.
        receipt["runtime_cache"]["initial_identity"] = runtime_cache_identity(cache)

    # Exclusive creation occurs after input validation, before any child
    # execution. Never remove, replace or reuse an output directory.
    output.mkdir(parents=False, exist_ok=False)
    if args.warm_runtime_cache is None:
        cache.mkdir()
    # A hard termination cannot execute finally. Persist the planned inputs
    # before launching the child, explicitly without a successful result or
    # measured process metrics. This write is outside the timing interval.
    receipt.update({
        "receipt_stage": "started",
        "success": False,
        "exit_code": None,
        "artifact_present": False,
        "phase_summary_present": False,
    })
    write_receipt(output, receipt)
    start = time.monotonic()
    returncode = None
    usage = None
    completed_at = None
    aggregate_rss = ({"status": "unavailable", "reason": "producer did not start"}
                     if args.sample_child_rss else {"status": "not-requested"})
    try:
        with (output / "stdout.log").open("wb") as stdout, (output / "stderr.log").open("wb") as stderr:
            # wait4 reports this child, not an aggregate polluted by the git
            # provenance subprocesses. Resource usage covers waited descendants;
            # peak RSS is not the sum of simultaneously live process RSS.
            with subprocess.Popen(command, env=env, stdout=stdout, stderr=stderr) as child:
                status, usage, aggregate_rss, completed_at = wait_for_child(child, args.sample_child_rss)
                returncode = os.waitstatus_to_exitcode(status)
                child.returncode = returncode
    except OSError as error:
        receipt["launch_error"] = str(error)
    finally:
        receipt["wall_seconds"] = (completed_at if completed_at is not None else time.monotonic()) - start
        receipt["exit_code"] = returncode
        receipt["aggregate_child_rss"] = aggregate_rss
        if args.sample_child_rss:
            # Include the sampling configuration in the existing host comparison
            # identity so sampled and unsampled timings are not matched.
            receipt["host"]["aggregate_rss_sampling"] = {
                "method": SAMPLE_METHOD, "interval_seconds": SAMPLE_INTERVAL_SECONDS,
                "status": aggregate_rss["status"],
            }
        if usage is not None:
            receipt["user_cpu_seconds"] = usage.ru_utime
            receipt["system_cpu_seconds"] = usage.ru_stime
            receipt["peak_rss_bytes"] = usage.ru_maxrss * (1 if sys.platform == "darwin" else 1024)
        stderr_path = output / "stderr.log"
        receipt["phase_summary_present"] = False
        if stderr_path.exists():
            with stderr_path.open("rb") as log:
                receipt["phase_summary_present"] = any(b"===== Phase Timing Summary =====" in line for line in log)
        # A header is only a presence signal, not evidence of a complete
        # Native producer measurement. Use the same top-level phase and
        # total validator as the existing matched benchmark comparator.
        # KIR fixture smoke runs deliberately have a shorter phase plan.
        receipt["timing_valid"] = None
        if args.fixture is None and not args.no_phase_timing:
            try:
                read_phases(stderr_path)
                receipt["timing_valid"] = True
            except (ValueError, OSError) as error:
                receipt["timing_valid"] = False
                receipt["timing_validation_error"] = str(error)
        output_file = artifact if args.fixture else artifact / "manifest.json"
        fixture_symlink = args.fixture is not None and output_file.is_symlink()
        receipt["artifact_present"] = not fixture_symlink and output_file.is_file()
        receipt["artifact_nonempty"] = receipt["artifact_present"] and output_file.stat().st_size > 0
        if returncode == 0 and fixture_symlink:
            receipt["artifact_identity_error"] = "fixture output must not be a symlink"
        if not args.fixture:
            receipt["product_validation"] = "not-run"
        if returncode == 0 and receipt["artifact_nonempty"]:
            try:
                if args.fixture:
                    receipt["artifact_identity"] = file_identity(output_file)
                else:
                    snapshot = artifact_tree_identity(artifact)
                    receipt["artifact_tree_identity"] = snapshot
                    # Keep the timing comparator's manifest identity shape.
                    receipt["artifact_identity"] = {
                        "path": str(output_file), "sha256": snapshot["manifest_sha256"]
                    }
            except (OSError, ValueError) as error:
                receipt["artifact_identity_error"] = str(error)
        if args.codegen_serial_partitions and returncode == 0:
            try:
                facts = read_serial_partition_plan(stderr_path, args.opt)
                snapshot = receipt.get("artifact_tree_identity")
                if snapshot is None:
                    raise ValueError("missing artifact snapshot for Native partition target")
                receipt["native_partition_target_validation"] = validate_partition_target(
                    facts, args.target, output_file, snapshot["manifest_sha256"]
                )
                receipt["native_partition_plan"] = facts
            except (ValueError, OSError) as error:
                receipt["native_partition_plan_error"] = str(error)
        receipt["success"] = (
            returncode == 0 and receipt["artifact_nonempty"]
            and "artifact_identity_error" not in receipt
            and (not args.codegen_serial_partitions or "native_partition_plan" in receipt)
            and (args.fixture is not None or "artifact_tree_identity" in receipt)
            and (args.no_phase_timing or receipt["phase_summary_present"])
            and (args.fixture is not None or args.no_phase_timing or receipt["timing_valid"] is True)
        )
        if args.warm_runtime_cache is not None:
            identity = receipt["runtime_cache"]
            identity["final_identity"] = None
            identity["contents_changed"] = None
            try:
                identity["final_identity"] = runtime_cache_identity(cache)
                identity["contents_changed"] = identity["initial_identity"] != identity["final_identity"]
            except (OSError, ValueError) as error:
                identity["final_identity_error"] = str(error)
                receipt["success"] = False
        # Recheck declared inputs after a successful child. Parallel builds
        # may replace resources or executables during the measured run.
        # This receipt work is outside the recorded child wall/CPU timing.
        receipt["input_identity_unchanged"] = None
        if returncode == 0:
            changed = changed_declared_inputs(provenance)
            receipt["input_identity_unchanged"] = not changed
            if changed:
                receipt["changed_declared_inputs"] = changed
                receipt["success"] = False
        receipt["receipt_stage"] = "finalized"
        write_receipt(output, receipt)

    print(f"Benchmark receipt: {output / 'receipt.json'}")
    if returncode is None:
        return 1
    if returncode != 0:
        return returncode if returncode > 0 else 128 - returncode
    return 0 if receipt["success"] else 1


def main():
    try:
        return run(parse_args())
    except (ValueError, OSError) as error:
        print(f"benchmark_native_stdlib: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
