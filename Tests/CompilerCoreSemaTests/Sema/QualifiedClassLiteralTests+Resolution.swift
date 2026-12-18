@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension QualifiedClassLiteralTests {
    @Test
    func importedRootBeatsPackagePathThroughCallableScope() throws {
        let ctx = try semaContext(from: [
            "package chosen\nclass Outer { class Nested { class Deep } }",
            "package Outer.Nested\nclass Deep",
            """
            package consumer
            import chosen.Outer
            fun use(): Any {
                fun Outer() = 0
                return Outer.Nested.Deep::class
            }
            """,
        ], includeStdlib: false)
        let (ref, sema) = try classLiteral(in: ctx)
        let target = try #require(sema.symbols.lookup(fqName:
            ["chosen", "Outer", "Nested", "Deep"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.bindings.classRefTargetType(for: ref) == sema.types.make(.classType(ClassType(classSymbol: target))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    @Test
    func missingClassifierSegmentDoesNotResumePackageLookup() throws {
        let ctx = try semaContext(from: """
        class Outer { class Nested }
        fun use() = Outer.Nested.Missing::class
        """, expecting: [.error(containing: "Missing")], includeStdlib: false)
        let (ref, sema) = try classLiteral(in: ctx)
        #expect(sema.bindings.classRefTargetType(for: ref) == nil)
        #expect(sema.bindings.exprType(for: ref) == sema.types.errorType)
    }

    @Test
    func extensionPropertyWithoutReceiverDoesNotHidePackageRoot() throws {
        let ctx = try semaContext(from: [
            "package space.nested\nclass Item",
            """
            package consumer
            val String.space: Int get() = 0
            fun use() = space.nested.Item::class
            """,
        ], includeStdlib: false)
        let (ref, sema) = try classLiteral(in: ctx)
        let target = try #require(sema.symbols.lookup(fqName:
            ["space", "nested", "Item"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.bindings.classRefTargetType(for: ref) == sema.types.make(.classType(ClassType(classSymbol: target))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    private func classLiteral(in ctx: CompilationContext) throws -> (ExprID, SemaModule) {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        return (ref, sema)
    }
}
