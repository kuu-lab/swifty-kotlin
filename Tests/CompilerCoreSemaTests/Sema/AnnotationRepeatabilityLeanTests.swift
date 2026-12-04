#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

final class AnnotationRepeatabilityLeanTests {
    private let repeated = "KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE"
    private let unresolved = "KSWIFTK-SEMA-0022"

    @Test func fileDuplicatesUseResolvedSymbolsAndKeepTheirRanges() throws {
        let ctx = try semaContext(
            from: """
            @file:First
            @file:Second
            @file:UnknownFileMark
            @file:renamed
            @file:Second
            @file:First
            @file:UnknownFileMark
            @file:FileTag
            @file:FileTag
            package example
            import example.First as renamed

            @Target(AnnotationTarget.FILE)
            annotation class First
            @Target(AnnotationTarget.FILE)
            annotation class Second
            @Target(AnnotationTarget.FILE)
            @Repeatable
            annotation class FileTag
            """,
            expecting: [
                .error(repeated, containing: "This annotation is not repeatable.", count: 3),
                .error(unresolved, containing: "UnknownFileMark", count: 2),
            ]
        )

        #expect(ctx.errorDiagnostics.map(\.code) == [repeated, repeated, repeated, unresolved, unresolved])
        try expectRanges(in: ctx, code: repeated, lines: [4, 5, 6], columns: [7, 7, 7], tokens: ["renamed", "Second", "First"])
        try expectRanges(in: ctx, code: unresolved, lines: [3, 7], columns: [7, 7], tokens: ["UnknownFileMark", "UnknownFileMark"])
    }

    @Test func propertyDuplicatesRespectUseSitesAndJvmRepeatable() throws {
        let ctx = try semaContext(
            from: [
                """
                import kotlin.jvm.JvmRepeatable

                @Target(AnnotationTarget.PROPERTY, AnnotationTarget.FIELD, AnnotationTarget.PROPERTY_GETTER)
                annotation class Mark
                typealias Alias = Mark

                @Target(AnnotationTarget.FIELD)
                @JvmRepeatable(JvmTags::class)
                annotation class JvmTag
                @Target(AnnotationTarget.FIELD)
                annotation class JvmTags(val value: Array<JvmTag>)

                @field:Mark
                @get:Mark
                @property:Mark
                @field:Alias
                @Mark
                @get:Alias
                @field:JvmTag
                @field:JvmTag
                val annotated = 1

                @field:Mark
                val another = 2
                """,
                """
                package kotlin.jvm
                annotation class JvmRepeatable(val value: kotlin.reflect.KClass<out Annotation>)
                """,
            ],
            expecting: [.error(repeated, count: 2)]
        )

        try expectRanges(in: ctx, code: repeated, lines: [16, 18], columns: [8, 6], tokens: ["Alias", "Alias"])
    }

    private func expectRanges(
        in ctx: CompilationContext,
        code: String,
        lines: [Int],
        columns: [Int],
        tokens: [String]
    ) throws {
        let ranges = try ctx.diagnosticsWithCode(code, severity: .error).map { try #require($0.primaryRange) }
        let positions = ranges.map { ctx.sourceManager.lineColumn(of: $0.start) }
        #expect(positions.map(\.line) == lines)
        #expect(positions.map(\.column) == columns)
        #expect(ranges.map { String(ctx.sourceManager.slice($0)) } == tokens)
    }
}
#endif
