#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct AbstractMemberDelegationTests {
    @Test func delegationMatchesSpecializedSuspendMemberExtension() throws {
        _ = try semaContext(from: """
        interface Provided<R> {
            suspend fun R.read(index: Int): String
            val R.label: String
            var R.value: Int
        }
        interface Required {
            suspend fun String.read(index: Int): String
            val String.label: String
            var String.value: Int
        }
        class Delegating(delegate: Provided<String>) : Provided<String> by delegate, Required
        """, includeStdlib: false)
    }

    @Test func delegationDiagnosesMismatchedMemberExtensionShapes() throws {
        _ = try semaContext(from: """
        interface Provided { suspend fun String.read(index: Int): String }
        interface DifferentReceiver { suspend fun Int.read(index: Int): String }
        interface NoReceiver { suspend fun read(index: Int): String }
        interface NonSuspend { fun String.read(index: Int): String }
        class WrongReceiver(delegate: Provided) : Provided by delegate, DifferentReceiver
        class MissingReceiver(delegate: Provided) : Provided by delegate, NoReceiver
        class WrongSuspension(delegate: Provided) : Provided by delegate, NonSuspend
        """, expecting: [
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'WrongReceiver'"),
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'MissingReceiver'"),
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'WrongSuspension'"),
        ], includeStdlib: false)
    }

    private static let traversalContext = Result {
        let ctx = makeContextFromSource("""
            open class MapAdapter<K, V>(private val delegate: MutableMap<K, V>) :
                MutableMap<K, V> by delegate
            class InheritedMapAdapter<K, V>(delegate: MutableMap<K, V>) : MapAdapter<K, V>(delegate)

            interface Root { fun read(): Int }
            interface Left : Root
            interface Right : Root
            interface Diamond : Left, Right
            interface Unrelated { fun missing(): Int }
            open class Base(private val delegate: Diamond) : Diamond by delegate
            class Derived(delegate: Diamond) : Base(delegate), Diamond by delegate
            class Missing(delegate: Diamond) : Base(delegate), Diamond by delegate, Unrelated
            """)
        try runSema(ctx)
        return ctx
    }

    private func traversalContext() throws -> CompilationContext {
        try Self.traversalContext.get()
    }

    @Test
    func delegatedMutableMapCoversMapParentAndSuperclassDelegation() throws {
        let ctx = try traversalContext()
        let abstractErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-ABSTRACT")
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }

    @Test
    func inheritedDiamondAndRepeatedDelegationOnlyReportUnrelatedMissingMember() throws {
        let ctx = try traversalContext()
        let abstractErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-ABSTRACT")
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }
}

@Suite
struct InheritedPropertyVisibilityLeanTests {
    @Test
    func inheritedProtectedVisibilitySkipsPrivateShadowAcrossMultipleGenerations() throws {
        _ = try semaContext(
            from: """
            interface PrivateShadow {
                private val value: Int get() = 0
            }
            open class Base {
                protected open var value: Int = 1
            }
            open class Middle : Base() {
                override var value: Int = 2
            }
            class Leaf : PrivateShadow, Middle() {
                override var value: Int = 3
                    public set
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0477", containing: "setter visibility cannot be more permissive")],
            includeStdlib: false
        )
    }

    @Test
    func explicitIntermediateVisibilityStopsInheritance() throws {
        _ = try semaContext(
            from: """
            open class Base {
                protected open var value: Int = 1
            }
            open class Middle : Base() {
                public override var value: Int = 2
            }
            class Leaf : Middle() {
                override var value: Int = 3
                    public set
            }
            """,
            includeStdlib: false
        )
    }

    @Test
    func importedProtectedPropertyRetainsSetterDiagnostic() throws {
        let producer = try semaContext(
            from: """
            package visibilityfixture
            open class Base {
                protected open var value: Int = 1
            }
            """,
            moduleName: "VisibilityLibrary",
            includeStdlib: false
        )
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "VisibilityLibrary",
            interner: producer.interner, functionLinkNames: [:], includeSynthetic: false
        ).filter { $0.fqName == "visibilityfixture" || $0.fqName.hasPrefix("visibilityfixture.") }
        try #require(records.contains { $0.fqName == "visibilityfixture.Base.value" })

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try """
        {"formatVersion":2, "sourceVarargStorageABI": "array-v1","moduleName":"VisibilityLibrary","metadata":"metadata.bin"}
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try encoder.serializeCompactIndexed(records).write(to: directory.appendingPathComponent("metadata.bin"))

        try withTemporaryFile(contents: """
        import visibilityfixture.Base
        class Leaf : Base() {
            override var value: Int = 2
                public set
        }
        """) { path in
            let ctx = makeCompilationContext(
                inputs: [path], moduleName: "VisibilityConsumer", searchPaths: [directory.path], includeStdlib: false
            )
            try runSema(ctx)
            assertExpectedDiagnostics(
                [.error("KSWIFTK-SEMA-0477", containing: "setter visibility cannot be more permissive")],
                in: ctx
            )
        }
    }
}
#endif
