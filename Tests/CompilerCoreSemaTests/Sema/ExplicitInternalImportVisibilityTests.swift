@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ExplicitInternalImportVisibilityTests {
    @Test(arguments: [
        ("import lib.Mark\nfun run() = 1", [1]),
        ("import lib.hidden\nfun run() = hidden()", [1, 2]),
        ("import lib.hidden as renamed\nfun run() = renamed()", [1, 2]),
        ("""
        @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        import lib.hidden
        fun run() = hidden()
        """, []),
        ("""
        import lib.hidden
        @Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        fun run() = hidden()
        """, [1]),
        ("""
        import lib.hidden as renamed
        @Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        fun run() = renamed()
        """, [1]),
        ("import lib.*\nfun run() = visible()", []),
        ("import lib.*\nfun run() = hidden()", [2]),
        ("import lib.visible\nfun run() = visible()", []),
    ])
    func reportsEachUnsuppressedReference(source: String, expectedLines: [Int]) throws {
        let ctx = makeContextFromSource(source)
        _ = ctx.sourceManager.addFile(
            path: "Library.kt",
            contents: Data("""
            package lib
            internal annotation class Mark
            internal fun hidden(): Int = 42
            fun visible(): Int = 1
            internal fun visible(value: Int): Int = value
            """.utf8),
            origin: .bundledStdlib
        )
        _ = ctx.sourceManager.addFile(
            path: "Suppress.kt",
            contents: Data("""
            package kotlin
            @kotlin.annotation.Target(kotlin.annotation.AnnotationTarget.FILE, kotlin.annotation.AnnotationTarget.FUNCTION)
            annotation class Suppress(vararg val names: String)
            """.utf8),
            origin: .bundledStdlib
        )

        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0044", count: expectedLines.count))
        let lines = errors.compactMap { error in
            error.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(lines.sorted() == expectedLines)
    }

    @Test
    func sameModuleInternalImportRemainsAccessible() throws {
        let ctx = makeContextFromSources([
            "package lib\ninternal fun hidden(): Int = 42",
            "package client\nimport lib.hidden\nfun run() = hidden()",
        ])

        try runSema(ctx)

        #expect(ctx.errorDiagnostics.isEmpty)
    }
}
