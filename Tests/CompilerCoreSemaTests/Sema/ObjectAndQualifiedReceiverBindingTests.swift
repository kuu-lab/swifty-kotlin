@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ObjectLiteralOuterReceiversLeanTests {
    @Test func objectCapturesOuterValAndLiveReceiverForInheritedVar() throws {
        let ctx = try semaContext(from: """
        open class Base {
            var counter: Int = 1
        }
        class Outer {
            val tag: String = "tag"
            inner class Middle {
                inner class Deep : Base() {
                    fun compute(): String {
                        val obj = object {
                            fun bump() { counter += 1 }
                            fun read(): String = tag
                        }
                        obj.bump()
                        return obj.read()
                    }
                }
            }
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let tag = try #require(sema.symbols.lookupByShortName(ctx.interner.intern("tag")).first)
        let counter = try #require(sema.symbols.lookupByShortName(ctx.interner.intern("counter")).first)
        let deep = try #require(sema.symbols.lookupByShortName(ctx.interner.intern("Deep")).first)
        let owner = try #require(sema.bindings.objectLiteralCapturedReceiversByOwner.keys.first)
        let receiver = try #require(sema.bindings.objectLiteralCapturedReceiver(for: owner))
        let captures = sema.bindings.objectLiteralCaptureSymbols(for: owner)
        #expect(receiver.ownerSymbol == deep)
        #expect(captures.contains(receiver.receiverSymbol))
        #expect(captures.contains(tag))
        #expect(!captures.contains(counter))
    }
}

#if canImport(Testing)
@Suite
struct QualifiedThisBindingLeanTests {

    @Test
    func qualifiedExtensionThisUsesTheMatchingLocalSmartCast() throws {
        let ctx = try semaContext(from: """
            fun Any.asString(): String? =
                if (this@asString is String) this@asString else null
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let label = ctx.interner.intern("asString")
        let function = try #require(sema.symbols.lookupAll(fqName: [label]).first)
        let receiver = SyntheticSymbolScheme.receiverParameterSymbol(for: function)
        let references = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .thisRef(referenceLabel, _) = expression, referenceLabel == label else {
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }
        #expect(references.count == 2)
        for reference in references {
            #expect(sema.bindings.identifierSymbol(for: reference) == receiver)
        }
        #expect(Set(references.compactMap { sema.bindings.exprType(for: $0) }) == [
            sema.types.anyType, sema.types.stringType,
        ])
    }

    @Test
    func qualifiedObjectThisBindsTheSingletonInSuperclassArguments() throws {
        let ctx = try semaContext(from: """
            open class Base(val value: String)
            object Host {
                fun value(): String = "host"
                class Nested : Base(this@Host.value())
            }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let label = ctx.interner.intern("Host")
        let object = try #require(sema.symbols.lookupAll(fqName: [label]).first)
        #expect(sema.symbols.symbol(object)?.kind == .object)
        let reference = try #require(ast.arena.exprs.firstIndex {
            if case let .thisRef(referenceLabel, _) = $0 { return referenceLabel == label }
            return false
        })
        #expect(sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(reference))) == object)
    }
}
#endif

#if canImport(Testing)
@Suite
struct ImportedObjectDispatchReceiverTests {
    @Test
    func ordinaryCallsBindTheImportedObjectForInheritedMembersAndAliasedAccessors() throws {
        let ctx = try semaContext(from: """
        import Receiver.read
        import Receiver.decorate as decorateValue
        import Receiver.score as importedScore

        interface Base {
            fun read(): Int = 17
            fun Int.decorate(): Int = this + read()
            val Int.score: Int get() = this + read()
        }
        object Receiver : Base

        fun readImported(): Int = read()
        fun decorateImported(): Int = 2.decorateValue()
        fun readImportedScore(): Int = 3.importedScore
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let receiver = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Receiver")]))
        let names = Set(["read", "decorateValue", "importedScore"].map(ctx.interner.intern))
        let importedCalls = sema.bindings.callBindings.compactMap { expression, binding -> InternedString? in
            let name: InternedString
            switch ast.arena.expr(expression) {
            case let .call(callee, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(callee) else { return nil }
                name = calleeName
            case let .memberCall(_, member, _, _, _):
                name = member
            default:
                return nil
            }
            guard names.contains(name), binding.dispatchReceiverSymbol == receiver else { return nil }
            return name
        }
        #expect(Set(importedCalls) == names)
    }

    @Test
    func ordinaryJavaStaticCallsBindTheImportedCompanion() throws {
        let sources = [
            "import java.lang.StrictMath.multiplyHigh\nfun named(): Long = multiplyHigh(7L, 11L)",
            "import java.lang.StrictMath.multiplyHigh as highProduct\nfun aliased(): Long = highProduct(7L, 11L)",
            "import java.lang.StrictMath.*\nfun wildcard(): Long = multiplyHigh(7L, 11L)",
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .jvmJar, includeStdlib: false)
            try LoadSourcesPhase().run(ctx)
            try JVMPreparationPhase().run(ctx)
            try runSema(ctx)
            assertExpectedDiagnostics([], in: ctx)
            let sema = try #require(ctx.sema)
            let owner = try #require(sema.symbols.lookupNominal(
                fqName: ["java", "lang", "StrictMath"].map(ctx.interner.intern)
            ))
            let companion = try #require(sema.symbols.companionObjectSymbolIfKnown(for: owner))
            let method = ctx.interner.intern("multiplyHigh")
            let calls = sema.bindings.callBindings.values.filter {
                sema.symbols.symbol($0.chosenCallee)?.name == method
            }
            #expect(calls.count == sources.count)
            for call in calls {
                #expect(sema.symbols.isJVMJavaMethod(call.chosenCallee))
                #expect(call.dispatchReceiverSymbol == companion)
            }
        }
    }

}
#endif
