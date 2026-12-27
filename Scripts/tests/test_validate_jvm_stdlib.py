#!/usr/bin/env python3
"""Regression controls for the JVM runtime linkage audit (requires a JDK)."""
import pathlib
import subprocess
import sys
import tempfile
import unittest
import zipfile


class DiscardedClassPayloadTests(unittest.TestCase):
    def parser(self):
        sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
        try:
            import validate_jvm_stdlib
            return validate_jvm_stdlib
        finally:
            sys.path.pop(0)

    def class_bytes(self, payload_size=2 * 1024 * 1024, code_size=60000, code_length_delta=0):
        import struct

        def utf(value):
            raw = value.encode("ascii")
            return struct.pack(">BH", 1, len(raw)) + raw

        pool = (utf("kotlin/probe/Skip") + struct.pack(">BH", 7, 1)
                + utf("java/lang/Object") + struct.pack(">BH", 7, 3)
                + utf("IgnoredAttribute") + utf("Code") + utf("run") + utf("()V"))
        code = bytes(code_size - 1) + bytes([0xb1])  # NOPs and return
        code_body = struct.pack(">HHI", 0, 0, len(code)) + code + struct.pack(">HH", 0, 0)
        method = struct.pack(">HHHHHI", 0x9, 7, 8, 1, 6, len(code_body) + code_length_delta) + code_body
        return (struct.pack(">IHHH", 0xCAFEBABE, 0, 52, 9) + pool
                + struct.pack(">HHHHHH", 0x21, 2, 4, 0, 0, 1) + method
                + struct.pack(">HHI", 1, 5, payload_size) + bytes(payload_size))

    def test_discarded_code_and_unknown_attribute_payload_not_sliced(self):
        class ObservedBytes(bytes):
            copied = 0

            def __getitem__(self, key):
                if isinstance(key, slice):
                    size = len(range(*key.indices(len(self))))
                    if size > 1024:
                        self.copied += size
                return super().__getitem__(key)

        data = ObservedBytes(self.class_bytes())
        info = self.parser().read_class(data)
        self.assertEqual(info.name, "kotlin/probe/Skip")
        self.assertEqual(info.methods, {("run", "()V")})
        self.assertEqual(data.copied, 0)

    def test_skip_bounds_and_malformed_attribute_behavior(self):
        audit = self.parser()
        reader = audit.Reader(b"abc")
        for size in (-1, 4):
            with self.assertRaisesRegex(ValueError, "Truncated class file"):
                reader.skip(size)
            self.assertEqual(reader.offset, 0)
        reader.skip(2)
        self.assertEqual(reader.take(1), b"c")
        reader.skip(0)
        self.assertEqual(reader.offset, 3)
        with self.assertRaisesRegex(ValueError, "Truncated class file"):
            reader.skip(1)
        self.assertEqual(reader.offset, 3)

        data = self.class_bytes(payload_size=40, code_size=20)
        with self.assertRaisesRegex(ValueError, "Truncated class file"):
            audit.read_class(data[:-1])
        with self.assertRaisesRegex(ValueError, "Invalid attribute size"):
            audit.read_class(self.class_bytes(payload_size=40, code_size=20, code_length_delta=-1))
        with self.assertRaisesRegex(ValueError, "Trailing data after class file"):
            audit.read_class(data + b"x")


AUDIT = pathlib.Path(__file__).resolve().parents[1] / "validate_jvm_stdlib.py"


class RuntimeLinkageAuditTests(unittest.TestCase):
    def test_method_reference_owner_kind(self):
        target = self.root / "Shape.java"
        runner = self.root / "Runner.java"
        runner.write_text("public class Runner { public static void main(String[] args) { System.out.println(kotlin.probe.Shape.value()); } }")
        sources = {
            "class": "package kotlin.probe; public class Shape { public static int value() { return 42; } }",
            "interface": "package kotlin.probe; public interface Shape { public static int value() { return 42; } }",
        }
        for expected, replacement in (("class", "interface"), ("interface", "class")):
            with self.subTest(expected=expected):
                target.write_text(sources[expected])
                self.compile(target, runner)
                actual = subprocess.run(["java", "-cp", str(self.root), "Runner"], capture_output=True, text=True)
                self.assertEqual(actual.returncode, 0, actual.stderr)
                self.assertEqual(actual.stdout.strip(), "42")
                self.assertEqual(self.audit().returncode, 0)
                target.write_text(sources[replacement])
                self.compile(target)
                actual = subprocess.run(["java", "-cp", str(self.root), "Runner"], capture_output=True, text=True)
                self.assertNotEqual(actual.returncode, 0)
                self.assertIn("IncompatibleClassChangeError", actual.stderr)
                result = self.audit()
                self.assertEqual(result.returncode, 1)
                self.assertIn(f"method reference expects {expected} kotlin/probe/Shape.value()I", result.stderr)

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

    def test_static_interface_methods_are_not_inherited(self):
        iface = self.root / "Iface.java"
        iface.write_text("""package kotlin.probe;
public interface Iface {
    static int answer() { return 1; }
    default int defaultValue() { return 2; }
}""")
        child = self.root / "Child.java"
        child.write_text("""package kotlin.probe;
public class Child implements Iface { public static int answer() { return 42; } }""")
        consumer = self.root / "StaticConsumer.java"
        consumer.write_text("""public class StaticConsumer {
    public static void main(String[] args) {
        System.out.println(kotlin.probe.Child.answer());
    }
}""")
        self.compile(iface, child, consumer)
        run = ["java", "-cp", str(self.root), "StaticConsumer"]
        self.assertEqual(subprocess.check_output(run, text=True).strip(), "42")
        self.assertEqual(self.audit().returncode, 0)
        child.write_text("package kotlin.probe; public class Child implements Iface {}")
        self.compile(iface, child)
        execution = subprocess.run(run, capture_output=True, text=True)
        self.assertNotEqual(execution.returncode, 0)
        self.assertIn("NoSuchMethodError", execution.stderr)
        result = self.audit()
        with self.subTest("static interface method"):
            self.assertEqual(result.returncode, 1, result.stdout)
            self.assertIn("missing method kotlin/probe/Child.answer()I", result.stderr)

        # Direct interface static calls, inherited defaults and inherited
        # ordinary superclass static methods still resolve.
        parent = self.root / "StaticParent.java"
        parent.write_text("package kotlin.probe; public class StaticParent { public static int answer() { return 3; } }")
        child.write_text("package kotlin.probe; public class Child extends StaticParent implements Iface {}")
        consumer.write_text("""public class StaticConsumer {
    public static void main(String[] args) {
        System.out.println(kotlin.probe.Iface.answer() + new kotlin.probe.Child().defaultValue() + kotlin.probe.Child.answer());
    }
}""")
        self.compile(iface, parent, child, consumer)
        self.assertEqual(subprocess.check_output(run, text=True).strip(), "6")
        self.assertEqual(self.audit().returncode, 0)

    def test_private_interface_method_is_not_inherited(self):
        iface = self.root / "PrivateIface.java"
        iface.write_text("package kotlin.probe; public interface PrivateIface { private int answer() { return 1; } }")
        child = self.root / "PrivateChild.java"
        child.write_text("package kotlin.probe; public class PrivateChild implements PrivateIface { public int answer() { return 42; } }")
        consumer = self.root / "PrivateConsumer.java"
        consumer.write_text("public class PrivateConsumer { public static void main(String[] args) { System.out.println(new kotlin.probe.PrivateChild().answer()); } }")
        self.compile(iface, child, consumer)
        run = ["java", "-cp", str(self.root), "PrivateConsumer"]
        self.assertEqual(subprocess.check_output(run, text=True).strip(), "42")
        self.assertEqual(self.audit().returncode, 0)
        child.write_text("package kotlin.probe; public class PrivateChild implements PrivateIface {}")
        self.compile(iface, child)
        execution = subprocess.run(run, capture_output=True, text=True)
        self.assertNotEqual(execution.returncode, 0)
        self.assertIn("NoSuchMethodError", execution.stderr)
        result = self.audit()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("missing method kotlin/probe/PrivateChild.answer()I", result.stderr)

    def test_static_jdk_interface_method_is_not_inherited(self):
        child = self.root / "JDKChild.java"
        child.write_text("""package kotlin.probe;
public class JDKChild implements java.util.Comparator<String> {
    public int compare(String a, String b) { return a.compareTo(b); }
    public static java.util.Comparator<String> naturalOrder() { return java.util.Comparator.naturalOrder(); }
}""")
        consumer = self.root / "JDKConsumer.java"
        consumer.write_text("""public class JDKConsumer {
    public static void main(String[] args) {
        System.out.println(kotlin.probe.JDKChild.naturalOrder().compare("a", "a"));
    }
}""")
        self.compile(child, consumer)
        run = ["java", "-cp", str(self.root), "JDKConsumer"]
        self.assertEqual(subprocess.check_output(run, text=True).strip(), "0")
        self.assertEqual(self.audit().returncode, 0)
        child.write_text("""package kotlin.probe;
public class JDKChild implements java.util.Comparator<String> {
    public int compare(String a, String b) { return a.compareTo(b); }
}""")
        self.compile(child)
        execution = subprocess.run(run, capture_output=True, text=True)
        self.assertNotEqual(execution.returncode, 0)
        self.assertIn("NoSuchMethodError", execution.stderr)
        result = self.audit()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("missing method kotlin/probe/JDKChild.naturalOrder()Ljava/util/Comparator;", result.stderr)

    def compile(self, *sources):
        subprocess.run(["javac", "-d", str(self.root), *map(str, sources)], check=True, capture_output=True)

    def test_complete_class_file_consumption(self):
        runner = self.root / "Runner.java"
        runner.write_text("public class Runner { public static void main(String[] args) { System.out.println(Consumer.member()); } }")
        self.compile(self.parent, self.consumer, runner)
        parent = self.root / "kotlin/probe/Parent.class"
        original = parent.read_bytes()
        jar = self.root / "fixture.jar"
        for corrupt in (False, True):
            with self.subTest(corrupt=corrupt):
                parent.write_bytes(original + (b"\x00" if corrupt else b""))
                with zipfile.ZipFile(jar, "w") as archive:
                    for path in self.root.rglob("*.class"):
                        archive.write(path, path.relative_to(self.root))
                for artifact in (self.root, jar):
                    actual = subprocess.run(["java", "-cp", str(artifact), "Runner"], capture_output=True, text=True)
                    audit = subprocess.run([sys.executable, str(AUDIT), str(artifact)], capture_output=True, text=True)
                    if corrupt:
                        self.assertNotEqual(actual.returncode, 0)
                        self.assertIn("ClassFormatError", actual.stderr)
                        self.assertIn("Extra bytes", actual.stderr)
                        self.assertNotEqual(audit.returncode, 0)
                        self.assertIn("Trailing data after class file kotlin/probe/Parent", audit.stderr)
                    else:
                        self.assertEqual(actual.returncode, 0, actual.stderr)
                        self.assertEqual(actual.stdout.strip(), "1")
                        self.assertEqual(audit.returncode, 0, audit.stderr)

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

    def test_type_use_annotations_require_their_runtime_classes(self):
        visible = self.root / "Visible.java"
        invisible = self.root / "Invisible.java"
        visible.write_text("""package kotlin.probe;
import java.lang.annotation.*;
@Target({ElementType.TYPE_USE, ElementType.TYPE_PARAMETER})
@Retention(RetentionPolicy.RUNTIME)
public @interface Visible {}""")
        invisible.write_text("""package kotlin.probe;
import java.lang.annotation.*;
@Target(ElementType.TYPE_USE)
@Retention(RetentionPolicy.CLASS)
public @interface Invisible {}""")
        type_consumer = self.root / "TypeConsumer.java"
        type_consumer.write_text("""import kotlin.probe.Visible;
import kotlin.probe.Invisible;
import java.util.List;
public class TypeConsumer<@Visible T extends @Visible Number> extends @Visible Object {
    public List<@Visible String> value;
    public @Visible String method(@Visible TypeConsumer<T> this, @Visible String p)
        throws @Visible RuntimeException { return p; }
    private <U> U identity(U x) { return x; }
    public Object local(Object x) {
        @Invisible String y = (@Invisible String)x;
        try {
            if (x instanceof @Invisible String) return new @Invisible String(y);
            return this.<@Invisible String>identity(y);
        } catch (@Invisible RuntimeException ex) { return null; }
    }
}""")
        self.compile(visible, invisible, type_consumer)
        self.assertEqual(self.audit().returncode, 0)
        for name in ("Visible", "Invisible"):
            artifact = self.root / "kotlin/probe" / (name + ".class")
            original = artifact.read_bytes()
            artifact.unlink()
            try:
                result = self.audit()
            finally:
                artifact.write_bytes(original)
            with self.subTest(annotation=name):
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("missing class kotlin/probe/" + name, result.stderr)
        self.assertEqual(self.audit().returncode, 0)

    def test_missing_member_is_not_supplied_by_external_superclass(self):
        consumer = self.root / "Consumer.class"
        data = consumer.read_bytes()
        self.assertIn(b"present", data)
        consumer.write_bytes(data.replace(b"present", b"missing"))
        result = self.audit()
        self.assertEqual(result.returncode, 1)
        self.assertIn("kotlin/probe/Parent.missing()I", result.stderr)
        self.assertNotIn("nonexistent/Ghost", result.stderr)

    def test_record_component_annotations_require_their_runtime_classes(self):
        marker = self.root / "ComponentMarker.java"
        marker.write_text("""package kotlin.probe;
import java.lang.annotation.*;
@Target(ElementType.RECORD_COMPONENT)
@Retention(RetentionPolicy.RUNTIME)
public @interface ComponentMarker {}""")
        record = self.root / "RecordConsumer.java"
        record.write_text("""import kotlin.probe.ComponentMarker;
public record RecordConsumer(@ComponentMarker String value) {}""")
        self.compile(marker, record)
        self.assertEqual(self.audit().returncode, 0)
        artifact = self.root / "kotlin/probe/ComponentMarker.class"
        original = artifact.read_bytes()
        artifact.unlink()
        try:
            result = self.audit()
        finally:
            artifact.write_bytes(original)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("missing class kotlin/probe/ComponentMarker", result.stderr)
        self.assertEqual(self.audit().returncode, 0)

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


    def audit_artifacts(self, *paths):
        return subprocess.run([sys.executable, str(AUDIT), *map(str, paths)], capture_output=True, text=True)

    def test_empty_artifacts_are_not_successful_linkage_audits(self):
        empty_dir = self.root / "empty"
        empty_dir.mkdir()
        empty_jar = self.root / "empty.jar"
        with zipfile.ZipFile(empty_jar, "w") as archive:
            archive.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\n")
        for artifact in (empty_dir, empty_jar):
            for paths in ((artifact,), (self.root, artifact)):
                with self.subTest(paths=paths):
                    result = self.audit_artifacts(*paths)
                    self.assertEqual(result.returncode, 1)
                    self.assertIn("no classes found in JVM artifact", result.stderr)
                    self.assertNotIn("0 unresolved references", result.stdout)

    def test_primary_artifact_must_contain_kotlin_runtime_classes(self):
        plain = self.root / "Plain.java"
        plain.write_text("public class Plain {}")
        self.compile(plain)
        plain_jar = self.root / "plain.jar"
        with zipfile.ZipFile(plain_jar, "w") as archive:
            archive.write(self.root / "Plain.class", "Plain.class")
        result = self.audit_artifacts(plain_jar)
        self.assertEqual(result.returncode, 1)
        self.assertIn("no Kotlin runtime classes", result.stderr)
        # A non-Kotlin consumer is valid when the primary stdlib is present.
        result = self.audit_artifacts(self.root, plain_jar)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("0 unresolved references", result.stdout)


if __name__ == "__main__":
    unittest.main()
