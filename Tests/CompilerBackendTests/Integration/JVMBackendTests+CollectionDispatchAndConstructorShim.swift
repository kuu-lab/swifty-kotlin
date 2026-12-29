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
    func kuu4286LowPriorityCtorShimCompilesAndRuns() throws {
        let source = """
        import kotlin.internal.LowPriorityInOverloadResolution

        class LocalDate(val year: Int, val month: Int, val day: Int)

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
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
