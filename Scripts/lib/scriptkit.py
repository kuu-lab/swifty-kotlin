"""Shared helpers for repository Python tooling under ``Scripts/``."""

from __future__ import annotations

import hashlib
import json
import os
import signal
import subprocess
import time
from pathlib import Path
from typing import Any, Sequence


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: str | Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def write_json(path: str | Path, value: Any) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _signal_process_group(process: subprocess.Popen, sig: signal.Signals) -> None:
    if os.name == "posix":
        try:
            os.killpg(process.pid, sig)
        except ProcessLookupError:
            pass
    else:
        try:
            if sig == signal.SIGTERM:
                process.terminate()
            else:
                process.kill()
        except OSError:
            pass


def run_process(
    command: Sequence[str],
    *,
    timeout: float,
    cwd: str | Path | None = None,
    env: dict[str, str] | None = None,
    stdin_devnull: bool = False,
    stdout_path: str | Path | None = None,
    stderr_path: str | Path | None = None,
    term_grace_seconds: float = 1.0,
) -> dict[str, Any]:
    """Run ``command`` in its own process group and always reap it.

    ``env`` replaces the child environment when given (``None`` inherits).
    ``stdin_devnull`` detaches stdin; otherwise it is inherited. Streams are
    captured as bytes unless ``stdout_path``/``stderr_path`` redirect them to
    files (reported as ``b""``). On timeout the process group is sent SIGTERM
    and given ``term_grace_seconds`` to exit (``0`` escalates to SIGKILL
    immediately), then SIGKILLed. A second ``communicate`` collects the full
    remaining output, so ``stdout``/``stderr`` hold everything produced before
    the kill as well.

    Returns a dict with ``exitCode`` (``None`` on spawn failure or timeout),
    ``timedOut``, ``stdout``/``stderr`` bytes, ``durationSeconds``, the raw
    ``returnCode``, and ``spawnError`` only when the process could not start.
    """
    started = time.monotonic()
    popen_kwargs: dict[str, Any] = {
        "cwd": cwd,
        "env": env,
        "start_new_session": os.name == "posix",
    }
    if stdin_devnull:
        popen_kwargs["stdin"] = subprocess.DEVNULL
    stdout_handle = stderr_handle = None
    try:
        if stdout_path is not None:
            stdout_handle = open(stdout_path, "wb")
            popen_kwargs["stdout"] = stdout_handle
        else:
            popen_kwargs["stdout"] = subprocess.PIPE
        if stderr_path is not None:
            stderr_handle = open(stderr_path, "wb")
            popen_kwargs["stderr"] = stderr_handle
        else:
            popen_kwargs["stderr"] = subprocess.PIPE
    except OSError:
        for handle in (stdout_handle, stderr_handle):
            if handle is not None:
                handle.close()
        raise
    try:
        process = subprocess.Popen(command, **popen_kwargs)
    except OSError as error:
        for handle in (stdout_handle, stderr_handle):
            if handle is not None:
                handle.close()
        return {
            "exitCode": None,
            "timedOut": False,
            "stdout": b"",
            "stderr": b"",
            "durationSeconds": round(time.monotonic() - started, 3),
            "returnCode": None,
            "spawnError": str(error),
        }

    timed_out = False
    stdout = stderr = b""
    try:
        out, err = process.communicate(timeout=timeout)
        stdout, stderr = out or b"", err or b""
    except subprocess.TimeoutExpired:
        timed_out = True
        if term_grace_seconds > 0:
            _signal_process_group(process, signal.SIGTERM)
            try:
                out, err = process.communicate(timeout=term_grace_seconds)
                stdout, stderr = out or b"", err or b""
            except subprocess.TimeoutExpired:
                _signal_process_group(process, signal.SIGKILL)
                out, err = process.communicate()
                stdout, stderr = out or b"", err or b""
        else:
            _signal_process_group(process, signal.SIGKILL)
            out, err = process.communicate()
            stdout, stderr = out or b"", err or b""
    except BaseException:
        _signal_process_group(process, signal.SIGKILL)
        process.wait()
        raise
    finally:
        for handle in (stdout_handle, stderr_handle):
            if handle is not None:
                handle.close()

    return {
        "exitCode": None if timed_out else process.returncode,
        "timedOut": timed_out,
        "stdout": stdout,
        "stderr": stderr,
        "durationSeconds": round(time.monotonic() - started, 3),
        "returnCode": process.returncode,
    }
