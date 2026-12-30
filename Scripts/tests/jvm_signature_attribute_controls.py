"""Runnable JRE and static-audit controls for JVM Signature attributes."""
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile

AUDIT = pathlib.Path(__file__).resolve().parents[1] / "validate_jvm_stdlib.py"


class SignatureAttributeTests(unittest.TestCase):
    def class_bytes(self, signatures=None, record_components=(), duplicate_field=False):
        if signatures is None:
            signatures = {}
        pool = []

        def add(data):
            pool.append(data)
            return len(pool)

        def utf(value):
            raw = value.encode("ascii")
            return add(struct.pack(">BH", 1, len(raw)) + raw)

        def klass(value):
            return add(struct.pack(">BH", 7, utf(value)))

        def attribute(name, body, length=None):
            return struct.pack(">HI", utf(name), len(body) if length is None else length) + body

        def table(attrs):
            return struct.pack(">H", len(attrs)) + b"".join(attrs)

        def signature_attrs(signature, lengths):
            index = struct.pack(">H", utf(signature))
            return [
                attribute("Signature", index + bytes(max(0, length - 2)), length)
                for length in lengths
            ]

        this = klass("kotlin/probe/SignatureFixture")
        parent = klass("java/lang/Object")
        field_descriptor = utf("Ljava/util/List;")
        field = struct.pack(">HHH", 9, utf("value"), field_descriptor) + table(
            signature_attrs("Ljava/util/List<Ljava/lang/String;>;", signatures.get("field", ()))
        )

        def method(name, descriptor, code, stack, locals_, attrs=()):
            body = struct.pack(">HHI", stack, locals_, len(code)) + code + struct.pack(">HH", 0, 0)
            return struct.pack(">HHH", 9, utf(name), utf(descriptor)) + table(
                [attribute("Code", body), *attrs]
            )

        main = method("main", "([Ljava/lang/String;)V", b"\xb1", 0, 1)
        getter = method("value", "()Ljava/util/List;", b"\x01\xb0", 1, 0,
                        signature_attrs("()Ljava/util/List<Ljava/lang/String;>;", signatures.get("method", ())))
        class_attrs = signature_attrs("<T:Ljava/lang/Object;>Ljava/lang/Object;", signatures.get("class", ()))
        if record_components:
            # Exercise the audit's nested attribute tables independently of
            # record-specific class-construction rules.
            components = [
                struct.pack(">HH", utf("component" + str(i)), field_descriptor) +
                table(signature_attrs("Ljava/util/List<Lkotlin/probe/Marker;>;", lengths))
                for i, lengths in enumerate(record_components)
            ]
            class_attrs.append(attribute("Record", struct.pack(">H", len(components)) + b"".join(components)))
        return (struct.pack(">IHHH", 0xCAFEBABE, 0, 61 if record_components else 52, len(pool) + 1)
                + b"".join(pool) + struct.pack(">HHHHH", 0x0021, this, parent, 0, 2 if duplicate_field else 1)
                + field * (2 if duplicate_field else 1) + struct.pack(">H", 2) + main + getter + table(class_attrs))

    def read_class(self, data):
        sys.path.insert(0, str(AUDIT.parent))
        try:
            from validate_jvm_stdlib import read_class
        finally:
            sys.path.pop(0)
        return read_class(data)

    @unittest.skipUnless(shutil.which("java"), "requires a Java runtime")
    def test_runtime_and_audit_agree_on_signature_attributes(self):
        cases = [({}, None), ({"class": [2], "field": [2], "method": [2]}, None)]
        for table in ("class", "field", "method"):
            cases.extend([
                ({table: [3]}, "Invalid Signature attribute length"),
                ({table: [2, 2]}, "Duplicate Signature attribute"),
            ])
        with tempfile.TemporaryDirectory() as d:
            artifact = pathlib.Path(d) / "fixture.jar"
            for signatures, error in cases:
                with self.subTest(signatures=signatures):
                    with zipfile.ZipFile(artifact, "w") as jar:
                        jar.writestr("kotlin/probe/SignatureFixture.class", self.class_bytes(signatures))
                    runtime = subprocess.run(["java", "-Xverify:all", "-cp", str(artifact), "kotlin.probe.SignatureFixture"],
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

    def test_nested_record_signature_tables_are_independent(self):
        info = self.read_class(self.class_bytes({"class": [2]}, ([2], [2])))
        self.assertIn("kotlin/probe/Marker", info.classes)
        for lengths, error in (([3], "Invalid Signature attribute length"), ([2, 2], "Duplicate Signature attribute")):
            with self.subTest(lengths=lengths):
                with self.assertRaisesRegex(ValueError, error):
                    self.read_class(self.class_bytes({"class": [2]}, ([2], lengths)))

    def test_signature_guard_preserves_existing_parse_error_priority(self):
        for lengths in ([3], [2, 2]):
            malformed = self.class_bytes({"class": lengths})
            with self.subTest(lengths=lengths):
                with self.assertRaisesRegex(ValueError, "Trailing data after class file"):
                    self.read_class(malformed + b"x")
                with self.assertRaisesRegex(ValueError, "Truncated class file"):
                    self.read_class(malformed[:-1])
        for length in (0, 1):
            with self.subTest(length=length):
                with self.assertRaisesRegex(ValueError, "Invalid attribute size"):
                    self.read_class(self.class_bytes({"class": [length]}))
        with self.assertRaisesRegex(ValueError, "Duplicate field declaration"):
            self.read_class(self.class_bytes({"class": [3]}, duplicate_field=True))
