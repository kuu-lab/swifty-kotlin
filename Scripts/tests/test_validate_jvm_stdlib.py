#!/usr/bin/env python3
"""Regression controls for the JVM runtime linkage audit (requires a JDK)."""
import pathlib
import subprocess
import sys
import tempfile
import unittest
import zipfile


AUDIT = pathlib.Path(__file__).resolve().parents[1] / "validate_jvm_stdlib.py"


class RuntimeLinkageAuditTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = pathlib.Path(self.temporary.name)
        self.parent = self.root / "Parent.java"
        self.consumer = self.root / "Consumer.java"
        self.parent.write_text('''package kotlin.probe;
public class Parent extends RuntimeException {
    public Parent() {}
    public Parent(String value) { super(value); }
    public static int present() { return 1; }
}''')
        self.consumer.write_text('''public class Consumer {
    public static String literal() { return "Lkotlin/nonexistent/Ghost;"; }
    public static int member() { return kotlin.probe.Parent.present(); }
    public static String inherited() { return new kotlin.probe.Parent("ok").getMessage(); }
}''')
        self.compile(self.parent, self.consumer)

    def compile(self, *sources):
        subprocess.run(["javac", "-d", str(self.root), *map(str, sources)], check=True, capture_output=True)

    def audit(self):
        return subprocess.run([sys.executable, str(AUDIT), str(self.root)], capture_output=True, text=True)

    def test_binary_name_must_match_classpath_entry(self):
        # Supplementary names are valid JVM class names. Use the decoded
        # binary name, not lossy UTF-8 replacement or a filename heuristic.
        source = self.root / "𐐀.java"
        source.write_text("package kotlin.probe; public class 𐐀 { public static int value() { return 42; } }")
        consumer = self.root / "EntryConsumer.java"
        consumer.write_text("public class EntryConsumer { public static void main(String[] args) { System.out.println(kotlin.probe.𐐀.value()); } }")
        self.compile(source, consumer)
        proper = self.root / "kotlin/probe/𐐀.class"
        wrong = self.root / "wrong/𐐀.class"
        wrong.parent.mkdir()
        def jar(name):
            artifact = self.root / name
            with zipfile.ZipFile(artifact, "w") as archive:
                for path in sorted(self.root.rglob("*.class")):
                    archive.write(path, path.relative_to(self.root).as_posix())
            return artifact
        def audit(path):
            return subprocess.run([sys.executable, str(AUDIT), str(path)], capture_output=True, text=True)
        def run(path):
            return subprocess.run(["java", "-cp", str(path), "EntryConsumer"], capture_output=True, text=True)
        good = jar("good.jar")
        for path in (self.root, good):
            self.assertEqual(audit(path).returncode, 0)
            runtime = run(path)
            self.assertEqual(runtime.returncode, 0, runtime.stderr)
            self.assertEqual(runtime.stdout.strip(), "42")
        proper.rename(wrong)
        misplaced = jar("misplaced.jar")
        for path in (self.root, misplaced):
            runtime = run(path)
            self.assertNotEqual(runtime.returncode, 0)
            self.assertIn("NoClassDefFoundError", runtime.stderr)
            result = audit(path)
            with self.subTest(path=path):
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("class entry 'wrong/𐐀.class' does not match binary name 'kotlin/probe/𐐀.class'", result.stderr)

    def test_string_literals_and_real_inherited_jdk_methods(self):
        result = self.audit()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("0 unresolved references", result.stdout)

    def test_missing_member_is_not_supplied_by_external_superclass(self):
        consumer = self.root / "Consumer.class"
        data = consumer.read_bytes()
        self.assertIn(b"present", data)
        consumer.write_bytes(data.replace(b"present", b"missing"))
        result = self.audit()
        self.assertEqual(result.returncode, 1)
        self.assertIn("kotlin/probe/Parent.missing()I", result.stderr)
        self.assertNotIn("nonexistent/Ghost", result.stderr)

    def test_constructors_are_not_inherited(self):
        self.parent.write_text('package kotlin.probe; public class Parent extends RuntimeException { public Parent() {} public static int present() { return 1; } }')
        self.compile(self.parent)
        result = self.audit()
        self.assertEqual(result.returncode, 1)
        self.assertIn("kotlin/probe/Parent.<init>(Ljava/lang/String;)V", result.stderr)

    def test_supplementary_class_names_do_not_alias(self):
        first = self.root / "𐐀.java"
        second = self.root / "𐐁.java"
        first.write_text(r'package kotlin.probe; public class 𐐀 { public static int value() { return 42; } public static String text() { return "\0𐐀\uD800"; } }')
        second.write_text("package kotlin.probe; public class 𐐁 { public static int value() { return 99; } }")
        consumer = self.root / "SupplementaryConsumer.java"
        consumer.write_text("public class SupplementaryConsumer { public static void main(String[] args) { System.out.println(kotlin.probe.𐐀.value()); } }")
        self.compile(first, second, consumer)
        self.assertEqual(self.audit().returncode, 0)
        run = ["java", "-cp", str(self.root), "SupplementaryConsumer"]
        self.assertEqual(subprocess.check_output(run, text=True).strip(), "42")
        (self.root / "kotlin/probe/𐐀.class").unlink()
        runtime = subprocess.run(run, capture_output=True, text=True)
        self.assertNotEqual(runtime.returncode, 0)
        self.assertIn("NoClassDefFoundError", runtime.stderr)
        result = self.audit()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("missing class kotlin/probe/𐐀", result.stderr)

    def test_supplementary_member_names_do_not_alias(self):
        source = self.root / "UnicodeMembers.java"
        source.write_text("package kotlin.probe; public class UnicodeMembers { public static int 𐐀() { return 42; } public static int 𐐁() { return 99; } }")
        consumer = self.root / "MemberConsumer.java"
        consumer.write_text("public class MemberConsumer { public static void main(String[] args) { System.out.println(kotlin.probe.UnicodeMembers.𐐀()); } }")
        self.compile(source, consumer)
        self.assertEqual(self.audit().returncode, 0)
        run = ["java", "-cp", str(self.root), "MemberConsumer"]
        self.assertEqual(subprocess.check_output(run, text=True).strip(), "42")
        source.write_text("package kotlin.probe; public class UnicodeMembers { public static int 𐐁() { return 99; } }")
        self.compile(source)
        runtime = subprocess.run(run, capture_output=True, text=True)
        self.assertNotEqual(runtime.returncode, 0)
        self.assertIn("NoSuchMethodError", runtime.stderr)
        result = self.audit()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("missing method kotlin/probe/UnicodeMembers.𐐀()I", result.stderr)

    def test_array_class_tokens_require_the_element_class(self):
        ghost = self.root / "Ghost.java"
        ghost.write_text('package kotlin.probe; public class Ghost {}')
        self.consumer.write_text('public class Consumer { public static Class<?> array() { return kotlin.probe.Ghost[][].class; } }')
        self.compile(ghost, self.consumer)
        self.assertEqual(self.audit().returncode, 0)
        (self.root / "kotlin/probe/Ghost.class").unlink()
        result = self.audit()
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing class kotlin/probe/Ghost", result.stderr)


if __name__ == "__main__":
    unittest.main()
