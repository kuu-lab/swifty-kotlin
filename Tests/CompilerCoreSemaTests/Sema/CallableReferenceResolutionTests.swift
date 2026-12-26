#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CallableReferenceNestedClassifierTests {
    @Test
    func genericInnerConstructorReferenceCapturesImplicitOuterReceiver() throws {
        let source = """
        public class Outer<OT>(val ot: OT) {
            inner class Inner<IT>(val it: IT, val ot2: OT)
            fun <II> createI(ii: II) = foo2(ii, ot, ::Inner)
        }
        fun <A, B, R> foo2(a: A, b: B, f: (A, B) -> R) = f(a, b)
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(exprID),
                  ctx.interner.resolve(member) == "Inner"
            else {
                return nil
            }
            return exprID
        }.first)
        let constructor = try #require(sema.bindings.identifierSymbol(for: reference))
        let innerClass = try #require(sema.symbols.parentSymbol(for: constructor))
        let outerClass = try #require(sema.symbols.parentSymbol(for: innerClass))
        let outerTypeParameter = try #require(sema.types.nominalTypeParameterSymbols(for: outerClass).first)
        let binding = try #require(sema.bindings.callableReferenceBindings[reference])

        #expect(sema.symbols.symbol(constructor)?.kind == .constructor)
        #expect(sema.symbols.symbol(innerClass)?.flags.contains(.innerClass) == true)
        #expect(!sema.bindings.isUnboundCallableRef(reference))
        #expect(binding.substitutedTypeArguments.count == 2)
        guard case let .typeParam(capturedOuterParameter) = sema.types.kind(
            of: binding.substitutedTypeArguments[0]
        ) else {
            Issue.record("An implicitly bound inner constructor should capture the outer type parameter.")
            return
        }
        #expect(capturedOuterParameter.symbol == outerTypeParameter)
        guard case let .functionType(function) = sema.types.kind(
            of: try #require(sema.bindings.exprType(for: reference))
        ) else {
            Issue.record("An implicitly bound inner constructor reference should have a function type.")
            return
        }
        #expect(function.params.count == 2)
        guard case let .classType(resultType) = sema.types.kind(of: function.returnType) else {
            Issue.record("An inner constructor reference should return its inner class type.")
            return
        }
        #expect(resultType.classSymbol == innerClass)
    }

    @Test
    func boundZeroArgumentInnerConstructorReferenceHasNoInputs() throws {
        let ctx = try semaContext(from: """
        class A { inner class I }
        fun make(): () -> A.I = A()::I
        """, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(exprID),
                  ctx.interner.resolve(member) == "I"
            else {
                return nil
            }
            return exprID
        }.first)
        let constructor = try #require(sema.bindings.identifierSymbol(for: reference))
        let innerClass = try #require(sema.symbols.parentSymbol(for: constructor))

        #expect(!sema.bindings.isUnboundCallableRef(reference))
        guard case let .functionType(function) = sema.types.kind(
            of: try #require(sema.bindings.exprType(for: reference))
        ) else {
            Issue.record("A bound inner constructor reference should have a function type.")
            return
        }
        #expect(function.receiver == nil)
        #expect(function.params.isEmpty)
        guard case let .classType(resultType) = sema.types.kind(of: function.returnType) else {
            Issue.record("A bound inner constructor reference should return its inner class type.")
            return
        }
        #expect(resultType.classSymbol == innerClass)
    }

    @Test
    func boundInheritedInnerConstructorReferenceUsesOnlyConstructorInputs() throws {
        let source = """
        open class A(val prefix: String) {
            inner class I(val suffix: String)
        }
        class B(prefix: String) : A(prefix)
        fun make(): (String) -> A.I = B("outer")::I
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(exprID),
                  ctx.interner.resolve(member) == "I"
            else {
                return nil
            }
            return exprID
        }.first)

        #expect(!sema.bindings.isUnboundCallableRef(reference))
        let constructor = try #require(sema.bindings.identifierSymbol(for: reference))
        #expect(sema.symbols.symbol(constructor)?.kind == .constructor)
        let innerClass = try #require(sema.symbols.parentSymbol(for: constructor))
        #expect(sema.symbols.symbol(innerClass)?.flags.contains(.innerClass) == true)

        let referenceType = try #require(sema.bindings.exprType(for: reference))
        guard case let .functionType(function) = sema.types.kind(of: referenceType) else {
            Issue.record("A bound inner constructor reference should have a function type.")
            return
        }
        #expect(function.receiver == nil)
        #expect(function.params == [sema.types.stringType])
        guard case let .classType(resultType) = sema.types.kind(of: function.returnType) else {
            Issue.record("A bound inner constructor reference should return its inner class type.")
            return
        }
        #expect(resultType.classSymbol == innerClass)
    }

    @Test
    func unboundNestedClassifierMemberAndExtensionReferencesMatchExpectedTypes() throws {
        let source = """
        class A { class B { fun direct(): Boolean = true } }
        class Plain
        fun A.B.test(): Boolean = true
        fun Plain.test(): Boolean = true
        fun takeExtension(f: A.B.() -> Boolean): Boolean = f(A.B())
        fun takeFunction(f: (A.B) -> Boolean): Boolean = f(A.B())
        fun takePlain(f: (Plain) -> Boolean): Boolean = f(Plain())
        fun takeBound(f: () -> Boolean): Boolean = f()
        fun box(): Boolean = takeExtension(A.B::test) && takeFunction(A.B::test) && takeFunction(A.B::direct)
            && takePlain(Plain::test) && takeBound(A.B()::test)
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let nestedClass = try #require(ctx.symbol("A.B"))
        let plainClass = try #require(ctx.symbol("Plain"))
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(exprID),
                  ["test", "direct"].contains(ctx.interner.resolve(member))
            else {
                return nil
            }
            return exprID
        }
        try #require(references.count == 5)
        #expect(references.filter { sema.bindings.isUnboundCallableRef($0) }.count == 4)
        #expect(references.filter { !sema.bindings.isUnboundCallableRef($0) }.count == 1)

        for reference in references {
            let chosen = try #require(sema.bindings.identifierSymbol(for: reference))
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.receiverType != nil)
            let isBoundControl = !sema.bindings.isUnboundCallableRef(reference)
            let type = try #require(sema.bindings.exprType(for: reference))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("A callable reference should have a function type.")
                continue
            }
            if isBoundControl {
                #expect(function.receiver == nil)
                #expect(function.params.isEmpty)
                guard case let .callableRef(_, member, _) = ast.arena.expr(reference),
                      ctx.interner.resolve(member) == "test",
                      let signatureReceiver = signature.receiverType,
                      case let .classType(receiver) = sema.types.kind(of: signatureReceiver)
                else {
                    Issue.record("The bound nested extension control should resolve to A.B.test.")
                    continue
                }
                #expect(receiver.classSymbol == nestedClass)
                continue
            }
            let inputTypes = function.receiver.map { [$0] } ?? function.params
            #expect(inputTypes.count == 1)
            guard let receiverParameter = inputTypes.first,
                  case let .classType(receiver) = sema.types.kind(of: receiverParameter)
            else {
                Issue.record("An unbound nested-class reference should take A.B as its first input.")
                continue
            }
            let expectedClass: SymbolID
            guard let signatureReceiver = signature.receiverType,
                  case let .classType(declaredReceiver) = sema.types.kind(of: signatureReceiver)
            else {
                Issue.record("The selected callable should declare a class receiver.")
                continue
            }
            expectedClass = declaredReceiver.classSymbol
            #expect(receiver.classSymbol == expectedClass)
            #expect(expectedClass == nestedClass || expectedClass == plainClass)
        }
    }

    @Test
    func unboundInnerConstructorReferenceAdaptsToGenericExtensionFunctionType() throws {
        let source = """
        class Foo<T> { inner class Bar<T> { val result: String = "OK" } }
        fun <T> make(factory: Foo<T>.() -> Foo<T>.Bar<T>): String = factory(Foo()).result
        fun result(): String = make(Foo<Int>::Bar)
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(exprID),
                  ctx.interner.resolve(member) == "Bar"
            else {
                return nil
            }
            return exprID
        }.first)
        let constructor = try #require(sema.bindings.identifierSymbol(for: reference))
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        #expect(sema.symbols.symbol(constructor)?.kind == .constructor)
        #expect(sema.bindings.isUnboundCallableRef(reference))
    }
}

@Suite
struct CallableReferenceLocalClassTests {
    @Test
    func boundOuterMutablePropertyReferenceResolvesFromLocalClass() throws {
        let ctx = try semaContext(from: """
        class C {
            var value: String = "fail"
                private set

            fun bar(): String {
                class D { fun foo() = this@C::value }
                val r = D().foo()
                r.set("OK")
                return r.get()
            }
        }
        fun main() { println(C().bar()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        let errors = ctx.errorDiagnostics
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let referenceType = try #require(sema.bindings.exprType(for: reference))
        try #require(
            errors.isEmpty,
            "Unexpected diagnostics: \(errors); property reference type: \(sema.types.kind(of: referenceType))"
        )
        #expect(!sema.bindings.isUnboundCallableRef(reference))
        guard case let .classType(classType) = sema.types.kind(of: referenceType) else {
            Issue.record("Expected a KMutableProperty0 class type, got \(sema.types.kind(of: referenceType))")
            return
        }
        let propertyReferenceType = try #require(sema.symbols.symbol(classType.classSymbol))
        #expect(
            propertyReferenceType.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KMutableProperty0"]
        )
    }

    @Test
    func classifierAndValueReceiversKeepTheirCallableReferenceKinds() throws {
        let source = """
        class Outer { fun foo(): Int = 1 }
        fun read(): Int {
            class Local { fun foo(): Int = 2 }
            val inferred = Local::foo
            val typed: (Local) -> Int = Local::foo
            val local = Local()
            val bound: () -> Int = local::foo
            val direct: Int = local.foo()
            val external: (Outer) -> Int = Outer::foo
            return inferred(local) + typed(local) + bound() + direct + external(Outer())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expression = ast.arena.expr(exprID),
                  case .callableRef = expression
            else {
                return nil
            }
            return exprID
        }
        try #require(references.count == 4)

        let intType = sema.types.make(.primitive(.int, .nonNull))
        for reference in [references[0], references[1]] {
            #expect(sema.bindings.isUnboundCallableRef(reference))
            let type = try #require(sema.bindings.exprType(for: reference))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("A local class member reference should infer a function type.")
                return
            }
            #expect(function.params.count == 1)
            #expect(function.returnType == intType)
            let receiverParameter = try #require(function.params.first)
            guard case let .classType(receiverType) = sema.types.kind(of: receiverParameter) else {
                Issue.record("An unbound local class reference should take its class as the first parameter.")
                return
            }
            let localClass = try #require(sema.symbols.symbol(receiverType.classSymbol))
            #expect(localClass.kind == .class)
            #expect(ctx.interner.resolve(localClass.name) == "Local")
        }

        let boundType = try #require(sema.bindings.exprType(for: references[2]))
        guard case let .functionType(boundFunction) = sema.types.kind(of: boundType) else {
            Issue.record("A value receiver should infer a function type.")
            return
        }
        #expect(boundFunction.params.isEmpty)
        #expect(boundFunction.returnType == intType)
        #expect(!sema.bindings.isUnboundCallableRef(references[2]))

        let externalType = try #require(sema.bindings.exprType(for: references[3]))
        guard case let .functionType(externalFunction) = sema.types.kind(of: externalType) else {
            Issue.record("A non-local class member reference should infer a function type.")
            return
        }
        #expect(externalFunction.params.count == 1)
        #expect(externalFunction.returnType == intType)
        #expect(sema.bindings.isUnboundCallableRef(references[3]))
        let receiverParameter = try #require(externalFunction.params.first)
        guard case let .classType(receiverType) = sema.types.kind(of: receiverParameter) else {
            Issue.record("A non-local unbound reference should take its class as the first parameter.")
            return
        }
        let outerClass = try #require(sema.symbols.symbol(receiverType.classSymbol))
        #expect(ctx.interner.resolve(outerClass.name) == "Outer")
    }
}

@Suite
struct CallableReferenceMemberPropertyFunctionOverloadTests {
    @Test
    func rejectsContextualExtensionPropertyCallableReferences() throws {
        let source = """
        context(c1: Int, c2: String)
        var String.extProp: String
            get() = c2
            set(v) {}

        class B { val ref = "r"::extProp }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                frontendFlags: ["opt-in=kotlin.ExperimentalContextParameters"],
                includeStdlib: false
            )
            do { try runSema(ctx) } catch {}

            let diagnostics = ctx.errorDiagnostics
            #expect(diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0105"
                    && $0.message == "Callable references to properties with context parameters are unsupported."
            }, "Expected contextual property callable reference to be rejected, got: \(diagnostics)")
        }
    }

    @Test
    func rejectsUncontextualOverloadedCallableReferences() throws {
        let ctx = makeContextFromSource("""
        class A {
            val x: Int = 1
            fun x(): String = "OK"
        }

        fun main() {
            val values = listOf(1, 2)
            val first = values::first
            val upper = "a"::uppercase
            val print = ::println
            val member = A::x
        }
        """, includeStdlib: true)
        do { try runSema(ctx) } catch {}

        let errors = ctx.errorDiagnostics
        let ambiguousReferences = errors.filter {
            $0.code == "KSWIFTK-TYPE-0001"
                && $0.message.contains("No unambiguous callable reference")
        }
        #expect(ambiguousReferences.count == 4, "Expected all four overloaded references to be rejected: \(errors)")
    }

    @Test
    func expectedTypeSelectsSameNamedPropertyOrFunction() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import kotlin.reflect.KProperty1

        class A {
            val x: Int = 1
            fun x(): String = "OK"
        }

        fun main() {
            val property: KProperty1<A, Int> = A::x
            val propertyFunction: (A) -> Int = A::x
            val function: (A) -> String = A::x
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .callableRef(_, member, _) = expr,
                  ctx.interner.resolve(member) == "x"
            else {
                return nil
            }
            return exprID
        }
        try #require(references.count == 3)

        let targets = try references.map { reference in
            try #require(sema.bindings.identifierSymbol(for: reference))
        }
        let properties = targets.filter { sema.symbols.symbol($0)?.kind == .property }
        let functions = targets.filter { sema.symbols.symbol($0)?.kind == .function }
        #expect(properties.count == 2, "KProperty1 and (A) -> Int should select A.x property.")
        #expect(functions.count == 1, "(A) -> String should select A.x().")

        let function = try #require(functions.first)
        #expect(sema.symbols.functionSignature(for: function)?.returnType == sema.types.stringType)
    }
}

@Suite
struct CallableReferenceExtensionNullabilityTests {
    @Test func explicitExtensionReferencePreservesReceiverNullability() throws {
        let declarations = "open class Box\nfun Box.render(): Int = 1\nfun Box?.nullableRender(): Int = 2\nfun <T> T.copyGeneric(): T = this\n"
        _ = try semaContext(from: declarations + "fun good(a: Box?): () -> Int = a::nullableRender\nfun unbound(): (Box?) -> Int = Box?::nullableRender\nfun nonNull(a: Box): () -> Int = a::render\nfun generic(a: Box?): () -> Box? = a::copyGeneric", includeStdlib: false)
        _ = try semaContext(from: declarations + "fun bad(a: Box?): () -> Int = a::render", expecting: [.error(atLeast: true)], includeStdlib: false)
        _ = try semaContext(from: declarations + "fun bad(): (Box?) -> Int = Box?::render", expecting: [.error(atLeast: true)], includeStdlib: false)
        let shadow = "class Box { fun render(): String = \"member\" }\n"
        _ = try semaContext(from: shadow + "fun Box?.render(): Int = 1\nfun good(a: Box?): () -> Int = a::render", includeStdlib: false)
        _ = try semaContext(from: shadow + "fun Box.render(): Int = 1\nfun bad(a: Box?): () -> Int = a::render", expecting: [.error(atLeast: true)], includeStdlib: false)
    }
}
#endif
