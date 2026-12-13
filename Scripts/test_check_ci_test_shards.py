#!/usr/bin/env python3
"""Unit tests for Scripts/check_ci_test_shards.py."""

from __future__ import annotations

import pathlib
import sys
import unittest

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import check_ci_test_shards as shards


PACKAGE_TARGETS = ["RuntimeTests", "CompilerBackendTests", "CompilerCoreSemaTests", "CompilerCoreFrontendTests"]
REQUIRED_LEAN_MODULES = {"CompilerBackendTests", "CompilerCoreSemaTests", "CompilerCoreFrontendTests"}
ORACLE_MODULES = {"CompilerCoreFrontendTests"}


def _validate_yaml(ci_yml: str) -> list[str]:
    standalone, entries = shards.parse_ci_shards(ci_yml)
    errors, _ = shards.validate_ci_shards(
        package_targets=PACKAGE_TARGETS,
        standalone_targets=standalone,
        matrix_entries=entries,
        required_lean_modules=REQUIRED_LEAN_MODULES,
        oracle_modules=ORACLE_MODULES,
    )
    return errors


class CheckCITestShardsTests(unittest.TestCase):
    def test_valid_three_way_sema_sharding(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests (1/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "1"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Sema tests (2/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "2"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Sema tests (3/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "3"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Frontend tests
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            needs_lean: true
"""
        self.assertEqual(_validate_yaml(ci_yml), [])

    def test_missing_shard_index_fails(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests (1/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "1"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Sema tests (2/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "2"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Frontend tests
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            needs_lean: true
"""
        errors = _validate_yaml(ci_yml)
        self.assertTrue(any("Missing shard indices" in e and "3" in e for e in errors), errors)

    def test_duplicate_shard_index_fails(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests (1/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "1"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Sema tests (1/3 dup)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "1"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Sema tests (2/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "2"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Sema tests (3/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "3"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Frontend tests
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            needs_lean: true
"""
        errors = _validate_yaml(ci_yml)
        self.assertTrue(any("Duplicate shard indices" in e and "1" in e for e in errors), errors)

    def test_mixed_sharded_and_unsharded_module_fails(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests (unsharded)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            needs_lean: false
          - name: Sema tests (1/2)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "1"
            lean_check_shard_count: "2"
            needs_lean: false
          - name: Sema tests (2/2)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "2"
            lean_check_shard_count: "2"
            needs_lean: false
          - name: Frontend tests
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            needs_lean: true
"""
        errors = _validate_yaml(ci_yml)
        self.assertTrue(any("Mixed sharded and unsharded CI test target" in e for e in errors), errors)
        self.assertTrue(any("Mixed sharded and unsharded CI LEAN_CHECK_MODULES" in e for e in errors), errors)

    def test_duplicate_unsharded_still_fails(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests 1
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Backend tests 2
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            needs_lean: false
          - name: Frontend tests
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            needs_lean: true
"""
        errors = _validate_yaml(ci_yml)
        self.assertTrue(any("Duplicate CI test targets" in e for e in errors), errors)
        self.assertTrue(any("Duplicate CI LEAN_CHECK_MODULES" in e for e in errors), errors)

    def test_conflicting_shard_count_fails(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests (1/2)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "1"
            lean_check_shard_count: "2"
            needs_lean: false
          - name: Sema tests (2/3)
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "2"
            lean_check_shard_count: "3"
            needs_lean: false
          - name: Frontend tests
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            needs_lean: true
"""
        errors = _validate_yaml(ci_yml)
        self.assertTrue(any("Conflicting shard configurations" in e for e in errors), errors)

    def test_partial_shard_fields_fail(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            lean_check_shard_index: "1"
            needs_lean: false
          - name: Frontend tests
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            needs_lean: true
"""
        errors = _validate_yaml(ci_yml)
        self.assertTrue(any("must specify both lean_check_shard_index and lean_check_shard_count" in e for e in errors), errors)

    def test_oracle_module_needs_lean_on_all_shards(self) -> None:
        ci_yml = """
jobs:
  runtime-tests:
    env:
      KSWIFTK_CI_TEST_TARGETS: RuntimeTests
  swift-tests:
    strategy:
      matrix:
        include:
          - name: Backend tests
            test_targets: CompilerBackendTests
            lean_check_modules: CompilerBackendTests
            needs_lean: false
          - name: Sema tests
            test_targets: CompilerCoreSemaTests
            lean_check_modules: CompilerCoreSemaTests
            needs_lean: false
          - name: Frontend tests (1/2)
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            lean_check_shard_index: "1"
            lean_check_shard_count: "2"
            needs_lean: true
          - name: Frontend tests (2/2)
            test_targets: CompilerCoreFrontendTests
            lean_check_modules: CompilerCoreFrontendTests
            lean_check_shard_index: "2"
            lean_check_shard_count: "2"
            needs_lean: false
"""
        errors = _validate_yaml(ci_yml)
        self.assertTrue(any("Oracle Lean check modules in shards with needs_lean=false" in e for e in errors), errors)


if __name__ == "__main__":
    unittest.main()
