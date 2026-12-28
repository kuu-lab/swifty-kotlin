#!/usr/bin/env python3
"""Run Lean regression checks declared in Scripts/lean_checks.tsv."""

from __future__ import annotations

from bisect import bisect_left
from dataclasses import dataclass
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import time

from lean_bindings.RuntimeModules import parse_header_imports

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_MANIFEST = REPO_ROOT / "Scripts" / "lean_checks.tsv"
MODULE_RE = re.compile(r"^\^([A-Za-z_][A-Za-z0-9_]*)\\\.")
# Only bare, anchored ASCII literal prefixes can bypass regex matching.
# Escapes other than the module separator, flags, groups, alternation,
# quantifiers, and anchors in the suffix stay on the regex path.
LITERAL_DISCOVERY_PREFIX_RE = re.compile(r"\^([A-Za-z_][A-Za-z0-9_]*)\\\.([A-Za-z0-9_/]+)\Z")
LOCAL_ORACLE_MODULE_ROOTS = {"ParserProofs", "BackendProofs", "SemaProofs", "KIRProofs"}


@dataclass(frozen=True)
class LeanCheck:
    scope: str
    test_filter: str
    module: str
    oracles: tuple[tuple[str, str], ...] = ()
    env: tuple[tuple[str, str], ...] = ()


@dataclass(frozen=True)
class CheckGroup:
    module: str
    filters: tuple[str, ...]
    oracles: tuple[tuple[str, str], ...]
    env: tuple[tuple[str, str], ...]


def oracle_relative_path(formal_file: str) -> Path:
    path = Path(formal_file)
    if path.is_absolute() or ".." in path.parts or path.suffix != ".lean":
        raise ValueError(f"invalid relative Lean oracle path: {formal_file!r}")
    return path.with_suffix(".json")


def parse_manifest(path: Path = DEFAULT_MANIFEST) -> list[LeanCheck]:
    if not path.is_file():
        raise ValueError(f"Lean check manifest not found: {path}")
    checks: list[LeanCheck] = []
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            raise ValueError(f"{path}:{lineno}: expected '<scope>\\t<filter>'")
        scope, test_filter = parts[0].strip(), parts[1].strip()
        if scope not in ("ffi", "sema"):
            raise ValueError(f"{path}:{lineno}: invalid scope {scope!r} (expected ffi or sema)")
        match = MODULE_RE.match(test_filter)
        if not match:
            raise ValueError(f"{path}:{lineno}: unable to determine test module from filter: {test_filter}")
        module = match.group(1)
        # Dry runs and the Nightly grouped runner must reject malformed rows,
        # rather than silently relying on a later combined-filter invocation.
        try:
            re.compile(test_filter)
        except re.error as exc:
            raise ValueError(f"{path}:{lineno}: invalid test filter: {exc}") from exc
        oracles: list[tuple[str, str]] = []
        env_pairs: list[tuple[str, str]] = []
        bindings: dict[str, tuple[str, str]] = {}
        for attr in parts[2:]:
            attr = attr.strip()
            if not attr:
                continue
            if attr.startswith("oracle="):
                spec = attr[len("oracle="):]
                if ":" not in spec:
                    raise ValueError(f"{path}:{lineno}: invalid oracle spec {attr!r}")
                formal_file, env_var = spec.split(":", 1)
                try:
                    oracle_relative_path(formal_file)
                except ValueError as exc:
                    raise ValueError(f"{path}:{lineno}: {exc}") from exc
                oracles.append((formal_file, env_var))
                key, binding = env_var, ("oracle", formal_file)
            elif attr.startswith("env="):
                spec = attr[len("env="):]
                if "=" not in spec:
                    raise ValueError(f"{path}:{lineno}: invalid env spec {attr!r}")
                key, value = spec.split("=", 1)
                env_pairs.append((key, value))
                binding = ("env", value)
            else:
                raise ValueError(f"{path}:{lineno}: unknown attribute {attr!r}")
            previous = bindings.setdefault(key, binding)
            if previous != binding:
                raise ValueError(f"{path}:{lineno}: conflicting assignments for environment variable {key!r}")
        checks.append(
            LeanCheck(
                scope=scope,
                test_filter=test_filter,
                module=module,
                oracles=tuple(sorted(oracles)),
                env=tuple(sorted(env_pairs)),
            )
        )
    if not checks:
        raise ValueError(f"No Lean regression checks registered in {path}.")
    return checks


def parse_shard_config(
    index_raw: str, count_raw: str
) -> tuple[int, int] | None:
    if not index_raw and not count_raw:
        return None
    if not index_raw or not count_raw:
        raise ValueError(
            "LEAN_CHECK_SHARD_INDEX and LEAN_CHECK_SHARD_COUNT must both be set "
            f"when sharding is enabled (got index='{index_raw}', count='{count_raw}')."
        )
    if not re.fullmatch(r"[1-9][0-9]*", count_raw):
        raise ValueError(f"LEAN_CHECK_SHARD_COUNT must be an integer >= 1 (got: {count_raw}).")
    shard_count = int(count_raw)
    if not re.fullmatch(r"[1-9][0-9]*", index_raw) or not (1 <= int(index_raw) <= shard_count):
        raise ValueError(
            f"LEAN_CHECK_SHARD_INDEX must be an integer between 1 and {shard_count} (got: {index_raw})."
        )
    return int(index_raw), shard_count


def select_checks(
    checks: list[LeanCheck],
    *,
    scope: str = "all",
    modules: set[str] | None = None,
    shard: tuple[int, int] | None = None,
) -> list[LeanCheck]:
    if scope not in ("all", "ffi", "sema"):
        raise ValueError(f"LEAN_CHECK_SCOPE must be all, ffi, or sema (got: {scope}).")
    seen: set[tuple[str, tuple[tuple[str, str], ...], tuple[tuple[str, str], ...]]] = set()
    selected: list[LeanCheck] = []
    for check in checks:
        if scope != "all" and check.scope != scope:
            continue
        if modules is not None and check.module not in modules:
            continue
        dedup_key = (check.test_filter, check.oracles, check.env)
        if dedup_key in seen:
            continue
        seen.add(dedup_key)
        selected.append(check)
    selected.sort(key=lambda c: (c.test_filter, c.module, c.env, c.oracles))
    if shard is not None:
        shard_index, shard_count = shard
        selected = [c for i, c in enumerate(selected) if (i % shard_count) + 1 == shard_index]
    return selected


def group_checks(checks: list[LeanCheck], *, per_module: bool) -> list[CheckGroup]:
    groups: list[tuple[str, tuple[tuple[str, str], ...], dict[str, str], list[str]]] = []
    for check in checks:
        target_module = check.module if per_module else ""
        for mod, env_pairs, oracle_map, filters in groups:
            if mod != target_module or env_pairs != check.env:
                continue
            if any(var in oracle_map and oracle_map[var] != fname for fname, var in check.oracles):
                continue
            for fname, var in check.oracles:
                oracle_map[var] = fname
            filters.append(check.test_filter)
            break
        else:
            oracle_map = {var: fname for fname, var in check.oracles}
            groups.append((target_module, check.env, oracle_map, [check.test_filter]))
    return [
        CheckGroup(
            module=mod,
            filters=tuple(filters),
            oracles=tuple(sorted((fname, var) for var, fname in oracle_map.items())),
            env=env_pairs,
        )
        for mod, env_pairs, oracle_map, filters in groups
    ]


def use_swiftbuild_product(env: dict[str, str]) -> bool:
    build_system = env.get("SWIFT_BUILD_SYSTEM", "")
    if not build_system:
        try:
            proc = subprocess.run(
                ["swift", "test", "--help-hidden"],
                capture_output=True,
                text=True,
                check=False,
            )
        except FileNotFoundError:
            return False
        if "(default: swiftbuild)" in proc.stdout:
            build_system = "swiftbuild"
    return build_system == "swiftbuild"


def resolve_lean_bin(raw_lean: str, initial_cwd: Path) -> str:
    if "/" in raw_lean and not os.path.isabs(raw_lean):
        return str(initial_cwd / raw_lean)
    return raw_lean


def generate_oracles(
    formal_files: set[str],
    *,
    repo_root: Path,
    lean_bin: str,
    work_dir: Path,
    skip_build: bool,
    base_env: dict[str, str],
) -> dict[str, Path]:
    if not formal_files:
        return {}
    lean_env = {**base_env, "LEAN": lean_bin}
    if skip_build and base_env.get("LEAN_CHECK_SKIP_ENUM_GEN") != "1":
        subprocess.run(
            ["bash", "Scripts/build_lean.sh", "--generate-enum-codes"],
            cwd=repo_root,
            env=lean_env,
            check=True,
        )
    lean_parser_dir = repo_root / "Sources" / "LeanParser"
    lean_prefix = subprocess.check_output(
        [lean_bin, "--print-prefix"],
        cwd=lean_parser_dir,
        env=lean_env,
        text=True,
    ).strip()
    lake_bin = str(Path(lean_prefix) / "bin" / "lake")

    oracle_modules: list[str] = []
    formal_dir = repo_root / "Tests" / "Formal"
    if formal_dir.is_dir():
        oracle_modules = list(dict.fromkeys(
            mod for fname in sorted(formal_files)
            for mod in parse_header_imports(str(formal_dir / fname))
            if mod.split(".", 1)[0] in LOCAL_ORACLE_MODULE_ROOTS
        ))

    build_cmd = [lake_bin, "build", *oracle_modules] if oracle_modules else [lake_bin, "build"]
    subprocess.run(build_cmd, cwd=lean_parser_dir, env=lean_env, check=True)

    outputs: dict[str, Path] = {}
    for formal_file in sorted(formal_files):
        out_path = work_dir / oracle_relative_path(formal_file)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        proc = subprocess.run(
            [lake_bin, "env", lean_bin, "--run", f"../../Tests/Formal/{formal_file}"],
            cwd=lean_parser_dir,
            env=lean_env,
            stdout=subprocess.PIPE,
            text=True,
            check=True,
        )
        if not proc.stdout.strip():
            raise ValueError(f"missing or empty Lean oracle: {formal_file}")
        out_path.write_text(proc.stdout, encoding="utf-8")
        outputs[formal_file] = out_path
    return outputs


def verify_discovered_filters(
    checks: list[LeanCheck], *, args: list[str], repo_root: Path, env: dict[str, str],
    per_module: bool = False,
) -> bool:
    # swiftbuild has per-target test products rather than a PackageTests
    # bundle. List each selected product once, just as execution does below.
    if per_module:
        by_module: dict[str, list[LeanCheck]] = {}
        for check in checks:
            by_module.setdefault(check.module, []).append(check)
        for module, module_checks in sorted(by_module.items()):
            if not verify_discovered_filters(
                module_checks, args=args, repo_root=repo_root,
                env={**env, "SWIFT_TEST_PRODUCT": module},
            ):
                return False
        return True
    # A combined filter can pass while an individual filter matches no tests.
    # Verify each original filter against the actual built test bundle.
    started = time.monotonic()
    proc = subprocess.run(
        ["bash", "Scripts/swift_test.sh", *args, "--list-tests"],
        cwd=repo_root,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        check=False,
    )
    elapsed = time.monotonic() - started
    print(f"check_lean: discovery elapsed={elapsed:.2f}s", file=sys.stderr)
    if proc.returncode:
        return False
    tests = proc.stdout.splitlines()
    missing = []
    ordered_tests = None
    for check in checks:
        # Avoid sorting the test list for small discovery checks (including
        # the PR-gate FFI smoke). For larger batches, build it only if an
        # exact literal-prefix filter actually needs it.
        literal = LITERAL_DISCOVERY_PREFIX_RE.fullmatch(check.test_filter) if len(checks) >= 16 else None
        if literal:
            if ordered_tests is None:
                ordered_tests = sorted(tests)
            prefix = literal[1] + "." + literal[2]
            pos = bisect_left(ordered_tests, prefix)
            found = pos < len(ordered_tests) and ordered_tests[pos].startswith(prefix)
        else:
            found = any(map(re.compile(check.test_filter).search, tests))
        if not found:
            missing.append(check.test_filter)
    if missing:
        print("error: built test bundle does not cover these Lean regression filters:", file=sys.stderr)
        for test_filter in missing:
            print(f"  {test_filter}", file=sys.stderr)
        return False
    print(f"check_lean: discovered matches for all {len(checks)} filters", file=sys.stderr)
    return True


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    initial_cwd = Path.cwd()
    env = os.environ.copy()

    manifest_path = Path(env.get("LEAN_CHECKS_MANIFEST", str(DEFAULT_MANIFEST)))
    repo_root = Path(env.get("LEAN_CHECK_REPO_ROOT", str(REPO_ROOT)))
    lean_bin = resolve_lean_bin(env.get("LEAN", "lean"), initial_cwd)
    dry_run = env.get("LEANCHECK_DRY_RUN", "0") == "1"
    scope = env.get("LEAN_CHECK_SCOPE", "all")

    try:
        shard = parse_shard_config(
            env.get("LEAN_CHECK_SHARD_INDEX", ""),
            env.get("LEAN_CHECK_SHARD_COUNT", ""),
        )
        if scope not in ("all", "ffi", "sema"):
            raise ValueError(f"LEAN_CHECK_SCOPE must be all, ffi, or sema (got: {scope}).")
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    try:
        checks = parse_manifest(manifest_path)
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    modules_raw = env.get("LEAN_CHECK_MODULES", "")
    modules = {m.strip() for m in modules_raw.split(",") if m.strip()} if modules_raw else None
    if modules_raw and not modules:
        print("error: LEAN_CHECK_MODULES must contain at least one module", file=sys.stderr)
        return 2
    if modules is not None:
        unknown_modules = modules - {check.module for check in checks}
        if unknown_modules:
            print(f"error: unknown Lean check modules: {', '.join(sorted(unknown_modules))}", file=sys.stderr)
            return 2
    if not any((scope == "all" or check.scope == scope)
               and (modules is None or check.module in modules)
               for check in checks):
        print(f"error: no Lean regression checks selected for scope {scope}", file=sys.stderr)
        return 2
    # An actual shard may be empty; unlike an empty scope/module selection,
    # that is intentional when more shards than checks are configured.
    selected = select_checks(checks, scope=scope, modules=modules, shard=shard)
    per_module = use_swiftbuild_product(env)
    groups = group_checks(selected, per_module=per_module)

    if dry_run:
        for group in groups:
            env_items = [f"{k}={v}" for k, v in group.env] + [
                f"{var}=<oracle:{fname}>" for fname, var in group.oracles
            ]
            print(
                f"group count={len(group.filters)} module={group.module or 'all'} "
                f"env=[{' '.join(env_items)}] extra=[{' '.join(args)}]"
            )
            print(f"  filter={'|'.join(group.filters)}")
        return 0

    skip_build = "--skip-build" in args
    oracle_output = env.get("LEAN_CHECK_WRITE_ORACLES")
    oracle_input = env.get("LEAN_CHECK_READ_ORACLES")
    verify_discovery = env.get("LEAN_CHECK_VERIFY_DISCOVERY") == "1"
    if verify_discovery and not skip_build:
        print("error: LEAN_CHECK_VERIFY_DISCOVERY requires --skip-build", file=sys.stderr)
        return 2
    # A full Nightly bundle can hide an absent manifest row just as the
    # pruned PR FFI bundle can. Oracle-only generation has no Swift consumer.
    if skip_build and not oracle_output and (
        verify_discovery or (scope == "ffi" and "KSWIFTK_CI_TEST_SOURCES_JSON" in env)
    ):
        if not verify_discovered_filters(
            selected, args=args, repo_root=repo_root, env=env, per_module=per_module
        ):
            return 1
    needed_oracles = {fname for group in groups for fname, _ in group.oracles}
    if oracle_output or oracle_input:
        if not skip_build or (oracle_output and oracle_input):
            print("error: oracle artifact mode requires --skip-build and exactly one direction", file=sys.stderr)
            return 2
        head = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=repo_root, text=True,
        ).strip()
    if oracle_output:
        directory = Path(oracle_output)
        directory.mkdir(parents=True, exist_ok=False)
        generate_oracles(needed_oracles, repo_root=repo_root, lean_bin=lean_bin,
                         work_dir=directory, skip_build=True, base_env=env)
        (directory / "commit").write_text(head + "\n", encoding="utf-8")
        return 0
    if not skip_build:
        subprocess.run(
            ["bash", "Scripts/build_lean.sh"],
            cwd=repo_root,
            env={**env, "LEAN": lean_bin},
            check=True,
        )

    with tempfile.TemporaryDirectory(prefix="kswiftk-lean-tests.") as tmp:
        if oracle_input:
            directory = Path(oracle_input).resolve()
            oracle_paths = {fname: directory / oracle_relative_path(fname) for fname in needed_oracles}
            try:
                commit_path = directory / "commit"
                if not stat.S_ISREG(commit_path.stat().st_mode):
                    raise ValueError("expected a regular Lean oracle artifact commit marker")
                if commit_path.read_text(encoding="utf-8").strip() != head:
                    raise ValueError("Lean oracle artifact does not match checkout HEAD")
                for path in oracle_paths.values():
                    if not path.is_file() or not path.read_text(encoding="utf-8").strip():
                        raise ValueError(f"missing or empty Lean oracle: {path}")
            except (OSError, ValueError) as exc:
                print(f"error: {exc}", file=sys.stderr)
                return 1
        else:
            oracle_paths = generate_oracles(
                needed_oracles,
                repo_root=repo_root,
                lean_bin=lean_bin,
                work_dir=Path(tmp),
                skip_build=skip_build,
                base_env=env,
            )
        for group in groups:
            label = f"{group.module or 'all'} ({len(group.filters)} checks)"
            print(f"check_lean: {label}", file=sys.stderr)
            run_env = env.copy()
            run_env.update(group.env)
            for fname, var in group.oracles:
                run_env[var] = str(oracle_paths[fname])
            if per_module and group.module:
                run_env["SWIFT_TEST_PRODUCT"] = group.module
            started = time.monotonic()
            proc = subprocess.run(
                ["bash", "Scripts/swift_test.sh", *args, "--filter", "|".join(group.filters)],
                cwd=repo_root,
                env=run_env,
                check=False,
            )
            elapsed = time.monotonic() - started
            if proc.returncode == 0:
                print(f"check_lean: PASS {label} elapsed={elapsed:.2f}s", file=sys.stderr)
            else:
                print(f"check_lean: FAIL {label} elapsed={elapsed:.2f}s", file=sys.stderr)
                return proc.returncode
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
