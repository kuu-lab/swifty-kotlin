"""JRE-only and static controls for JVM modified UTF-8 constants."""
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile

AUDIT = pathlib.Path(__file__).resolve().parents[1] / "validate_jvm_stdlib.py"


class ModifiedUtf8AuditTests(unittest.TestCase):
    valid = (
        (b"", ""), (b"ascii", "ascii"), (b"a\xc0\x80b", "a\x00b"),
        ("π漢".encode(), "π漢"), (b"\xed\xa0\x80\xed\xb0\x80", "\U00010000"),
        (b"\xed\xa0\x80", "\ud800"), (b"\xed\xb0\x80", "\udc00"),
    )
    invalid = (b"a\x00b", b"\xf0\x90\x80\x80", b"\xf4\x8f\xbf\xbf")

    def class_bytes(self, payload):
        def utf(raw):
            raw = raw if isinstance(raw, bytes) else raw.encode("ascii")
            return struct.pack(">BH", 1, len(raw)) + raw

        pool = (utf("kotlin/probe/UtfFixture") + struct.pack(">BH", 7, 1)
                + utf("java/lang/Object") + struct.pack(">BH", 7, 3)
                + utf("main") + utf("([Ljava/lang/String;)V") + utf("Code") + utf(payload))
        code_body = struct.pack(">HHI", 0, 1, 1) + bytes([0xb1]) + struct.pack(">HH", 0, 0)
        method = struct.pack(">HHHHHI", 0x9, 5, 6, 1, 7, len(code_body)) + code_body
        return (struct.pack(">IHHH", 0xCAFEBABE, 0, 52, 9) + pool
                + struct.pack(">HHHHHH", 0x21, 2, 4, 0, 0, 1) + method + struct.pack(">H", 0))

    def test_decode_preserves_valid_modified_utf8_and_other_failures(self):
        sys.path.insert(0, str(AUDIT.parent))
        try:
            from validate_jvm_stdlib import decode_constant_utf8
        finally:
            sys.path.pop(0)
        for payload, expected in self.valid:
            with self.subTest(payload=payload):
                self.assertEqual(decode_constant_utf8(payload), expected)
        for payload in self.invalid:
            with self.subTest(payload=payload):
                with self.assertRaisesRegex(ValueError, "Invalid modified UTF-8 constant"):
                    decode_constant_utf8(payload)
        for payload in (b"\xc0\x81", b"\xff", b"\xf0\x80\x80\x80", b"\xe1\x80"):
            with self.subTest(payload=payload):
                with self.assertRaises(UnicodeDecodeError):
                    decode_constant_utf8(payload)

    @unittest.skipUnless(shutil.which("java"), "requires Java runtime, not javac")
    def test_actual_jre_and_static_audit_agree_on_modified_utf8_forms(self):
        with tempfile.TemporaryDirectory() as d:
            artifact = pathlib.Path(d) / "fixture.jar"
            for payload, valid in [(raw, True) for raw, _ in self.valid] + [(raw, False) for raw in self.invalid]:
                with self.subTest(payload=payload):
                    with zipfile.ZipFile(artifact, "w") as jar:
                        jar.writestr("kotlin/probe/UtfFixture.class", self.class_bytes(payload))
                    runtime = subprocess.run(["java", "-cp", str(artifact), "kotlin.probe.UtfFixture"],
                                             capture_output=True, text=True)
                    audit = subprocess.run([sys.executable, str(AUDIT), str(artifact)],
                                           capture_output=True, text=True)
                    if valid:
                        self.assertEqual(runtime.returncode, 0, runtime.stderr)
                        self.assertEqual(audit.returncode, 0, audit.stderr)
                        self.assertIn("0 unresolved references", audit.stdout)
                    else:
                        self.assertNotEqual(runtime.returncode, 0)
                        self.assertIn("ClassFormatError", runtime.stderr)
                        self.assertNotEqual(audit.returncode, 0, audit.stdout)
                        self.assertIn("Invalid modified UTF-8 constant", audit.stderr)
                        self.assertEqual(audit.stdout, "")
