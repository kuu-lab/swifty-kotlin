@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PrimitiveRangeLibraryIdentityTests {
    private func build(_ source: String, at destination: URL) throws {
        let path = "/virtual/producer.kt"
        let ctx = makeCompilationContext(inputs: [path], moduleName: "Provider", emit: .library,
            outputPath: destination.path, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
    }

    private func consumer(_ source: String, using library: URL) -> CompilationContext {
        let path = "/virtual/consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], moduleName: "Consumer", emit: .kirDump,
            searchPaths: [library.path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test
    func importedScalarExtensionsStayOnScalarsAndRangeResultsSurviveTheBoundary() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Provider.kklib")
        try build("""
        package scalar

        fun Int.toList(): Int = this
        fun Int.take(n: Int): Int = this + n
        fun Int.drop(n: Int): Int = this + n
        fun Int.sorted(): Int = this
        fun Int.first(): String = "bad"
        val Int.start: String get() = "bad"
        fun ints() = 1..3
        fun unsigned() = 1u..3u
        fun chars() = 'a'..'c'
        fun progress() = 3 downTo 1
        """, at: library)

        let ctx = consumer("""
        import scalar.*
        fun list(): List<Int> = (1..3).toList()
        fun head(): Int = (1..3).first()
        fun start(): Int = (1..3).start
        fun control(): Int = 1.toList()
        fun propertyControl(): String = 1.start
        fun fromLibrary(): List<Int> = ints().toList()
        fun value(): Int = ints().start
        fun firstChar(): Char = chars().first
        fun firstUInt(): UInt = unsigned().first
        fun descending(): Int = progress().first
        fun stepped(): Int = (ints() step 2).first
        fun steppedChar(): Char = (chars() step 2).first
        fun steppedUInt(): UInt = (unsigned() step 2).first
        """, using: library)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.warningDiagnostics.contains { $0.code == "KSWIFTK-LIB-0004" })
        #expect(ctx.symbol("kotlin.ranges.IntRange") == nil)
        let module = try #require(ctx.kir)
        for (function, runtime) in [
            ("list", "__kk_range_toList"),
            ("head", "__kk_range_first_orThrow"),
            ("start", "__kk_range_first"),
            ("fromLibrary", "__kk_range_toList"),
            ("value", "__kk_range_first"),
            ("stepped", "__kk_op_step"),
            ("steppedChar", "__kk_char_range_step"),
            ("steppedUInt", "__kk_uint_step"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(name) == runtime
            })
        }

        let missing = consumer("""
        import scalar.*
        fun take(): List<Int> = (1..3).take(1)
        fun drop(): List<Int> = (1..3).drop(1)
        fun sorted(): List<Int> = (1..3).sorted()
        """, using: library)
        try runSema(missing)
        assertExpectedDiagnostics([.error("KSWIFTK-SEMA-0024", count: 3)], in: missing)
    }

    @Test
    func importedRangeClassRetainsInheritedAndExtensionMembers() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Provider.kklib")
        try build("""
        package kotlin.ranges
        open class IntProgression {
            val mark: String get() = "member"
            fun trace(): String = mark
        }
        class IntRange : IntProgression()
        fun IntProgression.show(): String = mark
        """, at: library)
        let ctx = consumer("""
        import kotlin.ranges.*
        fun Int.trace(): Int = this
        val Int.mark: Int get() = this
        fun Int.show(): Int = this
        fun member(): String = (1..3).trace()
        fun property(): String = (1..3).mark
        fun extension(): String = (1..3).show()
        fun safe(r: IntRange?): String? = r?.trace()
        fun ordinary(): Int = 1.trace()
        """, using: library)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ctx.symbol("kotlin.ranges.IntRange") != nil)
    }
}
