@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct JvmRecordDiagnosticRangeTests {
    @Test
    func usesDeclarationSupertypeAndFieldRangesInOrder() throws {
        let recordCode = "KSWIFTK-SEMA-JVM-RECORD"
        let additionalFieldMessage = "@JvmRecord cannot declare additional instance fields."
        let messages = [
            "@JvmRecord constructor properties must be val.",
            "Only the last @JvmRecord constructor parameter may be vararg.",
            "@JvmRecord cannot extend a class.",
            "@JvmRecord cannot delegate an interface.",
        ]
        let context = try semaContext(
            from: [
                "package kotlin.jvm\nannotation class JvmRecord",
                """
                import kotlin.jvm.JvmRecord

                open class Base
                interface Marker
                interface Tag

                @JvmRecord
                data class Composite(var first: Int, vararg val rest: Int, val tag: Tag) : Base(), Marker, Tag by tag {
                    val left = first
                    val computed: Int get() = first
                    val right = first
                }
                """,
            ],
            expecting: messages.map { .error(recordCode, containing: $0) }
                + [.error(recordCode, containing: additionalFieldMessage, count: 2)],
            includeStdlib: false
        )
        let diagnostics = context.diagnosticsWithCode(recordCode, severity: .error)
        #expect(diagnostics.map(\.message) == messages + [additionalFieldMessage, additionalFieldMessage])

        let ast = try #require(context.ast)
        let record = try #require(ast.arena.decls.lazy.compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(value) = declaration,
                  context.interner.resolve(value.name) == "Composite" else { return nil }
            return value
        }.first)
        let fields = record.memberProperties.compactMap { propertyID -> SourceRange? in
            guard case let .propertyDecl(property) = ast.arena.decl(propertyID),
                  ["left", "right"].contains(context.interner.resolve(property.name)) else { return nil }
            return property.range
        }
        try #require(fields.count == 2)
        try #require(record.superTypeEntries.count == 3)
        let base = try #require(record.superTypeEntries[0].range)
        let delegate = try #require(record.superTypeEntries[2].range)
        #expect(diagnostics.map(\.primaryRange) == [record.range, record.range, base, delegate, fields[0], fields[1]])
    }
}
