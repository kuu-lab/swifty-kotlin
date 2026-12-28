#!/usr/bin/env python3
"""Private, opt-in cache for successful stock Kotlin differential reference legs."""
import base64
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import secrets
import shutil
import stat
import sys

FORMAT = 1
MAX_OUTPUT_BYTES = 4 * 1024 * 1024
MAX_ENTRY_BYTES = 6 * 1024 * 1024
FILES = ("reference-compile.out", "reference-compile.err", "reference.stdout", "reference.err")
MARKER = re.compile(rb"^[ \t]*//[ \t]*DIFF_CACHE_REFERENCE[ \t]*$")
# These options can select a different compiler/JVM, inject code, or load
# libraries from elsewhere. Until their complete inputs are represented,
# leave those invocations uncached rather than pretending they are identical.
UNSUPPORTED_ENV = (
    "JAVACMD", "JAVA_OPTS", "KOTLIN_OPTS", "JAVA_TOOL_OPTIONS",
    "_JAVA_OPTIONS", "JDK_JAVA_OPTIONS", "CLASSPATH", "KOTLIN_RUNNER",
    "BASH_ENV", "ENV", "LD_PRELOAD", "LD_LIBRARY_PATH",
    "DYLD_INSERT_LIBRARIES", "DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH",
)
KEY_RE = re.compile(r"[0-9a-f]{64}")


def require(condition):
    if not condition:
        raise ValueError("ineligible or invalid reference cache entry")


def _unique_object(pairs):
    # JSON object names must be unambiguous at every receipt level. The
    # default decoder silently keeps the last occurrence of duplicate keys.
    result = {}
    for name, value in pairs:
        require(name not in result)
        result[name] = value
    return result


def executable(command):
    resolved = shutil.which(command)
    require(resolved is not None)
    path = Path(resolved).resolve(strict=True)
    require(path.is_file())
    return path


def field(digest, value):
    if isinstance(value, str):
        value = os.fsencode(value)
    digest.update(len(value).to_bytes(8, "big"))
    digest.update(value)


def hash_file(digest, path):
    # Include metadata that affects executability; ordinary timestamps are
    # checked for changes during hashing but aren't part of the content key.
    with path.open("rb") as handle:
        before = os.fstat(handle.fileno())
        require(stat.S_ISREG(before.st_mode))
        field(digest, str(stat.S_IMODE(before.st_mode)))
        field(digest, str(before.st_size))
        # Bound temporary read buffers without changing the complete digest.
        while chunk := handle.read(256 * 1024):
            digest.update(chunk)
        after = os.fstat(handle.fileno())
        require((before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns, before.st_ctime_ns)
                == (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns, after.st_ctime_ns))


def hash_tree(digest, root):
    field(digest, str(root))
    # File symlinks within the distribution include the real path and target
    # bytes. External targets, directory symlinks and special files are
    # unsupported: never read unrelated host files for a cache key.
    def walk_error(error):
        raise error

    for directory, dirs, files in os.walk(root, followlinks=False, onerror=walk_error):
        dirs.sort()
        for name in dirs:
            child = Path(directory) / name
            require(not child.is_symlink())
            field(digest, "directory")
            field(digest, str(child.relative_to(root)))
        for name in sorted(files):
            child = Path(directory) / name
            real = child.resolve(strict=True)
            real.relative_to(root)
            require(real.is_file())
            field(digest, "file")
            field(digest, str(child.relative_to(root)))
            field(digest, str(real))
            hash_file(digest, real)


def reference_key(root, source, kotlinc, java, timeout, compile_timeout, run_timeout):
    source_argument = source
    root = Path(root).resolve(strict=True)
    source = Path(source).resolve(strict=True)
    # Only explicitly opted-in repository fixtures are eligible. Never cache
    # arbitrary files supplied on the command line or compiler-failure cases.
    relative = source.relative_to(root / "Scripts" / "diff_cases")
    require(source.suffix == ".kt" and "compile_fail" not in relative.parts)
    source_bytes = source.read_bytes()
    lines = source_bytes.splitlines()
    require(sum(bool(MARKER.fullmatch(line)) for line in lines) == 1)
    require(any(MARKER.fullmatch(line) for line in lines[:8]))
    require(not any(re.match(rb"^[ \t]*//[ \t]*(?:XFAIL:|DIFF_EXPECT_EXIT\b|DIFF_JVM_RUNTIME_PARITY:)", line)
                    for line in lines))
    require(not any(os.environ.get(name) for name in UNSUPPORTED_ENV))
    stock = executable(kotlinc)
    runtime = executable(java)
    kotlin_home = stock.parent.parent
    java_home = runtime.parent.parent
    require(stock.name == "kotlinc" and stock.parent.name == "bin")
    require((kotlin_home / "lib" / "kotlin-compiler.jar").is_file())
    require(runtime.name == "java" and runtime.parent.name == "bin")
    require((java_home / "release").is_file() and (java_home / "lib" / "modules").is_file())
    if os.environ.get("KOTLIN_HOME"):
        require(Path(os.environ["KOTLIN_HOME"]).resolve(strict=True) == kotlin_home)
    # The launcher uses JAVA_HOME/bin/java or java on PATH. A distinct
    # compiler JVM (or a launcher wrapper) is intentionally not supported.
    compiler_java = (Path(os.environ["JAVA_HOME"]) / "bin" / "java").resolve(strict=True) \
        if os.environ.get("JAVA_HOME") else executable("java")
    require(compiler_java == runtime)

    digest = hashlib.sha256()
    field(digest, f"reference-cache-v{FORMAT}")
    # Changes to the harness/helper are part of the key, including defaults.
    hash_file(digest, root / "Scripts" / "diff_kotlinc.sh")
    hash_file(digest, Path(__file__).resolve())
    for value in (source_argument, str(source), str(Path.cwd()), kotlinc, java, str(stock), str(runtime),
                  "-Xcontext-parameters", "-include-runtime", compile_timeout,
                  run_timeout, "-cp", "Main-Class", platform.system(), platform.release(),
                  platform.machine(), platform.libc_ver()[0], platform.libc_ver()[1]):
        field(digest, value)
    field(digest, source_bytes)
    for name in ("LANG", "LC_ALL", "LC_CTYPE", "LC_MESSAGES", "LC_COLLATE",
                 "LC_NUMERIC", "LC_TIME", "TZ", "TZDIR", "TMPDIR", "PATH"):
        # Only the digest is stored; no environment values or credentials
        # are written to the cache. The fixture contract forbids external
        # observable inputs (including environment, locale, clock and files).
        field(digest, name)
        field(digest, os.environ.get(name, ""))
    if timeout:
        path = executable(timeout)
        field(digest, str(path))
        hash_file(digest, path)
    else:
        field(digest, "no-timeout")
    bash = executable("bash")
    field(digest, str(bash))
    hash_file(digest, bash)
    hash_tree(digest, kotlin_home)
    hash_tree(digest, java_home)
    return digest.hexdigest()


def open_cache(root):
    root = Path(root)
    root.mkdir(mode=0o700, exist_ok=True)
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(fd)
        require(info.st_uid == os.getuid() and not (stat.S_IMODE(info.st_mode) & 0o077))
    except Exception:
        os.close(fd)
        raise
    return fd


def key_name(key):
    require(KEY_RE.fullmatch(key) is not None)
    return key + ".json"


def get(root, key, case_dir):
    name = key_name(key)
    fd = open_cache(root)
    try:
        entry_fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        with os.fdopen(entry_fd, "rb") as handle:
            info = os.fstat(handle.fileno())
            require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid())
            require(not (stat.S_IMODE(info.st_mode) & 0o077))
            require(info.st_size <= MAX_ENTRY_BYTES)
            raw = handle.read(MAX_ENTRY_BYTES + 1)
        require(len(raw) <= MAX_ENTRY_BYTES)
        entry = json.loads(raw, object_pairs_hook=_unique_object)
        require(isinstance(entry, dict) and entry.keys() == {"format", "key", "compile", "run", "files"})
        require(type(entry["format"]) is int and entry["format"] == FORMAT and entry["key"] == key)
        require(type(entry["compile"]) is int and entry["compile"] == 0)
        require(type(entry["run"]) is int and entry["run"] == 0)
        require(isinstance(entry["files"], dict) and entry["files"].keys() == set(FILES))
        contents = {}
        for name in FILES:
            record = entry["files"][name]
            require(isinstance(record, dict) and record.keys() == {"sha256", "base64"})
            data = base64.b64decode(record["base64"], validate=True)
            require(hashlib.sha256(data).hexdigest() == record["sha256"])
            contents[name] = data
        require(sum(map(len, contents.values())) <= MAX_OUTPUT_BYTES)
        # Validate every payload before restoring any. Only these reference
        # files are materialized; no compiled jar or candidate result is cached.
        for name, data in contents.items():
            (Path(case_dir) / name).write_bytes(data)
    finally:
        os.close(fd)


def put(root, key, case_dir):
    name = key_name(key)
    contents = {}
    total = 0
    for filename in FILES:
        with (Path(case_dir) / filename).open("rb") as handle:
            # Read at most the remaining shared budget and one overflow byte.
            data = handle.read(MAX_OUTPUT_BYTES - total + 1)
        total += len(data)
        require(total <= MAX_OUTPUT_BYTES)
        contents[filename] = {"sha256": hashlib.sha256(data).hexdigest(),
                              "base64": base64.b64encode(data).decode("ascii")}
    entry = {"format": FORMAT, "key": key, "compile": 0, "run": 0, "files": contents}
    encoded = json.dumps(entry, separators=(",", ":")).encode("ascii")
    require(len(encoded) <= MAX_ENTRY_BYTES)
    fd = open_cache(root)
    temp = ".tmp-" + secrets.token_hex(16)
    try:
        out = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                      0o600, dir_fd=fd)
        with os.fdopen(out, "wb") as handle:
            handle.write(encoded)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp, name, src_dir_fd=fd, dst_dir_fd=fd)
    finally:
        try:
            os.unlink(temp, dir_fd=fd)
        except FileNotFoundError:
            pass
        os.close(fd)


def main(args):
    # A cache miss, unsupported environment, invalid entry, or I/O failure
    # is not a test result. The shell always reruns the reference on a miss.
    try:
        command = args[0]
        if command == "key":
            print(reference_key(*args[1:]))
        elif command == "get":
            get(*args[1:])
        elif command == "put":
            put(*args[1:])
        else:
            return 1
    except (OSError, ValueError, RuntimeError, TypeError, KeyError, IndexError):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
