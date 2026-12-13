#!/usr/bin/env python3
"""Verify that .github/workflows/ci.yml covers every test target and Lean check."""

from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass
import os
import pathlib
import re
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class MatrixEntry:
    name: str
    test_targets: tuple[str, ...] | None
    lean_check_modules: tuple[str, ...] | None
    shard_index: str | None
    shard_count: str | None
    needs_lean: bool


def parse_package_test_targets(package_swift: str) -> list[str]:
    return re.findall(r'\.testTarget\s*\(\s*name:\s*"([^"]+)"', package_swift)


def _parse_csv(raw: str) -> tuple[str, ...]:
    cleaned = raw.strip().strip('"').strip("'")
    return tuple(item.strip() for item in cleaned.split(",") if item.strip())


def parse_ci_shards(ci_yml: str) -> tuple[list[str], list[MatrixEntry]]:
    standalone_targets: list[str] = []
    matrix_entries: list[MatrixEntry] = []

    for match in re.finditer(r'^\s*KSWIFTK_CI_TEST_TARGETS:\s*([^\n#]+)', ci_yml, re.MULTILINE):
        raw = match.group(1).strip().strip('"').strip("'")
        if not raw or raw == "none" or "${{" in raw:
            continue
        standalone_targets.extend(item.strip() for item in raw.split(",") if item.strip())

    current: dict[str, object] | None = None
    entry_indent: int | None = None

    def flush_entry() -> None:
        nonlocal current, entry_indent
        if current is None:
            return
        has_shard_fields = any(
            current[key] is not None
            for key in ("test_targets", "lean_check_modules", "shard_index", "shard_count")
        )
        if has_shard_fields:
            matrix_entries.append(
                MatrixEntry(
                    name=str(current["name"]),
                    test_targets=current["test_targets"],  # type: ignore[arg-type]
                    lean_check_modules=current["lean_check_modules"],  # type: ignore[arg-type]
                    shard_index=current["shard_index"],  # type: ignore[arg-type]
                    shard_count=current["shard_count"],  # type: ignore[arg-type]
                    needs_lean=bool(current["needs_lean"]),
                )
            )
        current = None
        entry_indent = None

    for line in ci_yml.splitlines():
        code = line.split("#", 1)[0]
        stripped = code.strip()
        if not stripped:
            continue
        indent = len(code) - len(code.lstrip(" "))
        if stripped.startswith("- name:"):
            flush_entry()
            entry_name = stripped.split(":", 1)[1].strip().strip('"').strip("'")
            current = {
                "name": entry_name,
                "test_targets": None,
                "lean_check_modules": None,
                "shard_index": None,
                "shard_count": None,
                "needs_lean": False,
            }
            entry_indent = indent
            continue
        if current is not None and entry_indent is not None:
            if indent <= entry_indent:
                flush_entry()
            elif stripped.startswith("test_targets:"):
                current["test_targets"] = _parse_csv(stripped.split(":", 1)[1])
            elif stripped.startswith("lean_check_modules:"):
                current["lean_check_modules"] = _parse_csv(stripped.split(":", 1)[1])
            elif stripped.startswith("lean_check_shard_index:"):
                current["shard_index"] = stripped.split(":", 1)[1].strip().strip('"').strip("'")
            elif stripped.startswith("lean_check_shard_count:"):
                current["shard_count"] = stripped.split(":", 1)[1].strip().strip('"').strip("'")
            elif stripped.startswith("needs_lean:"):
                raw = stripped.split(":", 1)[1].strip().strip('"').strip("'")
                current["needs_lean"] = raw.lower() == "true"

    flush_entry()
    return standalone_targets, matrix_entries


def discover_lean_check_modules() -> tuple[set[str], set[str]]:
    env = os.environ.copy()
    env["LEANCHECK_DRY_RUN"] = "1"
    env["SWIFT_BUILD_SYSTEM"] = "swiftbuild"
    env.pop("LEAN_CHECK_MODULES", None)
    env.pop("LEAN_CHECK_SHARD_INDEX", None)
    env.pop("LEAN_CHECK_SHARD_COUNT", None)
    env.pop("LEAN_CHECK_SCOPE", None)
    result = subprocess.run(
        ["bash", "Scripts/check_lean.sh", "--skip-build"],
        cwd=REPO_ROOT,
        env=env,
        capture_output=True,
        text=True,
        check=True,
    )
    modules: set[str] = set()
    oracle_modules: set[str] = set()
    for line in result.stdout.splitlines():
        match = re.match(r'^\s*module=(\S+)\s+env=\[(.*?)\]', line)
        if not match:
            continue
        module, env_str = match.group(1), match.group(2)
        modules.add(module)
        if "_ORACLE=" in env_str:
            oracle_modules.add(module)
    return modules, oracle_modules


def find_duplicates(items: list[str]) -> list[str]:
    seen: set[str] = set()
    dups: list[str] = []
    for item in items:
        if item in seen and item not in dups:
            dups.append(item)
        seen.add(item)
    return dups


def validate_ci_shards(
    package_targets: list[str],
    standalone_targets: list[str],
    matrix_entries: list[MatrixEntry],
    required_lean_modules: set[str],
    oracle_modules: set[str],
) -> tuple[list[str], set[str]]:
    errors: list[str] = []

    unsharded_entries: list[MatrixEntry] = []
    sharded_entries: list[tuple[MatrixEntry, int, int]] = []

    for entry in matrix_entries:
        if entry.test_targets is None or entry.lean_check_modules is None:
            errors.append(
                f"CI matrix entry '{entry.name}' must define both test_targets and lean_check_modules"
            )
            continue

        dup_entry_targets = find_duplicates(list(entry.test_targets))
        if dup_entry_targets:
            errors.append(
                f"Duplicate test_targets within CI matrix entry '{entry.name}': {', '.join(dup_entry_targets)}"
            )
        dup_entry_modules = find_duplicates(list(entry.lean_check_modules))
        if dup_entry_modules:
            errors.append(
                f"Duplicate lean_check_modules within CI matrix entry '{entry.name}': {', '.join(dup_entry_modules)}"
            )

        has_index = entry.shard_index is not None and entry.shard_index != ""
        has_count = entry.shard_count is not None and entry.shard_count != ""
        if has_index != has_count:
            errors.append(
                f"CI matrix entry '{entry.name}' must specify both lean_check_shard_index and lean_check_shard_count"
            )
            continue

        if has_index and has_count:
            assert entry.shard_index is not None and entry.shard_count is not None
            if not re.fullmatch(r"[1-9][0-9]*", entry.shard_count):
                errors.append(
                    f"CI matrix entry '{entry.name}' has invalid lean_check_shard_count: {entry.shard_count}"
                )
                continue
            shard_count = int(entry.shard_count)
            if not re.fullmatch(r"[1-9][0-9]*", entry.shard_index):
                errors.append(
                    f"CI matrix entry '{entry.name}' has invalid lean_check_shard_index: {entry.shard_index}"
                )
                continue
            shard_index = int(entry.shard_index)
            if shard_index < 1 or shard_index > shard_count:
                errors.append(
                    f"CI matrix entry '{entry.name}' has lean_check_shard_index={shard_index} "
                    f"out of range 1..{shard_count}"
                )
                continue
            sharded_entries.append((entry, shard_index, shard_count))
        else:
            unsharded_entries.append(entry)

    unsharded_targets: list[str] = list(standalone_targets)
    unsharded_modules: list[str] = []
    for entry in unsharded_entries:
        assert entry.test_targets is not None and entry.lean_check_modules is not None
        unsharded_targets.extend(entry.test_targets)
        unsharded_modules.extend(entry.lean_check_modules)

    dup_built = find_duplicates(unsharded_targets)
    if dup_built:
        errors.append(f"Duplicate CI test targets: {', '.join(dup_built)}")

    dup_lean = find_duplicates(unsharded_modules)
    if dup_lean:
        errors.append(f"Duplicate CI LEAN_CHECK_MODULES entries: {', '.join(dup_lean)}")

    ShardGroupKey = tuple[tuple[str, ...], tuple[str, ...], int]
    shard_groups: dict[ShardGroupKey, list[tuple[MatrixEntry, int]]] = defaultdict(list)
    for entry, shard_index, shard_count in sharded_entries:
        assert entry.test_targets is not None and entry.lean_check_modules is not None
        key: ShardGroupKey = (entry.test_targets, entry.lean_check_modules, shard_count)
        shard_groups[key].append((entry, shard_index))

    unsharded_target_set = set(unsharded_targets)
    unsharded_module_set = set(unsharded_modules)
    target_to_groups: dict[str, list[ShardGroupKey]] = defaultdict(list)
    module_to_groups: dict[str, list[ShardGroupKey]] = defaultdict(list)

    for key in shard_groups:
        group_targets, group_modules, _ = key
        for target in set(group_targets):
            target_to_groups[target].append(key)
        for module in set(group_modules):
            module_to_groups[module].append(key)

    for target, groups in sorted(target_to_groups.items()):
        if target in unsharded_target_set:
            errors.append(f"Mixed sharded and unsharded CI test target: {target}")
        if len(groups) > 1:
            errors.append(f"Conflicting shard configurations for CI test target: {target}")

    for module, groups in sorted(module_to_groups.items()):
        if module in unsharded_module_set:
            errors.append(f"Mixed sharded and unsharded CI LEAN_CHECK_MODULES entry: {module}")
        if len(groups) > 1:
            errors.append(f"Conflicting shard configurations for CI LEAN_CHECK_MODULES entry: {module}")

    for (group_targets, group_modules, shard_count), items in shard_groups.items():
        indices = [idx for _, idx in items]
        dup_indices = find_duplicates([str(idx) for idx in indices])
        if dup_indices:
            errors.append(
                f"Duplicate shard indices for ({','.join(group_targets)} / {','.join(group_modules)}, "
                f"count={shard_count}): {', '.join(dup_indices)}"
            )
        missing_indices = sorted(set(range(1, shard_count + 1)) - set(indices))
        if missing_indices:
            errors.append(
                f"Missing shard indices for ({','.join(group_targets)} / {','.join(group_modules)}, "
                f"count={shard_count}): {', '.join(str(idx) for idx in missing_indices)}"
            )

    all_covered_targets: set[str] = set(unsharded_targets)
    all_covered_modules: set[str] = set(unsharded_modules)
    for group_targets, group_modules, _ in shard_groups:
        all_covered_targets.update(group_targets)
        all_covered_modules.update(group_modules)

    missing_targets = sorted(set(package_targets) - all_covered_targets)
    if missing_targets:
        errors.append(
            f"Package.swift test targets missing from .github/workflows/ci.yml: {', '.join(missing_targets)}"
        )

    extra_targets = sorted(all_covered_targets - set(package_targets))
    if extra_targets:
        errors.append(
            f"Unknown CI test targets not in Package.swift: {', '.join(extra_targets)}"
        )

    missing_lean = sorted(required_lean_modules - all_covered_modules)
    if missing_lean:
        errors.append(
            f"Scripts/lean_checks modules missing from .github/workflows/ci.yml shards: {', '.join(missing_lean)}"
        )

    lean_enabled_modules: set[str] = set()
    lean_disabled_modules: set[str] = set()
    valid_entries = unsharded_entries + [entry for entry, _, _ in sharded_entries]
    for entry in valid_entries:
        assert entry.lean_check_modules is not None
        if entry.needs_lean:
            lean_enabled_modules.update(entry.lean_check_modules)
        else:
            lean_disabled_modules.update(entry.lean_check_modules)

    missing_oracle_lean = sorted((oracle_modules - lean_enabled_modules) | (oracle_modules & lean_disabled_modules))
    if missing_oracle_lean:
        errors.append(
            f"Oracle Lean check modules in shards with needs_lean=false: {', '.join(missing_oracle_lean)}"
        )

    return errors, all_covered_targets


def main() -> int:
    package_swift = (REPO_ROOT / "Package.swift").read_text(encoding="utf-8")
    ci_yml = (REPO_ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8")

    package_targets = parse_package_test_targets(package_swift)
    standalone_targets, matrix_entries = parse_ci_shards(ci_yml)
    required_lean_modules, oracle_modules = discover_lean_check_modules()

    errors, covered_targets = validate_ci_shards(
        package_targets=package_targets,
        standalone_targets=standalone_targets,
        matrix_entries=matrix_entries,
        required_lean_modules=required_lean_modules,
        oracle_modules=oracle_modules,
    )

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1

    print(
        f"CI test shard coverage OK: {len(covered_targets)} test targets, "
        f"{len(required_lean_modules)} Lean check modules "
        f"({len(oracle_modules)} oracle-backed)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
