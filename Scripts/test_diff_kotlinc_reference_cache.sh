#!/usr/bin/env bash
# Real differential runner control flow with fake tools; no compiler build.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$scripts" <<'PY'
import base64
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
# Verify the exact file metadata/content framing independently of the
# cache-key helper's own source hash and fake compiler/backend execution.
import hashlib, stat, tracemalloc
from unittest.mock import patch
sys.path.insert(0,str(scripts))
from diff_oracle_cache import hash_file

def expected_prefix(path):
    info=path.stat()
    digest=hashlib.sha256()
    for text in (str(stat.S_IMODE(info.st_mode)),str(info.st_size)):
        value=os.fsencode(text)
        digest.update(len(value).to_bytes(8,"big"));digest.update(value)
    return digest

with tempfile.TemporaryDirectory(prefix="kswiftk-oracle-hash-test.") as tmp:
    path=Path(tmp)/"input"
    chunk=256*1024
    for size in (0,1,chunk-1,chunk,chunk+1,2*chunk+17,1024*1024+3):
        data=(bytes(range(256))*((size+255)//256))[:size]
        path.write_bytes(data)
        for mode in (0o600,0o700):
            path.chmod(mode)
            expected=expected_prefix(path);expected.update(data)
            digest=hashlib.sha256();hash_file(digest,path)
            assert digest.hexdigest()==expected.hexdigest()
    size=8*1024*1024+7
    with path.open("wb") as handle:handle.truncate(size)
    expected=expected_prefix(path)
    for _ in range(size//chunk):expected.update(b"\0"*chunk)
    expected.update(b"\0"*(size%chunk))
    digest=hashlib.sha256()
    tracemalloc.start()
    hash_file(digest,path)
    _,peak=tracemalloc.get_traced_memory()
    tracemalloc.stop()
    assert digest.hexdigest()==expected.hexdigest()
    assert peak<1024*1024,peak
    # Changes while reading remain rejected by the original final fstat.
    real_open=Path.open
    class MutatingStream:
        def __init__(self,stream):
            self.stream=stream
            self.changed=False
        def __enter__(self):return self
        def __exit__(self,*exc):self.stream.close()
        def fileno(self):return self.stream.fileno()
        def read(self,size):
            data=self.stream.read(size)
            if data and not self.changed:
                self.changed=True
                with real_open(path,"ab") as out:out.write(b"changed")
            return data
    def mutating_open(file,*args,**kwargs):
        stream=real_open(file,*args,**kwargs)
        return MutatingStream(stream) if file==path else stream
    with patch.object(Path,"open",mutating_open):
        try:hash_file(hashlib.sha256(),path)
        except ValueError as error:assert str(error)=="ineligible or invalid reference cache entry"
        else:raise AssertionError("accepted file changed during hashing")
print("PASS exact hash framing, complete sparse input, bounded read allocation and mutation recheck")

with tempfile.TemporaryDirectory(prefix="kswiftk-oracle-cache-test.") as tmp:
    root = Path(tmp)
    repo = root / "repo"
    cases = repo / "Scripts/diff_cases"
    cases.mkdir(parents=True)
    for name in ("diff_kotlinc.sh", "diff_oracle_cache.py"):
        shutil.copyfile(scripts / name, repo / "Scripts" / name)
    fixture = cases / "stable.kt"
    original = "// DIFF_CACHE_REFERENCE\n// DIFF_JVM\n// DIFF_WASM\nfun main() { println(\"stable\") }\n"
    fixture.write_text(original)
    trace = root / "trace"
    cache = root / "private-cache"
    kotlin = root / "kotlin"
    jdk = root / "jdk"
    for directory in (kotlin / "bin", kotlin / "lib", jdk / "bin", jdk / "lib"):
        directory.mkdir(parents=True)
    (kotlin / "lib/kotlin-compiler.jar").write_bytes(b"mock compiler")
    (jdk / "release").write_text("JAVA_VERSION=mock\n")
    (jdk / "lib/modules").write_bytes(b"mock runtime")
    stock = kotlin / "bin/kotlinc"
    java = jdk / "bin/java"
    candidate = root / "kswiftc"
    wasm_runner = root / "wasmtime"
    common = '''#!/usr/bin/env python3
import os, sys, zipfile
from pathlib import Path
def record(label):
    with open(os.environ["TRACE"], "a") as f:
        f.write(label + "\\n")
def jar(path):
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\\nMain-Class: StableKt\\n\\n")
        archive.writestr("StableKt.class", b"mock") # Java is mocked
'''
    stock.write_text(common + '''
record("reference-compile")
if os.environ.get("FAIL_REFERENCE"):
    sys.exit(1)
jar(sys.argv[sys.argv.index("-d") + 1])
print("reference compile log")
print("reference compile note", file=sys.stderr)
''')
    java.write_text(common + '''
reference = "reference.jar" in sys.argv[sys.argv.index("-cp") + 1]
record("reference-run" if reference else "candidate-run")
if reference:
    sys.stdout.buffer.write(b"stable\\r\\n")
    print("reference stderr", file=sys.stderr)
else:
    print("wrong" if os.environ.get("FAIL_CANDIDATE") else "stable")
''')
    candidate.write_text(common + '''
record("candidate-compile")
dest = Path(sys.argv[sys.argv.index("-o") + 1])
if dest.suffix == ".jar":
    jar(dest)
elif dest.suffix == ".wasm":
    dest.write_bytes(b"mock wasm")
else:
    dest.write_text("#!/usr/bin/env python3\\nimport os\\nwith open(os.environ['TRACE'], 'a') as f: f.write('candidate-run\\\\n')\\nprint('wrong' if os.environ.get('FAIL_CANDIDATE') else 'stable')\\n")
    dest.chmod(0o700)
''')
    wasm_runner.write_text(common + '''
record("candidate-run")
print("wrong" if os.environ.get("FAIL_CANDIDATE") else "stable")
''')
    for tool in (stock, java, candidate, wasm_runner):
        tool.chmod(0o700)
    stdlib = root / "stdlib.jar"
    stdlib.write_bytes(b"mock jar")
    wasm = root / "wasm.kklib"
    wasm.mkdir()
    (wasm / "inline").mkdir()
    (wasm / "metadata.bin").write_bytes(b"kklib-metadata-v3\n" + struct.pack("<IIIII", 0, 1, 4, 80, 0))
    (wasm / "bundled-members.bin").write_bytes(b"KKMI" + struct.pack("<II", 2, 0))
    (wasm / "manifest.json").write_text(json.dumps({
        "formatVersion": 2, "target": "wasm32-unknown-wasi",
        "sourceVarargStorageABI": "array-v1",
        "libraryKind": "stdlib", "moduleName": "stdlib",
        "stdlibManifestHash": "mock", "inlineKIRDir": "inline",
        "bundledMemberIndex": "bundled-members.bin",
    }))
    env = {k: v for k, v in os.environ.items() if not (
        k.startswith(("DIFF_", "KOTLINC_", "JAVA_", "KOTLIN_", "DYLD_", "LD_"))
        or k in ("KSWIFTC", "KOTLINC", "JAVA_BIN", "JAVACMD", "JDK_JAVA_OPTIONS",
                 "_JAVA_OPTIONS", "KOTLIN_HOME", "CLASSPATH", "BASH_ENV", "ENV")
    )}
    env.update(KOTLINC=str(stock), JAVA_BIN=str(java), JAVA_HOME=str(jdk),
               KSWIFTC=str(candidate), TRACE=str(trace), DIFF_ORACLE_CACHE_DIR=str(cache),
               DIFF_JVM_STDLIB_JAR=str(stdlib), DIFF_WASM_STDLIB=str(wasm),
               DIFF_ENGINE="wasmtime", WASMTIME_BIN=str(wasm_runner))

    def run(backend="native", expected=0, ref=True, **changes):
        trace.write_text("")
        current = dict(env, DIFF_BACKEND=backend,
                       DIFF_NATIVE_STDLIB_MODE="source" if backend == "native" else "artifact",
                       **changes)
        result = subprocess.run(["bash", str(repo / "Scripts/diff_kotlinc.sh"), str(fixture)],
                                cwd=repo, env=current, capture_output=True, text=True)
        observed = trace.read_text().splitlines()
        assert result.returncode == expected, (result.stdout, result.stderr, observed)
        assert observed.count("reference-compile") == int(ref), observed
        assert observed.count("reference-run") == int(ref and not changes.get("FAIL_REFERENCE")), observed
        assert observed.count("candidate-compile") == 1, observed
        assert observed.count("candidate-run") == 1, observed

    run()
    entries = list(cache.glob("*.json"))
    assert len(entries) == 1
    entry = json.loads(entries[0].read_text())
    assert entry["compile"] == entry["run"] == 0
    assert set(entry["files"]) == {"reference-compile.out", "reference-compile.err", "reference.stdout", "reference.err"}
    assert base64.b64decode(entry["files"]["reference.stdout"]["base64"]) == b"stable\r\n"
    assert base64.b64decode(entry["files"]["reference.err"]["base64"]) == b"reference stderr\n"
    assert all(path.suffix == ".json" for path in cache.iterdir())
    run(ref=False)
    run(ref=False, DIFF_PARALLEL_NATIVE_COMPILE="1")
    run("jvm", ref=False)
    run("wasm", ref=False)
    run(expected=1, ref=False, FAIL_CANDIDATE="1")
    print("PASS cold/warm/native parallel/JVM/Wasm and candidate failure on hit")

    entry["files"]["reference.stdout"]["base64"] = "d3Jvbmc="
    entries[0].write_text(json.dumps(entry))
    run()
    run(ref=False)
    print("PASS corrupted reference misses, recomputes and restores")
    # The schema checks must see unique decoded JSON field names, rather
    # than accidentally validating the final occurrence of an ambiguous
    # object. Each malformed receipt is a cache miss, with no direct restore.
    from diff_oracle_cache import FILES, get
    current = entries[0].read_bytes()
    variants = {
        "top-level": (b'"format":1', b'"format":999,"format":1'),
        "equal duplicate": (b'"format":1', b'"format":1,"format":1'),
        "payload": (b'"sha256":', b'"sha256":"bad","sha256":'),
        "file record": (b'"reference-compile.out":', b'"reference-compile.out":null,"reference-compile.out":'),
        "escaped decoded name": (b'"format":1', b'"\\u0066ormat":999,"format":1'),
    }
    direct = root / "duplicate-restore"
    direct.mkdir()
    for title, (needle, replacement) in variants.items():
        malformed = current.replace(needle, replacement, 1)
        assert malformed != current, title
        entries[0].write_bytes(malformed)
        for name in FILES:
            (direct / name).write_bytes(b"untouched")
        try:
            get(cache, entries[0].stem, direct)
        except ValueError:
            pass
        else:
            raise AssertionError("ambiguous reference receipt accepted: " + title)
        assert all((direct / name).read_bytes() == b"untouched" for name in FILES), title
        run()
        run(ref=False)
        assert entries[0].read_bytes() == current, title
    # A uniquely named escaped key retains the exact same decoded schema.
    unique_escaped = current.replace(b'"format":1', b'"\\u0066ormat":1', 1)
    assert unique_escaped != current
    entries[0].write_bytes(unique_escaped)
    get(cache, entries[0].stem, direct)
    run(ref=False)
    entries[0].write_bytes(current)
    print("PASS duplicate decoded receipt keys miss before restore; unique escapes remain valid")


    fixture.write_text(original + "// changed source\n")
    run()
    run(ref=False)
    (kotlin / "lib/kotlin-compiler.jar").write_bytes(b"changed compiler")
    run()
    run(ref=False)
    (jdk / "lib/modules").write_bytes(b"changed runtime")
    run()
    run(ref=False)
    run(DIFF_RUN_TIMEOUT="31")
    run(ref=False, DIFF_RUN_TIMEOUT="31")
    print("PASS source/compiler/runtime/timeout invalidation")

    run(JAVA_OPTS="-Xmx1g")
    run(JAVA_OPTS="-Xmx1g")
    fixture.write_text(original.replace("// DIFF_CACHE_REFERENCE\n", ""))
    run()
    run()
    fixture.write_text(original + "// failed reference\n")
    count = len(list(cache.glob("*.json")))
    run(expected=1, FAIL_REFERENCE="1")
    assert len(list(cache.glob("*.json"))) == count
    run()
    run(ref=False)
    print("PASS unsupported environment/unmarked/failed reference remain uncached")

    def key_for(path):
        return subprocess.run([sys.executable, str(repo / "Scripts/diff_oracle_cache.py"),
                               "key", str(repo), str(path), str(stock), str(java),
                               "", "180", "30"], cwd=repo, env=env, capture_output=True)

    for marker in ("// XFAIL: example", "// DIFF_EXPECT_EXIT: 3",
                   "// DIFF_JVM_RUNTIME_PARITY: official-class"):
        fixture.write_text(original + marker + "\n")
        assert key_for(fixture).returncode != 0
    rejected = cases / "compile_fail/bad.kt"
    rejected.parent.mkdir()
    rejected.write_text(original)
    assert key_for(rejected).returncode != 0
    print("PASS XFAIL, nonzero exit, strict JVM runtime parity, compile_fail excluded")

    fixture.write_text(original)
    assert key_for(fixture).returncode == 0
    outside = root / "outside.txt"
    outside.write_text("not a toolchain input")
    link = kotlin / "lib" / "external"
    link.symlink_to(outside)
    assert key_for(fixture).returncode != 0
    link.unlink()
    print("PASS external toolchain symlink is ineligible")
PY

# The combined output cap is shared by all four files. Accepted bytes
# serialize exactly; an overflow must not create a cache or temporary entry.
python3 - "$scripts" <<'PYBUDGET'
import base64, hashlib, json, os, pathlib, sys, tempfile
from unittest.mock import patch
sys.path.insert(0,sys.argv[1])
from diff_oracle_cache import FILES, MAX_OUTPUT_BYTES, put, get
with tempfile.TemporaryDirectory(prefix="kswiftk-oracle-output-budget.") as tmp:
    root=pathlib.Path(tmp)
    case=root/"case";case.mkdir()
    cache=root/"cache"
    restored=root/"restored";restored.mkdir()
    key="a"*64
    chunk=MAX_OUTPUT_BYTES//4
    sizes=(chunk,chunk,2*chunk,0)
    for name,size in zip(FILES,sizes):
        (case/name).write_bytes(b"x"*size)
    calls=[]
    original_open=pathlib.Path.open
    class Observed:
        def __init__(self,stream):self.stream=stream
        def __enter__(self):return self
        def __exit__(self,*exc):self.stream.close()
        def read(self,size):
            calls.append(size)
            return self.stream.read(size)
    def observed_open(path,*args,**kwargs):
        stream=original_open(path,*args,**kwargs)
        return Observed(stream) if path.parent==case and path.name in FILES else stream
    with patch.object(pathlib.Path,"open",observed_open):
        put(cache,key,case)
    assert calls==[MAX_OUTPUT_BYTES+1,3*chunk+1,2*chunk+1,1],calls
    expected={"format":1,"key":key,"compile":0,"run":0,"files":{}}
    for name,size in zip(FILES,sizes):
        data=b"x"*size
        expected["files"][name]={"sha256":hashlib.sha256(data).hexdigest(),
                                "base64":base64.b64encode(data).decode("ascii")}
    entry=cache/(key+".json")
    assert entry.read_bytes()==json.dumps(expected,separators=(",",":")).encode("ascii")
    get(cache,key,restored)
    assert all((case/name).read_bytes()==(restored/name).read_bytes() for name in FILES)
    # The sentinel byte alone distinguishes an exact-cap valid entry from
    # overflow. Never touch an existing valid receipt on any rejected put.
    (case/FILES[-1]).write_bytes(b"overflow")
    previous=entry.read_bytes()
    calls.clear()
    with patch.object(pathlib.Path,"open",observed_open):
        try:put(cache,key,case)
        except ValueError:pass
        else:raise AssertionError("combined overflow accepted")
    assert calls==[MAX_OUTPUT_BYTES+1,3*chunk+1,2*chunk+1,1],calls
    assert entry.read_bytes()==previous
    absent=root/"absent"
    try:put(absent,"b"*64,case)
    except ValueError:pass
    else:raise AssertionError("combined overflow accepted")
    assert not absent.exists()
    assert sorted(p.name for p in cache.iterdir())==[key+".json"]
print("PASS exact combined cap, bounded sentinel reads, and no publication on overflow")
PYBUDGET
