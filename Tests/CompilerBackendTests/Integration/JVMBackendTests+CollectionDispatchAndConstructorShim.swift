#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func classfileConstructorDelegationUsesPhysicalVisibilityDespiteMetadata() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let source = root.appendingPathComponent("ConstructorAccess.java")
            try """
            @kotlin.Metadata class PackageCtor { PackageCtor() {} }
            @kotlin.Metadata class PrivateCtor { private PrivateCtor() {} }
            @kotlin.Metadata class ProtectedCtor { protected ProtectedCtor() {} }
            @kotlin.Metadata class PublicCtor { public PublicCtor() {} }
            """.write(to: source, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", runtime, "-d", root.path, source.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            for (name, expected) in [("PackageCtor", false), ("PrivateCtor", false),
                                     ("ProtectedCtor", true), ("PublicCtor", true)] {
                let bytes = try Data(contentsOf: root.appendingPathComponent(name + ".class"))
                var reader = JVMClassReader(bytes: Array(bytes))
                let info = try reader.read()
                #expect(info.hasKotlinMetadata, "\(name)")
                let ctor = info.methods.first { $0.isConstructor && $0.descriptor == "()V" }
                #expect((ctor?.isSubclassAccessibleConstructor ?? false) == expected, "\(name)")
                if name == "PackageCtor" { #expect(ctor != nil) }
                if name == "PrivateCtor" { #expect(ctor == nil) }
            }

            // Keep real javac bytes and the Kotlin metadata; change only the
            // one constructor's access bits to exercise malformed and synthetic
            // physical visibility without hand-assembling a new classfile.
            let original = Array(try Data(contentsOf: root.appendingPathComponent("PublicCtor.class")))
            let poolEnd = try JVMRawConstantPool.parse(original, at: 8).end
            let interfaces = poolEnd + 6
            func u2(_ offset: Int) -> UInt16 {
                UInt16(original[offset]) << 8 | UInt16(original[offset + 1])
            }
            let fieldCount = interfaces + 2 + 2 * Int(u2(interfaces))
            try #require(u2(fieldCount) == 0)
            try #require(u2(fieldCount + 2) == 1)
            let accessOffset = fieldCount + 4
            try #require(u2(accessOffset) == 0x0001)
            for access: UInt16 in [0x0003, 0x1001] {
                var bytes = original
                bytes[accessOffset] = UInt8(access >> 8)
                bytes[accessOffset + 1] = UInt8(truncatingIfNeeded: access)
                var reader = JVMClassReader(bytes: bytes)
                let info = try reader.read()
                #expect(info.hasKotlinMetadata)
                let ctor = info.methods.first { $0.isConstructor && $0.descriptor == "()V" }
                #expect(ctor != nil)
                #expect(ctor?.isSubclassAccessibleConstructor == false)
            }
        }
    }

    @Test
    func coveredSuperclassConstructorUsesExactPhysicalDeclaration() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let (exitCode, diagnostics) = try compile(
                "abstract class ConstructorParent : AbstractCollection<Int>()",
                root: root, classpath: runtime.components(separatedBy: ":")
            )
            try #require(exitCode == 0, "\(diagnostics)")
            let classes = root.appendingPathComponent("classes")
            let inspected = try javap(["-c", "-p", "-classpath", classes.path, "ConstructorParent"])
            #expect(inspected.exitCode == 0, "\(inspected.stderr)")
            #expect(inspected.stdout.contains(#"kotlin/collections/AbstractCollection."<init>":()V"#))
            let javaSource = root.appendingPathComponent("CtorJavaChild.java")
            try """
            import java.util.*;
            public final class CtorJavaChild extends ConstructorParent {
                public int getSize() { return 2; }
                public Iterator<Integer> iterator() { return Arrays.asList(7, 8).iterator(); }
                public static void main(String[] args) {
                    CtorJavaChild child = new CtorJavaChild();
                    System.out.println(child.size());
                    System.out.println(child.iterator().next());
                }
            }
            """.write(to: javaSource, atomically: true, encoding: .utf8)
            let classpath = classes.path + ":" + runtime
            let compiled = try javac(["-cp", classpath, "-d", classes.path, javaSource.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let executed = try java(["-Xverify:all", "-cp", classpath, "CtorJavaChild"])
            #expect(executed.exitCode == 0, "\(executed.stderr)")
            #expect(executed.stdout == "2\n7\n")
            #expect(executed.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func inheritedFinalSizeBridgeKeepsOrdinaryKotlinGetter() throws {
        let source = """
        open class SizeReadOnly(private val values: List<Int>) : AbstractCollection<Int>() {
            open override val size: Int get() = values.size
            override fun iterator(): Iterator<Int> = values.iterator()
        }
        class IndirectSize(values: List<Int>) : SizeReadOnly(values) {
            override val size: Int get() = 17
        }
        class DirectSize(private val values: List<Int>) : Collection<Int> {
            override val size: Int get() = values.size
            override fun contains(element: Int): Boolean = values.contains(element)
            override fun containsAll(elements: Collection<Int>): Boolean = values.containsAll(elements)
            override fun isEmpty(): Boolean = values.isEmpty()
            override fun iterator(): Iterator<Int> = values.iterator()
        }
        fun main() {
            val direct = SizeReadOnly(listOf(1, 2))
            val inherited: SizeReadOnly = IndirectSize(listOf(3))
            val collection: Collection<Int> = inherited
            val ordinary: Collection<Int> = DirectSize(listOf(4, 5, 6))
            println(direct.size)
            println(inherited.size)
            println(collection.size)
            println(ordinary.size)
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let (exitCode, diagnostics) = try compile(
                source, root: root, classpath: runtime.components(separatedBy: ":")
            )
            try #require(exitCode == 0, "\(diagnostics)")
            let classes = root.appendingPathComponent("classes")
            for owner in ["SizeReadOnly", "IndirectSize"] {
                let inspected = try javap(["-p", "-s", "-classpath", classes.path, owner])
                #expect(inspected.exitCode == 0, "\(inspected.stderr)")
                #expect(inspected.stdout.contains("int getSize();"))
                #expect(!inspected.stdout.contains("int size();"))
            }
            let direct = try javap(["-p", "-s", "-classpath", classes.path, "DirectSize"])
            #expect(direct.stdout.contains("int size();"))
            let executed = try java(["-Xverify:all", "-cp", classes.path + ":" + runtime, "HelloKt"])
            #expect(executed.exitCode == 0, "\(executed.stderr)")
            #expect(executed.stdout == "2\n17\n17\n3\n")
            #expect(executed.stderr.isEmpty)
            let javaSource = root.appendingPathComponent("RawSizeConsumer.java")
            try """
            import java.util.*;
            public final class RawSizeConsumer {
                public static void main(String[] args) {
                    SizeReadOnly direct = new SizeReadOnly(Arrays.asList(1, 2));
                    SizeReadOnly indirect = new IndirectSize(Arrays.asList(3));
                    Collection<Integer> mapped = indirect;
                    Collection<Integer> ordinary = new DirectSize(Arrays.asList(4, 5, 6));
                    System.out.println(direct.size());
                    System.out.println(indirect.size());
                    System.out.println(mapped.size());
                    System.out.println(ordinary.size());
                    try { mapped.add(77); System.out.println("unexpected-add"); }
                    catch (UnsupportedOperationException expected) { System.out.println("add-unsupported"); }
                    try { mapped.remove(3); System.out.println("unexpected-remove"); }
                    catch (UnsupportedOperationException expected) { System.out.println("remove-unsupported"); }
                    try { mapped.clear(); System.out.println("unexpected-clear"); }
                    catch (UnsupportedOperationException expected) { System.out.println("clear-unsupported"); }
                }
            }
            """.write(to: javaSource, atomically: true, encoding: .utf8)
            let classpath = classes.path + ":" + runtime
            let compiled = try javac(["-cp", classpath, "-d", classes.path, javaSource.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let raw = try java(["-Xverify:all", "-cp", classpath, "RawSizeConsumer"])
            #expect(raw.exitCode == 0, "\(raw.stderr)")
            #expect(raw.stdout == "2\n17\n17\n3\nadd-unsupported\nremove-unsupported\nclear-unsupported\n")
            #expect(raw.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func collectionMemberDispatchGaps() throws {
        let mode: EmitMode = .jvmClass
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib")
        try withWorkspace { root in
            let sequenceSource = try String(contentsOf: fixtures.appendingPathComponent("sequenceAggregateDispatch.kt"), encoding: .utf8)
            let sequenceExpected = try String(contentsOf: fixtures.appendingPathComponent("sequenceAggregateDispatch.out"), encoding: .utf8)
            let factorySource = try String(contentsOf: fixtures.appendingPathComponent("iteratorFactoryContracts.kt"), encoding: .utf8)
            let factoryExpected = try String(contentsOf: fixtures.appendingPathComponent("iteratorFactoryContracts.out"), encoding: .utf8)
            let ownLibrary = try ownStdlibLibrary().path
            let runtimes = [try m11Runtime(), ownLibrary]
            for (index, runtime) in runtimes.enumerated() {
                let name = index == 0 ? "sequence-official" : "sequence-own"
                try assertJVMAppOutput(root: root, sources: [("sequence.kt", sequenceSource)], name: name + (mode == .jvmJar ? ".jar" : "classes"), mode: .jvmClass, classpath: runtime.components(separatedBy: ":"), mainClass: "SequenceKt", expected: sequenceExpected, expectEmptyStderr: true)
                try assertJVMAppOutput(root: root, sources: [("factory.kt", factorySource)], name: name + "-factory-classes", mode: .jvmClass, classpath: runtime.components(separatedBy: ":"), mainClass: "FactoryKt", expected: factoryExpected, expectEmptyStderr: true)
            }
            // An official compiler must see the owned factory metadata, not
            // the stock declaration hidden on an additional compile classpath.
            try factorySource.write(to: root.appendingPathComponent("factory.kt"), atomically: true, encoding: .utf8)
            let consumer = root.appendingPathComponent("own-factory-consumer.jar")
            let compiled = try jvmTool("kotlinc", ["factory.kt", "-no-stdlib", "-no-reflect", "-classpath", ownLibrary, "-d", consumer.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", consumer.path + ":" + ownLibrary, "FactoryKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == factoryExpected)
            #expect(run.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func inheritedCollectionCallsUseOrdinaryMappedInterfaceDispatch() throws {
        let source = """
        open class ReadOnly(private val values: List<Int>) : AbstractCollection<Int>() {
            override val size: Int get() = values.size
            override fun iterator(): Iterator<Int> = values.iterator()
        }
        class OverrideReadOnly(values: List<Int>) : ReadOnly(values) {
            override fun containsAll(elements: Collection<Int>): Boolean = false
            override fun contains(element: Int): Boolean = element == 42
            override fun isEmpty(): Boolean = true
        }
        class Unrelated {
            fun containsAll(value: String): Boolean = value == "native"
        }
        fun through(value: ReadOnly) {
            println(value.containsAll(emptyList<Int>()))
            println(value.containsAll(listOf(1, 3)))
            println(value.containsAll(listOf(4)))
            println(value.contains(2))
            println(value.contains(42))
            println(value.isEmpty())
        }
        fun nullable(value: ReadOnly?) {
            println(value?.containsAll(listOf(1)))
        }
        fun main() {
            through(ReadOnly(listOf(1, 2, 3)))
            through(OverrideReadOnly(listOf(1, 2, 3)))
            println(ReadOnly(emptyList<Int>()).isEmpty())
            nullable(ReadOnly(listOf(1)))
            nullable(null)
            println(Unrelated().containsAll("native"))
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let (exitCode, diagnostics) = try compile(
                source, root: root, classpath: runtime.components(separatedBy: ":")
            )
            try #require(exitCode == 0, "\(diagnostics)")
            let classes = root.appendingPathComponent("classes")
            let classpath = classes.path + ":" + runtime
            let inspected = try javap(["-p", "-c", "-classpath", classes.path, "HelloKt"])
            #expect(inspected.exitCode == 0, "\(inspected.stderr)")
            for contract in ["containsAll:(Ljava/util/Collection;)Z", "contains:(Ljava/lang/Object;)Z", "isEmpty:()Z"] {
                #expect(inspected.stdout.contains("InterfaceMethod java/util/Collection." + contract))
            }
            let executed = try java(["-Xverify:all", "-cp", classpath, "HelloKt"])
            #expect(executed.exitCode == 0, "\(executed.stderr)")
            #expect(executed.stdout == "true\ntrue\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\ntrue\ntrue\nnull\ntrue\n")
            #expect(executed.stderr.isEmpty)
            let javaSource = root.appendingPathComponent("RawConsumer.java")
            try """
            import java.util.*;
            public class RawConsumer {
                @SuppressWarnings({"rawtypes", "unchecked"})
                public static void main(String[] arguments) {
                    Collection collection = new ReadOnly(Arrays.asList(1, 2, 3));
                    System.out.println(collection.containsAll(Arrays.asList(1, 3)));
                    System.out.println(collection.contains(2));
                    System.out.println(collection.isEmpty());
                }
            }
            """.write(to: javaSource, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", classpath, "-d", classes.path, javaSource.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let raw = try java(["-Xverify:all", "-cp", classpath, "RawConsumer"])
            #expect(raw.exitCode == 0, "\(raw.stderr)")
            #expect(raw.stdout == "true\ntrue\nfalse\n")
            #expect(raw.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func kuu4286LowPriorityCtorShimCompilesAndRuns() throws {
        let source = """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        import kotlin.internal.LowPriorityInOverloadResolution

        class LocalDate(val year: Int, val month: Int, val day: Int)

        @LowPriorityInOverloadResolution
        @Deprecated("shim", ReplaceWith("LocalDate(year, month, day)"), level = DeprecationLevel.WARNING)
        fun LocalDate(year: Int, monthNumber: Int, dayOfMonth: Int): LocalDate =
            LocalDate(year = year, month = monthNumber, day = dayOfMonth)

        fun main() {
            println(LocalDate(2024, 1, 15).year)
            println(LocalDate(year = 2022, monthNumber = 6, dayOfMonth = 15).year)
        }
        """
        try assertJVMOutput(source, expected: "2024\n2022\n", mode: .jvmClass)
    }
}
#endif
