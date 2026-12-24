#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ObjectLiteralAnnotatedPropertyTests {
    private func objectLiteralProperties(_ source: String) throws -> [(String, PropertyDecl)] {
        let fakePath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [fakePath], includeStdlib: false)
        _ = context.sourceManager.addFile(path: fakePath, contents: Data(source.utf8))
        try runFrontend(context)
        let ast = try #require(context.ast)

        return ast.arena.exprs.flatMap { expression -> [(String, PropertyDecl)] in
            guard case let .objectLiteral(_, declID, _) = expression,
                  let declID,
                  case let .objectDecl(objectDecl)? = ast.arena.decl(declID)
            else {
                return []
            }
            return objectDecl.memberProperties.compactMap { propertyID in
                guard case let .propertyDecl(property)? = ast.arena.decl(propertyID) else {
                    return nil
                }
                return (context.interner.resolve(property.name), property)
            }
        }
    }

    @Test
    func annotatedPropertiesAreRegisteredWithTheirAnnotations() throws {
        let properties = try objectLiteralProperties("""
        annotation class My
        fun foo(): Int {
            val explicit = object { @My val bar: Int = 0 }
            val inferred = object { @My val bar = 1 }
            return explicit.bar + inferred.bar
        }
        """)
        let bars = properties.filter { $0.0 == "bar" }.map(\.1)

        #expect(bars.count == 2, "expected both annotated object-literal properties in the AST")
        #expect(bars.allSatisfy { $0.annotations.map(\.name) == ["My"] })
        #expect(bars.allSatisfy { $0.initializer != nil })
        #expect(bars.filter { $0.type != nil }.count == 1)
        #expect(bars.filter { $0.type == nil }.count == 1)
    }
}

@Suite
struct ObjectLiteralInitBlockTests {
    private func objectLiteralDecls(_ source: String) throws -> [ObjectDecl] {
        let fakePath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [fakePath], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: fakePath, contents: Data(source.utf8))
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.compactMap { expr -> ObjectDecl? in
            guard case let .objectLiteral(_, declID, _) = expr,
                  let declID,
                  case let .objectDecl(objectDecl)? = ast.arena.decl(declID)
            else { return nil }
            return objectDecl
        }
    }

    @Test func initBlocksAreCollectedInDeclarationOrder() throws {
        let decls = try objectLiteralDecls("""
        interface G { fun greet(): String }
        fun main() {
            val g = object : G {
                val a = 1
                init { println("init 1") }
                val b = 2
                init { println("init 2") }
                override fun greet() = "hi"
            }
            val one = object { init { println("x") }; val v = 1 }
        }
        """)
        #expect(decls.count == 2)
        let g = try #require(decls.first { $0.memberFunctions.count == 1 })
        #expect(g.memberProperties.count == 2)
        #expect(g.initBlocks.count == 2)
        #expect(g.classBodyInitOrder == [.property(0), .initBlock(0), .property(1), .initBlock(1)])

        let one = try #require(decls.first { $0.memberFunctions.isEmpty })
        #expect(one.initBlocks.count == 1)
        #expect(one.classBodyInitOrder == [.initBlock(0), .property(0)])
    }
}

@Suite
struct ObjectLiteralNestedInnerClassTests {
    @Test(arguments: [false, true])
    func nestedInnerClassIsRetainedInEitherDeclarationOrder(_ innerClassFirst: Bool) throws {
        let members = innerClassFirst
            ? """
                inner class A(val ok: String)
                val a = A("OK")
                """
            : """
                val a = A("OK")
                inner class A(val ok: String)
                """
        let ctx = try loweringContext(from: """
        fun box(): String {
            return object {
                \(members)
            }.a.ok
        }
        """, includeStdlib: false)

        let errors = ctx.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .map { "\($0.code): \($0.message)" }
        #expect(!ctx.diagnostics.hasError, "Got: \(errors)")
        let ast = try #require(ctx.ast)
        let objectDeclCandidates = ast.arena.exprs.compactMap { expr -> ObjectDecl? in
            guard case let .objectLiteral(_, declID, _) = expr,
                  let declID,
                  case let .objectDecl(decl)? = ast.arena.decl(declID),
                  decl.nestedClasses.count == 1
            else {
                return nil
            }
            return decl
        }
        let objectDecl = try #require(objectDeclCandidates.first)

        #expect(objectDecl.memberProperties.count == 1)
        let propertyID = try #require(objectDecl.memberProperties.first)
        guard case let .propertyDecl(property)? = ast.arena.decl(propertyID) else {
            Issue.record("Expected the anonymous object's `a` property.")
            return
        }
        #expect(property.initializer != nil)

        let nestedClassID = try #require(objectDecl.nestedClasses.first)
        guard case let .classDecl(nestedClass)? = ast.arena.decl(nestedClassID) else {
            Issue.record("Expected nested class `A`.")
            return
        }
        #expect(ctx.interner.resolve(nestedClass.name) == "A")
        #expect(nestedClass.isInner)
        #expect(nestedClass.memberProperties.count == 1)

        let okAccesses = ast.arena.exprs.enumerated().compactMap { rawID, expr -> (ExprID, SymbolID)? in
            guard case let .memberCall(_, callee, _, args, _) = expr,
                  ctx.interner.resolve(callee) == "ok",
                  args.isEmpty
            else {
                return nil
            }
            let exprID = ExprID(rawValue: Int32(rawID))
            let symbol = ctx.sema?.bindings.identifierSymbol(for: exprID)
                ?? ctx.sema?.bindings.callBinding(for: exprID)?.chosenCallee
            return symbol.map { (exprID, $0) }
        }
        #expect(okAccesses.count == 1)
        let nestedPropertyID = try #require(nestedClass.memberProperties.first)
        let nestedPropertySymbol = try #require(ctx.sema?.bindings.declSymbols[nestedPropertyID])
        #expect(okAccesses.first?.1 == nestedPropertySymbol)
    }
}

@Suite struct ObjectLiteralNestedInterfaceDelegationTests {
    @Test(arguments: ["val inner", "var inner", "val inner: Iface"])
    func nestedInterfaceDelegateRemainsInPropertyInitializer(_ propertyHeader: String) throws {
        let source = """
        interface Iface { fun f(): Int }
        class Impl : Iface { override fun f() = 1 }
        fun main() {
            val o = object {
                \(propertyHeader) = object : Iface by Impl() { }
                fun g() = inner.f()
            }
            println(o.g())
        }
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let outerDecls = ast.arena.exprs.compactMap { expr -> ObjectDecl? in
            guard case let .objectLiteral(_, declID, _) = expr,
                  let declID,
                  case let .objectDecl(decl)? = ast.arena.decl(declID),
                  !decl.memberProperties.isEmpty
            else { return nil }
            return decl
        }
        let outer = try #require(outerDecls.first)
        #expect(outer.memberProperties.count == 1)
        #expect(outer.memberFunctions.count == 1)
        let propertyID = try #require(outer.memberProperties.first)
        guard case let .propertyDecl(property)? = ast.arena.decl(propertyID) else {
            Issue.record("Expected the inner member property")
            return
        }
        #expect(property.delegateExpression == nil)
        let initializer = try #require(property.initializer)
        guard case let .objectLiteral(_, innerDeclID, _)? = ast.arena.expr(initializer),
              let innerDeclID,
              case let .objectDecl(inner)? = ast.arena.decl(innerDeclID)
        else {
            Issue.record("Expected an object literal initializer")
            return
        }
        #expect(inner.superTypeEntries.compactMap(\.delegateExpression).count == 1)
    }
}
#endif
