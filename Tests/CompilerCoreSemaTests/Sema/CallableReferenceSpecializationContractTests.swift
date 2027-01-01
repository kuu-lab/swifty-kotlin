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

    // The same expected input layout must serve both packed and scalar
    // adaptations, including receiver offsets and erased primitive inputs.
    @Test
    func contextualCallableShapesKeepExactMappingAndTypes() throws {
        let ctx = try semaContext(from: """
        class Box<T>(val seed: T) { fun echo(value: T = seed): T = value }
        fun collect(vararg values: Int): Int = values[0]
        fun <T> generic(vararg values: T): T = values[0]
        fun useAny(value: Any): Any = value
        fun <T> identity(value: T): T = value
        fun refs(b: Box<String>) {
            val bound: () -> String = b::echo
            val unbound: (Box<String>, String) -> String = Box<String>::echo
            val packed: (IntArray) -> Int = ::collect
            val scalar: (Int) -> Int = ::collect
            val two: (Int, Int) -> Int = ::collect
            val gen: (String, String) -> String = ::generic
            val erased: (Int) -> Any = ::useAny
            val rigid: (Int) -> Int = ::identity
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(id),
                  ["echo", "collect", "generic", "useAny", "identity"].contains(ctx.interner.resolve(member))
            else { return nil }
            return id
        }
        try #require(references.count == 8)
        let mappings: [[Int: Int]?] = [[:], [0: 0], nil, [0: 0], [0: 0, 1: 0], [0: 0, 1: 0], [0: 0], [0: 0]]
        let adapters = [true, false, false, true, true, true, true, true]
        let resultTypes = [sema.types.stringType, sema.types.stringType, sema.types.intType,
                           sema.types.intType, sema.types.intType, sema.types.stringType,
                           sema.types.anyType, sema.types.intType]
        let paramCounts = [0, 2, 1, 1, 2, 2, 1, 1]
        for (index, ref) in references.enumerated() {
            let type = try #require(sema.bindings.exprType(for: ref))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected a contextual callable function")
                continue
            }
            #expect(function.returnType == resultTypes[index])
            #expect(function.params.count == paramCounts[index])
            #expect(function.receiver == nil)
            #expect(function.contextReceivers.isEmpty)
            #expect(sema.bindings.isUnboundCallableRef(ref) == (index == 1))
            let binding = sema.bindings.callableReferenceBinding(for: ref)
            #expect((binding?.isCallableReferenceAdapter ?? false) == adapters[index])
            if let mapping = mappings[index] {
                #expect(binding?.parameterMapping == mapping)
            }
        }
        let erased = try #require(sema.bindings.exprType(for: references[6]))
        guard case let .functionType(function) = sema.types.kind(of: erased) else {
            Issue.record("Expected the erased-argument adapter type")
            return
        }
        #expect(function.params == [sema.types.intType])
    }

}

#if canImport(Testing)
@Suite
struct CallableReferenceFunctionAliasTests {
    @Test func unqualifiedFunctionAliasUsesOrdinaryExtensionPropertyApplicability() throws {
        let ctx = try semaContext(from: """
        typealias Receiver = kotlin.Int.() -> String
        typealias Int = Receiver
        typealias Nominal = Box
        class Box(val item: String)
        val Receiver.baz: String get() = "a"
        fun Receiver.pick(): String = "b"
        fun property(): (Receiver) -> String = Receiver::baz
        fun function(): (Receiver) -> String = Receiver::pick
        fun namesake(): (Receiver) -> String = Int::baz
        fun nominal(): (Nominal) -> String = Nominal::item
        fun shadow(Receiver: Receiver): () -> String = Receiver::baz
        """, includeStdlib: false)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return id
        }
        try #require(references.count == 5)
        for reference in references {
            guard case let .callableRef(_, member, _) = ast.arena.expr(reference),
                  case let .symbol(target)? = sema.bindings.callableTargets[reference],
                  let targetSymbol = sema.symbols.symbol(target)
            else {
                Issue.record("Expected ordinary declared callable reference target.")
                continue
            }
            #expect(targetSymbol.name == member)
            let memberName = ctx.interner.resolve(member)
            #expect(sema.bindings.callableRefKind(for: reference) == (memberName == "pick" ? .functionRef : .propertyRef))
        }
        let unbound = references.filter { sema.bindings.isUnboundCallableRef($0) }
        #expect(unbound.count == 4)
        let bound = try #require(references.first { !sema.bindings.isUnboundCallableRef($0) })
        #expect(sema.bindings.callableRefKind(for: bound) == .propertyRef)
    }

    @Test func functionAliasDoesNotResolveMissingOrInapplicableProperty() throws {
        let ctx = try semaContext(from: """
        typealias Receiver = Int.() -> String
        val String.wrong: String get() = "bad"
        fun missing() = Receiver::absent
        fun inapplicable() = Receiver::wrong
        """, expecting: [.error("KSWIFTK-SEMA-0022", count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 2)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0022" })
    }
}
#endif
