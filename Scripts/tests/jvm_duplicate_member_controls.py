"""Generated runnable class controls for duplicate JVM declarations."""
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile

AUDIT = pathlib.Path(__file__).resolve().parents[1] / "validate_jvm_stdlib.py"


class DuplicateMemberDeclarationTests(unittest.TestCase):
    def class_bytes(self, fields=(), methods=()):
        pool = []

        def add(data):
            pool.append(data)
            return len(pool)

        def utf(value):
            raw = value.encode("ascii")
            return add(struct.pack(">BH", 1, len(raw)) + raw)

        def klass(value):
            return add(struct.pack(">BH", 7, utf(value)))

        this = klass("kotlin/probe/MemberFixture")
        parent = klass("java/lang/Object")
        code_attr = utf("Code")
        field_data = b"".join(struct.pack(">HHHH", 9, utf(n), utf(d), 0) for n, d in fields)

        def method(name, descriptor):
            returns_int = descriptor.endswith("I")
            code = bytes([3, 172]) if returns_int else bytes([177])
            body = (struct.pack(">HHI", 1 if returns_int else 0,
                                1 if descriptor.startswith("([") else 0, len(code))
                    + code + struct.pack(">HH", 0, 0))
            return struct.pack(">HHHHHI", 9, utf(name), utf(descriptor), 1, code_attr, len(body)) + body

        all_methods = [("main", "([Ljava/lang/String;)V"), *methods]
        method_data = b"".join(method(n, d) for n, d in all_methods)
        return (struct.pack(">IHHH", 0xCAFEBABE, 0, 52, len(pool) + 1) + b"".join(pool)
                + struct.pack(">HHHHH", 0x0021, this, parent, 0, len(fields)) + field_data
                + struct.pack(">H", len(all_methods)) + method_data + struct.pack(">H", 0))

    @unittest.skipUnless(shutil.which("java"), "requires Java runtime, not javac")
    def test_runtime_and_audit_agree_on_duplicate_member_declarations(self):
        cases = (
            ([], [], None),
            ([("value", "I"), ("value", "I")], [], "Duplicate field declaration"),
            ([], [("main", "([Ljava/lang/String;)V")], "Duplicate method declaration"),
            ([("value", "I"), ("value", "J")], [], None),
            ([], [("main", "()V"), ("main", "()I")], None),
            ([("value", "I")], [("value", "()I")], None),
        )
        with tempfile.TemporaryDirectory() as d:
            artifact = pathlib.Path(d) / "fixture.jar"
            for fields, methods, error in cases:
                with self.subTest(fields=fields, methods=methods):
                    with zipfile.ZipFile(artifact, "w") as jar:
                        jar.writestr("kotlin/probe/MemberFixture.class", self.class_bytes(fields, methods))
                    runtime = subprocess.run(["java", "-cp", str(artifact), "kotlin.probe.MemberFixture"],
                                             capture_output=True, text=True)
                    audit = subprocess.run([sys.executable, str(AUDIT), str(artifact)],
                                           capture_output=True, text=True)
                    if error is None:
                        self.assertEqual(runtime.returncode, 0, runtime.stderr)
                        self.assertEqual(audit.returncode, 0, audit.stderr)
                    else:
                        self.assertNotEqual(runtime.returncode, 0)
                        self.assertIn("ClassFormatError", runtime.stderr)
                        self.assertNotEqual(audit.returncode, 0, audit.stdout)
                        self.assertIn(error, audit.stderr)
                        self.assertEqual(audit.stdout, "")

    def test_duplicate_guard_preserves_existing_full_parse_errors(self):
        sys.path.insert(0, str(AUDIT.parent))
        try:
            from validate_jvm_stdlib import read_class
        finally:
            sys.path.pop(0)

        duplicate = self.class_bytes(fields=[("value", "I"), ("value", "I")])
        with self.assertRaisesRegex(ValueError, "Trailing data after class file"):
            read_class(duplicate + b"x")
        with self.assertRaisesRegex(ValueError, "Truncated class file"):
            read_class(duplicate[:-1])
        duplicate_method = self.class_bytes(methods=[("main", "([Ljava/lang/String;)V")])
        with self.assertRaisesRegex(ValueError, "Truncated class file"):
            read_class(duplicate_method[:-8])
