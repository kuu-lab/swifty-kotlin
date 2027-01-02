@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite
struct ObjectLiteralOuterReceiversLeanTests {
    @Test func memberCaptureWalkDistinguishesLiteralDelegateExpressions() {
        let fixture = makeSemaModule()
        let sema = fixture.ctx
        let interner = fixture.interner
        let arena = ASTArena()
        let range = makeRange(start: 0, end: 1)

        func reference(_ spelling: String) -> (ExprID, SymbolID) {
            let name = interner.intern(spelling)
            let symbol = sema.symbols.define(
                kind: .valueParameter, name: name, fqName: [name],
                declSite: nil, visibility: .private, flags: []
            )
            let expr = arena.appendExpr(.nameRef(name, range))
            sema.bindings.bindIdentifier(expr, symbol: symbol)
            return (expr, symbol)
        }
        let function = reference("functionCapture")
        let initializer = reference("initializerCapture")
        let getter = reference("getterCapture")
        let setter = reference("setterCapture")
        let delegateBody = reference("delegateBodyCapture")
        let delegate = reference("delegateExpressionCapture")
        let member = arena.appendDecl(.funDecl(FunDecl(
            range: range, name: interner.intern("read"), modifiers: [],
            body: .expr(function.0, range)
        )))
        let property = arena.appendDecl(.propertyDecl(PropertyDecl(
            range: range, name: interner.intern("value"), modifiers: [], type: nil,
            isVar: true, initializer: initializer.0,
            getter: PropertyAccessorDecl(range: range, kind: .getter, body: .expr(getter.0, range)),
            setter: PropertyAccessorDecl(range: range, kind: .setter, body: .expr(setter.0, range))
        )))
        let delegated = arena.appendDecl(.propertyDecl(PropertyDecl(
            range: range, name: interner.intern("delegated"), modifiers: [], type: nil,
            delegateExpression: delegate.0, delegateBody: .expr(delegateBody.0, range)
        )))
        let object = arena.appendDecl(.objectDecl(ObjectDecl(
            range: range, name: interner.intern("Owner"), modifiers: [],
            memberFunctions: [member], memberProperties: [property, delegated]
        )))
        let literal = arena.appendExpr(.objectLiteral(superTypes: [], decl: object, range: range))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 4, tokenCount: 0)
        let common: Set<SymbolID> = [function.1, initializer.1, getter.1, setter.1, delegateBody.1]
        let all = common.union([delegate.1])
        let analyzer = CaptureAnalyzer()

        #expect(Set(analyzer.collectCapturedOuterSymbols(inDecl: object, ast: ast, sema: sema, outerSymbols: all)) == common)
        #expect(Set(analyzer.collectCapturedOuterSymbols(in: literal, ast: ast, sema: sema, outerSymbols: all)) == all)
    }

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
        #expect(!captures.contains(tag))
        #expect(!captures.contains(counter))
    }
}

#if canImport(Testing)
@Suite
struct QualifiedThisBindingLeanTests {

    @Test
    func optionalIDWordsKeepAbsentAndSignedExtremesDistinct() throws {
        let cases: [(Int32?, UInt64)] = [
            (nil, UInt64.max), (0, 0), (1, 1),
            (Int32.min, 0x8000_0000), (Int32.max, 0x7FFF_FFFF),
            (-1, 0xFFFF_FFFF), (-2, 0xFFFF_FFFE),
        ]
        #expect(LeanParser.absentLateinitID == UInt64.max)
        #expect(LeanParser.lateinitPackageOwner == UInt64.max - 1)
        for (raw, expected) in cases {
            #expect(LeanParser.idWord(raw) == expected)
            let symbol = raw.map { SymbolID(rawValue: $0) }
            let result = try #require(LeanParser.qualifiedThisBinding(
                receiverParameter: nil, extensionReceiver: symbol,
                objectSingleton: nil, localReceiver: symbol
            ))
            #expect(result.symbol == symbol)
            #expect(result.useLocalType == (symbol != nil))
        }
    }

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

#if canImport(Testing)
import Foundation

@Suite
struct InnerClassOuterReceiverCallTests {
    private func context(_ source: String) throws -> CompilationContext {
        let path = "/inner-class-typealias-constructor.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test func topLevelTypeAliasToInnerClassResolvesThroughOuterReceiver() throws {
        let ctx = try context("""
        class Outer { inner class Child(val value: String) }
        typealias ChildAlias = Outer.Child
        fun box(): String {
            val outer = Outer()
            return outer.ChildAlias("OK").value
        }
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected a typealias to an inner class to resolve through its outer receiver, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func inheritedInnerClassConstructorResolvesThroughSubclassReceiver() throws {
        let ctx = try context("""
        abstract class Base {
            inner class Inner { fun o() = "O"; fun k() = "K" }
        }
        class Child : Base()
        fun value(): String = Child().Inner().o()
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected an inherited inner constructor to resolve through its subclass receiver, got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "Inner", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let innerClass = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))

        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        #expect(sema.symbols.symbol(innerClass)?.fqName.map(ctx.interner.resolve) == ["Base", "Inner"])
    }

    @Test func genericInnerTypeAliasesMapOuterAndInnerArguments() throws {
        let ctx = try context("""
        class Foo<T> {
            inner class Inner(val p: String)
            inner class Inner2<T2>
        }
        typealias InnerAlias<K> = Foo<K>.Inner
        typealias InnerAlias2<K, K2> = Foo<K>.Inner2<K2>
        typealias InnerAlias3<K, K2> = Foo<K2>.Inner2<K>
        fun use(foo: Foo<String>): String {
            val inner = foo.InnerAlias("OK")
            foo.InnerAlias2<String, Int>()
            foo.InnerAlias3<Int, String>()
            val make = Foo<String>::InnerAlias
            return make(foo, "OK").p + inner.p
        }
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected generic inner typealias constructors and references to resolve, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func typeAliasConstructorReferencesResolveFromOuterTypeAndScope() throws {
        let ctx = try context("""
        class C {
            inner class Inner
            inner class Inner2<K>
            fun create() {
                TA()
                TA2<String>()
                val callable = ::TA
                callable()
            }
        }
        typealias TA = C.Inner
        typealias TA2<K> = C.Inner2<K>
        fun use() {
            val c = C()
            c.TA()
            c.TA2<String>()
            val callable = C::TA
            callable(c)
        }
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected inner constructor aliases in scoped and unbound references to resolve, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func unqualifiedCallResolvesToOuterClassMember() throws {
        try withSemaContext("""
        class Outer(val value: Int) {
            fun fetch(index: Int): Int = value + index
            inner class Inner {
                fun compute(): Int = fetch(1)
            }
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected unqualified outer member call to resolve, got: \(ctx.diagnostics.diagnostics.map(\.message))")
        }
    }

    @Test func nestedClassCanCallEnclosingObjectMembers() throws {
        try withSemaContext("""
        object Owner {
            fun answer(): Int = 1
            fun answerFromBody(): Int = answer()
            class Nested {
                fun answerFromOwner(): Int = answer()
                fun qualifiedAnswer(): Int = Owner.answer()
            }
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected nested class calls to resolve through the enclosing object, got: \(ctx.diagnostics.diagnostics.map(\.message))")
        }
    }

    @Test func nestedClassSuperConstructorArgumentCanUseEnclosingObjectThis() throws {
        try withSemaContext("""
        open class Base(val value: String)
        object Owner {
            class Nested : Base(this.answer())
            fun answer(): String = "OK"
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected nested class super arguments to resolve the enclosing object's this, got: \(ctx.diagnostics.diagnostics.map(\.message))")
        }
    }

    @Test func regularNestedClassDoesNotCaptureEnclosingInstance() throws {
        try withSemaContext("""
        class RegularOwner {
            fun answer(): Int = 2
            class Nested {
                fun implicitAnswer(): Int = answer()
                fun qualifiedAnswer(owner: RegularOwner): Int = owner.answer()
            }
        }
        """, expecting: [.error(atLeast: true)]) { ctx in
            let errors = ctx.errorDiagnostics
            #expect(errors.count == 1, "Expected only the implicit instance-member call to fail, got: \(errors)")
            #expect(errors.first?.code == "KSWIFTK-SEMA-0002",
                    "Expected the non-inner nested class to keep rejecting an implicit outer instance call, got: \(errors)")
        }
    }

    private func withSemaContext(
        _ source: String,
        expecting: [ExpectedDiagnostic] = [],
        body: (CompilationContext) throws -> Void
    ) throws {
        let ctx = try semaContext(from: source, expecting: expecting, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try body(ctx)
    }
}
#endif
