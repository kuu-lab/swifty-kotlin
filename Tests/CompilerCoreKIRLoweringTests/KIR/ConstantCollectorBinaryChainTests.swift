@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ConstantCollectorBinaryChainTests {
    @Test
    func longConstStringConcatenationFoldsOnAThinStack() throws {
        let terms = (0 ..< 2000).map { "t\($0);" }
        let source = "const val packed =\n    " + terms.map { "\"\($0)\"" }.joined(separator: " +\n    ")
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)
        let initializer = try initializer(of: ctx)

        let box = ThinStackFoldBox { ConstantCollector().literalConstantExpr(initializer, ast: ast, interner: ctx.interner) }
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.run()
            done.signal()
        }
        thread.stackSize = 512 << 10
        thread.start()
        done.wait()

        #expect(box.value == .stringLiteral(ctx.interner.intern(terms.joined())))
    }

    @Test(arguments: [
        ("10 - 3 - 2", KIRExprKind.intLiteral(5)),
        ("'z' - 'a' + 1 - 10", KIRExprKind.intLiteral(16)),
        ("'a' + 5 - 2", KIRExprKind.charLiteral(100)),
        ("2147483647 + 1 + 1L", KIRExprKind.longLiteral(-2147483647)),
        ("1 + 2 + 3L == 6L", KIRExprKind.boolLiteral(true)),
    ])
    func leftAssociativeChainsFoldFromTheLeftmostOperand(expression: String, expected: KIRExprKind) throws {
        #expect(try fold(expression) == expected)
    }

    @Test(arguments: ["\"a\" + 1 + 'b'", "unknown + 1 + 2", "1 + unknown + 2", "1 + 2 + unknown"])
    func chainsWithAnUnfoldableStepAreRejected(expression: String) throws {
        #expect(try fold(expression) == nil)
    }

    @Test
    func mixedStringIntCharConcatenationKeepsOperandOrder() throws {
        let ctx = makeContextFromSource("const val mixed = \"a\" + 1 + 'b' + 2 + \"c\"", includeStdlib: true)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let symbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("mixed")]))

        #expect(sema.symbols.constValueExprKind(for: symbol) == .stringLiteral(ctx.interner.intern("a1b2c")))
    }

    private func fold(_ expression: String) throws -> KIRExprKind? {
        let ctx = makeContextFromSource("val value = \(expression)", includeStdlib: false)
        try runFrontend(ctx)
        let initializer = try initializer(of: ctx)
        return ConstantCollector().literalConstantExpr(initializer, ast: try #require(ctx.ast), interner: ctx.interner)
    }

    private func initializer(of ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let declID = try #require(ast.files.flatMap(\.topLevelDecls).first)
        guard case let .propertyDecl(property) = ast.arena.decl(declID) else {
            throw CocoaError(.featureUnsupported)
        }
        return try #require(property.initializer)
    }
}

private final class ThinStackFoldBox: @unchecked Sendable {
    let body: () -> KIRExprKind?
    var value: KIRExprKind?

    init(_ body: @escaping () -> KIRExprKind?) {
        self.body = body
    }

    func run() {
        value = body()
    }
}
