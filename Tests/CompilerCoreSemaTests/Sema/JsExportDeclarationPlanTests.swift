@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct JsExportDeclarationPlanTests {
    private static let annotationSource = """
    package kotlin.js

    @Target(AnnotationTarget.FILE, AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY)
    annotation class JsExport
    """

    @Test
    func fileExportChecksSuspendThenParametersThenResultAtFunctionDeclaration() throws {
        let ctx = try semaContext(from: [Self.annotationSource, """
        @file:kotlin.js.JsExport
        package jsplan

        class Hidden

        private suspend fun Hidden.fileExported(first: Long, second: Hidden): Hidden = this
        """], expecting: [
            .error("KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION", containing: "'fileExported'"),
        ], includeStdlib: false)

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION" ||
                $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE"
        }
        let range = try declarationRange(["jsplan", "fileExported"], in: ctx)
        #expect(diagnostics.map(\.severity) == [.error, .warning, .warning, .warning])
        #expect(diagnostics.map(\.message) == [
            "Suspend function 'fileExported' cannot be exported to JavaScript.",
            "The parameter 1 of 'fileExported' type 'Long' is not exportable to JavaScript.",
            "The parameter 2 of 'fileExported' type 'jsplan.Hidden' is not exportable to JavaScript.",
            "The return type of 'fileExported' type 'jsplan.Hidden' is not exportable to JavaScript.",
        ])
        #expect(diagnostics.map(\.primaryRange) == [range, range, range, range])
    }

    @Test
    func fileExportChecksPublicMembersAndExplicitNestedDeclarationsInOrder() throws {
        let ctx = try semaContext(from: [Self.annotationSource, """
        @file:kotlin.js.JsExport
        package jsplan

        class Api(first: Long, second: Char) {
            private val privateProperty: Long = 0L
            internal fun internalMember(value: Long) {}
            protected fun protectedMember(value: Long) {}

            fun publicMember(first: Long, second: Char): Long = first
            val publicProperty: Long = 0L

            class ImplicitNested(value: Long)

            @kotlin.js.JsExport
            class ExplicitNested(value: Long)
        }

        interface Face {
            fun interfaceMember(value: Long)
        }

        object Singleton {
            val objectProperty: Long = 0L
        }

        typealias Alias = Long
        val topLevelProperty: Long = 0L
        """], includeStdlib: false)

        let apiConstructor = try declarationRange(["jsplan", "Api", "<init>"], in: ctx)
        let publicMember = try declarationRange(["jsplan", "Api", "publicMember"], in: ctx)
        let publicProperty = try declarationRange(["jsplan", "Api", "publicProperty"], in: ctx)
        let nestedConstructor = try declarationRange(["jsplan", "Api", "ExplicitNested", "<init>"], in: ctx)
        let interfaceMember = try declarationRange(["jsplan", "Face", "interfaceMember"], in: ctx)
        let objectProperty = try declarationRange(["jsplan", "Singleton", "objectProperty"], in: ctx)
        let topLevelProperty = try declarationRange(["jsplan", "topLevelProperty"], in: ctx)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE", severity: .warning)
        #expect(diagnostics.map(\.message) == [
            "The constructor parameter 1 of 'Api' type 'Long' is not exportable to JavaScript.",
            "The constructor parameter 2 of 'Api' type 'Char' is not exportable to JavaScript.",
            "The parameter 1 of 'publicMember' type 'Long' is not exportable to JavaScript.",
            "The parameter 2 of 'publicMember' type 'Char' is not exportable to JavaScript.",
            "The return type of 'publicMember' type 'Long' is not exportable to JavaScript.",
            "The property 'publicProperty' type 'Long' is not exportable to JavaScript.",
            "The constructor parameter 1 of 'ExplicitNested' type 'Long' is not exportable to JavaScript.",
            "The parameter 1 of 'interfaceMember' type 'Long' is not exportable to JavaScript.",
            "The property 'objectProperty' type 'Long' is not exportable to JavaScript.",
            "The property 'topLevelProperty' type 'Long' is not exportable to JavaScript.",
        ])
        #expect(diagnostics.map(\.primaryRange) == [
            apiConstructor, apiConstructor, publicMember, publicMember, publicMember, publicProperty,
            nestedConstructor, interfaceMember, objectProperty, topLevelProperty,
        ])
    }

    private func declarationRange(_ name: [String], in ctx: CompilationContext) throws -> SourceRange {
        let symbols = try #require(ctx.sema?.symbols)
        let fqName = name.map(ctx.interner.intern)
        let symbol = try #require(symbols.lookup(fqName: fqName))
        return try #require(symbols.symbol(symbol)?.declSite)
    }
}
