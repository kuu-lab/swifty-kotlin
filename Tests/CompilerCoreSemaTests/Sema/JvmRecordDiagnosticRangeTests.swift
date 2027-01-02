@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation
import TestStdlibCache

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
                + [.error(recordCode, containing: additionalFieldMessage, count: 2),
                   .error("KSWIFTK-SEMA-DATA-CTOR-VARARG")],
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

@Suite
struct JvmRecordValidationTests {
    @Test
    func acceptsDataClassesAndResolvedAnnotations() throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let sources = [
            """
            import kotlin.jvm.JvmRecord as Record
            interface Tag
            @Record data class Point(val x: Int, val y: Int) : Tag {
                val total: Int get() = x + y
                var computed: Int
                    get() = x
                    set(value) {}
                constructor() : this(0, 0)
                companion object { val count = 0 }
            }
            class Outer { @kotlin.jvm.JvmRecord data class Nested(val x: Int) }
            @JvmRecord data class PrivateConstructor private constructor(val x: Int)
            @JvmRecord value class FullValueRecord(val x: Int, val y: Int)
            """,
            """
            @Target(AnnotationTarget.CLASS)
            annotation class JvmRecord
            @JvmRecord class Other(val x: Int)
            """,
        ]
        for source in sources {
            let ctx = try semaContext(from: source, frontendFlags: ["full-value-classes"], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func rejectsInvalidRecordShapes() throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        @JvmRecord class NotData(val x: Int)
        @JvmRecord data class Mutable(var x: Int)
        @JvmRecord data class AdditionalField(val x: Int) { val y: Int = x }
        @JvmRecord data class DelegatedField(val x: Int) { val y: Int by lazy { x } }
        @JvmRecord data class GetterField(val x: Int) {
            val y: Int = x
                get() = field
        }
        @JvmRecord data class SetterField(val x: Int) {
            var y: Int = x
                get() = x
                set(value) { field = value }
        }
        open class Base
        @JvmRecord data class Inherits(val x: Int) : Base()
        @JvmRecord data class ExplicitAny(val x: Int) : Any()
        interface Tag
        @JvmRecord data class Delegates(val x: Int, val tag: Tag) : Tag by tag
        @JvmRecord interface NotAClass
        fun local() { @JvmRecord data class Local(val x: Int) }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-JVM-RECORD", atLeast: true)], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-JVM-RECORD")
        #expect(errors.count == 11, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let classNames = ["NotData", "Mutable", "AdditionalField", "DelegatedField", "GetterField",
                          "SetterField", "Inherits", "ExplicitAny", "Delegates", "Local"]
        for name in classNames {
            let declaration = try #require(ast.arena.decls.compactMap { decl -> ClassDecl? in
                guard case let .classDecl(record) = decl, ctx.interner.resolve(record.name) == name else { return nil }
                return record
            }.first)
            #expect(errors.filter { error in
                error.primaryRange.map { declaration.range.contains($0) } ?? false
            }.count == 1, "Expected one @JvmRecord error for \(name): \(errors)")
        }
        let interface = try #require(ast.arena.decls.compactMap { decl -> InterfaceDecl? in
            guard case let .interfaceDecl(value) = decl, ctx.interner.resolve(value.name) == "NotAClass" else { return nil }
            return value
        }.first)
        #expect(errors.filter { error in
            error.primaryRange.map { interface.range.contains($0) } ?? false
        }.count == 1, "Expected one @JvmRecord error for NotAClass: \(errors)")
    }

    @Test
    func deferredValidationPreservesOtherAnnotationChecks() throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        import kotlin.jvm.JvmRecord as Record
        @Target(AnnotationTarget.FUNCTION) annotation class OnlyFunction
        @Target(AnnotationTarget.CLASS) annotation class Once

        @Record @OnlyFunction data class BadClassTarget(val x: Int)
        @Record data class BadMemberTarget(val x: Int) {
            @OnlyFunction val computed: Int get() = x
        }
        @Record data class Container(val x: Int) {
            @Record @OnlyFunction data class Nested(val y: Int)
        }
        @Record @Once @Once data class RepeatedOther(val x: Int)
        @Record @Record data class RepeatedRecord(val x: Int)
        @Record data class ShadowField(val x: Int) {
            val computed: Int get() { val field = x + 1; return field }
        }
        @Record class InvalidAlias(val x: Int)
        @kotlin.jvm.JvmRecord class InvalidQualified(val x: Int)
        fun local() { @Record data class Local(val x: Int) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            let diagnostics = ctx.diagnostics.diagnostics
            let records = diagnostics.filter { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }
            #expect(records.count == 3, "\(diagnostics)")
            #expect(records.filter { $0.message.contains("data or full value") }.count == 2, "\(records)")
            #expect(records.filter { $0.message.contains("local class") }.count == 1, "\(records)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }.count == 3, "\(diagnostics)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE" }.count == 2, "\(diagnostics)")
        }
    }

    private func makeNoStdlibContext(
        _ sources: [String],
        emit: EmitMode = .kirDump,
        jvmTarget: JVMTarget? = nil
    ) -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let paths = sources.indices.map { directory.appendingPathComponent("input\($0).kt").path }
        let context = makeCompilationContext(
            inputs: paths,
            emit: emit,
            includeStdlib: false,
            jvmTarget: jvmTarget
        )
        for (path, source) in zip(paths, sources) {
            _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return context
    }

    private func makeJvmRecordNoStdlibContext(
        _ source: String,
        emit: EmitMode = .kirDump,
        jvmTarget: JVMTarget? = nil
    ) -> CompilationContext {
        makeNoStdlibContext([
            "package kotlin.jvm\nannotation class JvmRecord",
            "import kotlin.jvm.JvmRecord\n" + source,
        ], emit: emit, jvmTarget: jvmTarget)
    }

    @Test
    func jvmTargetGateAndRecordShapeDiagnostics() throws {
        let target15 = makeJvmRecordNoStdlibContext(
            "@JvmRecord data class TargetGate(val x: Int)",
            emit: .jvmClass,
            jvmTarget: .java15
        )
        try runSema(target15)
        let target15Errors = target15.diagnosticsWithCode("KSWIFTK-SEMA-JVM-RECORD")
        #expect(target15Errors.count == 1, "\(target15.diagnostics.diagnostics)")
        #expect(target15Errors.first?.message.contains("JVM target 16 or later") == true)

        let target16 = makeJvmRecordNoStdlibContext(
            "@JvmRecord data class TargetGate(val x: Int)",
            emit: .jvmClass,
            jvmTarget: .java16
        )
        try runSema(target16)
        #expect(!target16.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }, "\(target16.diagnostics.diagnostics)")

        let inner = makeJvmRecordNoStdlibContext("""
        class Outer {
            @JvmRecord inner data class InnerRecord(val x: Int)
        }
        """)
        try runSema(inner)
        let innerErrors = inner.diagnosticsWithCode("KSWIFTK-SEMA-JVM-RECORD")
        #expect(innerErrors.count == 1, "\(inner.diagnostics.diagnostics)")
        #expect(innerErrors.first?.message.contains("final, non-inner") == true)
    }

    @Test
    func compositeDiagnosticsPreserveDeclarationOrder() throws {
        let ctx = makeJvmRecordNoStdlibContext("""
        open class Base
        interface Tag

        @JvmRecord
        data class Composite(vararg var values: Int, val tag: Tag) : Base(), Tag by tag {
            val extra: Int = tag.hashCode()
        }

        @JvmRecord
        data class LastVararg(val first: Int, vararg val rest: String)
        """)
        try runSema(ctx)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-JVM-RECORD")
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-DATA-CTOR-VARARG", severity: .error).count == 2)
        #expect(errors.map(\.message) == [
            "@JvmRecord constructor properties must be val.",
            "Only the last @JvmRecord constructor parameter may be vararg.",
            "@JvmRecord cannot extend a class.",
            "@JvmRecord cannot delegate an interface.",
            "@JvmRecord cannot declare additional instance fields.",
        ], "\(ctx.diagnostics.diagnostics)")
    }
}
