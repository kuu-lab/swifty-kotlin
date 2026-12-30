@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct CallableReferenceSpecializationContractTests {
    @Test func boundAndUnboundGenericMembersKeepSpecializedSignature() throws {
        let ctx = try semaContext(from: """
        class Box<T> { fun echo(value: T): T = value }
        fun refs(box: Box<String>) {
            val bound = box::echo
            val unbound = Box<String>::echo
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let box = try #require(ctx.symbol("Box"))
        let refs = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(id),
                  ctx.interner.resolve(member) == "echo" else { return nil }
            return id
        }
        #expect(refs.count == 2)
        #expect(refs.filter { sema.bindings.isUnboundCallableRef($0) }.count == 1)
        for ref in refs {
            let symbol = try #require(sema.bindings.identifierSymbol(for: ref))
            #expect(sema.symbols.parentSymbol(for: symbol) == box)
            let type = try #require(sema.bindings.exprType(for: ref))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected a specialized function type")
                continue
            }
            #expect(function.returnType == sema.types.stringType)
            if sema.bindings.isUnboundCallableRef(ref) {
                #expect(function.params.count == 2)
                #expect(function.params.last == sema.types.stringType)
                guard let receiver = function.params.first,
                      case let .classType(classType) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected explicit Box receiver")
                    continue
                }
                #expect(classType.classSymbol == box)
                #expect(classType.args == [.invariant(sema.types.stringType)])
            } else {
                #expect(function.params == [sema.types.stringType])
            }
        }
    }
    @Test
    func rigidGenericInputsDoNotMaskApplicableExtensions() throws {
        let ctx = try semaContext(from: """
        class Box<T> { fun select(x: Holder<T>): Unit {} }
        class Holder<T>(val value: T)
        fun <T> Box<T>.select(x: (T) -> Unit): Unit {}
        fun <T> ref(box: Box<T>): ((T) -> Unit) -> Unit = box::select
        fun <T> refMember(box: Box<T>): (Holder<T>) -> Unit = box::select
        fun <T> refUnbound(): (Box<T>, (T) -> Unit) -> Unit = Box<T>::select
        fun <T> refUnboundMember(): (Box<T>, Holder<T>) -> Unit = Box<T>::select
        fun unique(value: Int) {}
        fun <T> consume(block: (T) -> Unit) {}
        fun infer() = consume(::unique)
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            let id = ExprID(rawValue: Int32(index))
            guard case .callableRef = ast.arena.expr(id) else { return nil }
            return sema.bindings.callableReferenceBinding(for: id)?.chosenCallee
                ?? sema.bindings.identifierSymbol(for: id)
        }
        #expect(references.count == 5)
        #expect(references.compactMap { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve) } == [
            ["select"], ["Box", "select"], ["select"], ["Box", "select"], ["unique"],
        ])
    }

}
