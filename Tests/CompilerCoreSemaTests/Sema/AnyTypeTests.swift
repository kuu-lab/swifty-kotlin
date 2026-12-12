#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct AnyConstructorRegressionTests {
    @Test(arguments: [
        "MutableList<Inter<TSubject, Call>>",
        "MutableList<(Call) -> Unit>",
    ])
    func secondaryDelegationContextualizesEmptyGenericFactory(parameterType: String) throws {
        let source = """
        typealias Inter<TSubject, Call> = (Call) -> Unit
        class P<TSubject : Any, Call : Any>(val f: \(parameterType)) {
            constructor() : this(mutableListOf())
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Empty factories must use the delegated parameter type: \(errors)")
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "P", sema: sema, interner: ctx.interner).count == 1)
    }

    @Test
    func secondarySuperDelegationSubstitutesOwnerTypeArguments() throws {
        let source = """
        typealias Action<T> = (T) -> Unit
        open class Base<T>(val actions: MutableList<Action<T>>)
        class Derived<U> : Base<U> {
            constructor() : super(mutableListOf())
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "super() must substitute Base<T> with Base<U>: \(errors)")
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "Derived", target: "Base", sema: sema, interner: ctx.interner).count == 1)
    }

    @Test
    func secondaryDelegationIgnoresNominallyIncompatibleOverload() throws {
        let source = """
        typealias Action<T> = (T) -> Unit
        class P<T>(val actions: MutableList<Action<T>>) {
            constructor() : this(mutableListOf())
            constructor(label: String) : this()
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "A String overload must not block contextual inference: \(errors)")
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "P", sema: sema, interner: ctx.interner).count == 2)
    }

    @Test
    func secondaryDelegationKeepsConflictingOverloadsUnresolved() throws {
        let source = """
        typealias Action<T> = (T) -> Unit
        class P<T> {
            constructor(actions: MutableList<Action<T>>)
            constructor(items: MutableList<Int>)
            constructor() : this(mutableListOf())
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(!errors.isEmpty, "Conflicting expected types must not pick an arbitrary overload")
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "P", sema: sema, interner: ctx.interner).isEmpty)
    }

    @Test
    func secondaryDelegationContextualizesNamedArgumentWithDefaultParameter() throws {
        let source = """
        typealias Action<T> = (T) -> Unit
        class P<T>(val label: String = "default", val actions: MutableList<Action<T>>) {
            constructor() : this(actions = mutableListOf())
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Named delegation must use parameter mapping: \(errors)")
        let sema = try #require(ctx.sema)
        let binding = try #require(delegationBindings(for: "P", sema: sema, interner: ctx.interner).first)
        #expect(binding.parameterMapping == [0: 1])
    }

    @Test(arguments: ["mutableListOf<Nothing>()", "mutableListOf<Int>()", "listOf()"])
    func secondaryDelegationRejectsIncompatibleFactory(argument: String) throws {
        let source = """
        typealias Action<T> = (T) -> Unit
        class P<T>(val actions: MutableList<Action<T>>) {
            constructor() : this(\(argument))
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0473" })
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "P", sema: sema, interner: ctx.interner).isEmpty)
    }

    private func delegationBindings(
        for name: String,
        target: String? = nil,
        sema: SemaModule,
        interner: StringInterner
    ) -> [CallBinding] {
        sema.bindings.constructorDelegationCallBindings.compactMap { constructor, binding in
            guard let owner = sema.symbols.parentSymbol(for: constructor),
                  let symbol = sema.symbols.symbol(owner),
                  interner.resolve(symbol.name) == name,
                  let targetOwner = sema.symbols.parentSymbol(for: binding.chosenCallee),
                  let targetSymbol = sema.symbols.symbol(targetOwner),
                  interner.resolve(targetSymbol.name) == (target ?? name)
            else { return nil }
            return binding
        }
    }

    @Test
    func genericSecondaryDelegationUsesDeclaredOwnerTypeArguments() throws {
        let source = """
        package ksp557

        open class Base<A, B> {
            constructor(capacity: Int)
            constructor(label: String)
        }

        class FromSuper<K, V> : Base<V, K> {
            constructor(capacity: Int) : super(capacity)
            constructor(label: String) : super(label)
        }

        class FromThis<K, V>(capacity: Int) : Base<String, V>(capacity) {
            constructor(capacity: Int, loadFactor: Float) : this(capacity)
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Generic delegations should resolve: \(errors)")
        let sema = try #require(ctx.sema)
        let fromSuper = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("FromSuper")
        })
        let targets = sema.bindings.constructorDelegationTargets.compactMap { source, target -> SymbolID? in
            sema.symbols.parentSymbol(for: source) == fromSuper.id ? target : nil
        }
        #expect(targets.count == 2)
        #expect(Set(targets).count == 2, "Distinct super(...) overloads must retain distinct targets")
    }

    @Test
    func genericSecondaryDelegationStillRejectsWrongArgumentType() throws {
        let source = """
        package ksp557

        open class Base<K, V> {
            constructor(capacity: Int)
        }

        class Wrong<K, V> : Base<K, V> {
            constructor(label: String) : super(label)
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)

        let codes = ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
        #expect(
            codes.contains("KSWIFTK-SEMA-0002") || codes.contains("KSWIFTK-SEMA-0473"),
            "Wrong super(...) argument should be rejected by overload resolution: \(codes)"
        )
    }

    @Test
    func implicitAnyConstructorResolvesBareSuperDelegation() throws {
        let source = """
        package ksp805

        class Foo {
            constructor(x: Int) : super()
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Implicit Any should resolve bare super(), got: \(errors)")
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "Foo", target: "Any", sema: sema, interner: ctx.interner).count == 1)
    }

    @Test
    func interfaceOnlySuperclassStillDelegatesToImplicitAny() throws {
        let source = """
        package ksp805

        interface Marker
        class Foo : Marker {
            constructor(x: Int) : super()
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Interface-only class should delegate to implicit Any, got: \(errors)")
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "Foo", target: "Any", sema: sema, interner: ctx.interner).count == 1)
    }

    @Test
    func implicitAnyConstructorRejectsArguments() throws {
        let source = """
        package ksp805

        class Foo {
            constructor(x: Int) : super(1)
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)

        let codes = ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
        #expect(
            codes.contains("KSWIFTK-SEMA-0002") || codes.contains("KSWIFTK-SEMA-0473") || codes.contains("KSWIFTK-SEMA-0055"),
            "Implicit Any has only a parameterless constructor: \(codes)"
        )
        let sema = try #require(ctx.sema)
        #expect(delegationBindings(for: "Foo", target: "Any", sema: sema, interner: ctx.interner).isEmpty)
    }

    @Test
    func primaryConstructorRejectsSuperDelegation() throws {
        let source = """
        package ksp805

        class Foo(val text: String) {
            constructor() : super()
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0054", atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.contains { $0.code == "KSWIFTK-SEMA-0054" && $0.message.contains("Primary constructor call expected") },
            "Primary constructor should reject super() delegation: \(errors)"
        )
    }

    @Test
    func explicitAnyConstructorRemainsAValidDelegationTarget() throws {
        let source = """
        package ksp805

        class Foo : Any() {
            constructor(x: Int) : super()
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let codes = ctx.diagnostics.diagnostics.map(\.code)
        #expect(
            !codes.contains("KSWIFTK-SEMA-0055"),
            "Explicit Any() should resolve super(), got: \(codes)"
        )
    }
}

@Suite
struct AnyOperandContainsTests {
    @Test func viableContainsMemberShadowsMoreSpecificIterableExtension() throws {
        let ctx = try semaContext(from: """
        class Bucket : Iterable<Int> {
            override fun iterator(): Iterator<Int> = listOf(1).iterator()
            operator fun contains(x: Any?): Boolean = false
        }
        fun check(values: Bucket): Boolean = 1 in values
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var membershipCount = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case .inExpr = ast.arena.expr(id),
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["Bucket", "contains"])
            membershipCount += 1
        }
        #expect(membershipCount == 1)
    }

    @Test func inapplicableUserExtensionDoesNotHideIterableContains() throws {
        let ctx = try semaContext(from: """
        operator fun IntRange.contains(x: String): Boolean = true
        fun check(x: Any?) {
            x in 1..3
            x !in 1..3
            (1..3).contains(x)
            x in 1L..3L
            x in 'a'..'c'
            when (x) { in 1..3 -> true; else -> false }
            "custom" in 1..3
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func sameElementRangeAndPrimitiveArrayMembershipRetainsScalarPaths() throws {
        let ctx = try semaContext(from: """
        fun check(value: Char, chars: CharArray, range: CharRange) {
            value in chars
            value in range
            value in 'a'..'z'
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func customContainsContextualizesIntegerLiteralPerCandidate() throws {
        let ctx = try semaContext(from: """
        class LongR {
            operator fun contains(value: Long): Boolean = value == 5L
        }
        class IntOrLong {
            operator fun contains(value: Int): Boolean = value == 5
            operator fun contains(value: Long): Boolean = value == 5L
        }
        fun bareIn(): Boolean = 5 in LongR()
        fun bareNotIn(): Boolean = 5 !in LongR()
        fun suffixedLong(): Boolean = 5L in LongR()
        fun overloadedLiteral(): Boolean = 5 in IntOrLong()
        fun suffixedLongOverload(): Boolean = 5L in IntOrLong()
        fun explicitInt(value: Int): Boolean = value in IntOrLong()
        fun directCall(): Boolean = LongR().contains(5)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let memberships = ast.arena.exprs.indices.compactMap { index -> (SourceRange, TypeID)? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case .inExpr, .notInExpr:
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      let binding = sema.bindings.callBinding(for: id),
                      let signature = sema.symbols.functionSignature(for: binding.chosenCallee)
                else { return nil }
                return (range, signature.parameterTypes[0])
            default:
                return nil
            }
        }.sorted { $0.0.start.offset < $1.0.start.offset }
        #expect(memberships.map(\.1) == [
            sema.types.longType,
            sema.types.longType,
            sema.types.longType,
            sema.types.intType,
            sema.types.longType,
            sema.types.intType
        ])
    }

    @Test func customLongContainsDoesNotWidenTypedIntOperand() throws {
        let ctx = try semaContext(from: """
        class LongR {
            operator fun contains(value: Long): Boolean = value == 5L
        }
        fun check(value: Int): Boolean = value in LongR()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error })
    }

    @Test func customLongContainsRejectsDoubleLiteralOperand() throws {
        let ctx = try semaContext(from: """
        class LongR {
            operator fun contains(value: Long): Boolean = value == 5L
        }
        fun check(): Boolean = 5.0 in LongR()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error })
    }

    @Test func anyOperandsResolveIterableContains() throws {
        let ctx = try semaContext(from: """
        fun check(x: Any, nullable: Any?, range: IntRange, values: Iterable<Int>) {
            x in 1..3
            x !in range
            nullable in range
            range.contains(x)
            x in values
            values.contains(x)
            when (x) {
                in 1..3 -> true
                else -> false
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var containsBindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.name == KnownCompilerNames(interner: ctx.interner).contains
            else { continue }
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "contains"])
            #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
            #expect(binding.substitutedTypeArguments.count == 1)
            containsBindings += 1
        }
        #expect(containsBindings == 7)
    }

    @Test func unrelatedStaticOperandTypesRemainRejected() throws {
        for source in [
            "fun bad(x: String): Boolean = x in 1..3",
            "fun bad(x: String?): Boolean = x in 1..3",
            "fun bad(x: String, values: Iterable<Int>): Boolean = x in values",
            "fun bad(x: String, values: Iterable<Int>): Boolean = values.contains(x)",
            "fun bad(x: String, values: List<Int>): Boolean = values.contains(x)",
            "fun bad(x: String): Boolean = x in listOf(1, 2, 3)",
            "fun bad(x: String): Boolean = when (x) { in 1..3 -> true; else -> false }"
        ] {
            let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
            #expect(ctx.diagnostics.hasError, "\(source)")
        }
    }
}

@Suite
struct AnyTypeFallbackTests {

    @Test
    func testAnyTypeFallbacks() throws {
        let sources: [String] = [
            """
            package sample0

                    fun main() {
                        val obj = object {
                            val x = 42
                        }
                        println(obj.x)
                    }

            """,
            """
            package sample1

                    fun main() {
                        val obj = object {
                            val y: String = "hello"
                        }
                        println(obj.y)
                    }

            """,
            """
            package sample2

                    fun greet(name: String): String = "Hello"
                    fun main() {
                        val ref = ::greet
                    }

            """,
            """
            package sample3

                    fun main() {
                        val ref = ::nonExistentFunction
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let interner = ctx.interner

            do {
                let sample0Diagnostics = diagnosticsForPath(paths[0], in: ctx)
                guard let declID = firstUserObjectLiteralDeclID(in: ast, path: paths[0], sourceManager: ctx.sourceManager),
                      let decl = ast.arena.decl(declID),
                      case let .objectDecl(objectDecl) = decl,
                      let propertyDeclID = objectDecl.memberProperties.first,
                      let propertySymbol = sema.bindings.declSymbol(for: propertyDeclID)
                else {
                    Issue.record("Expected object literal with property.")
                    return
                }
                let propertyType = sema.symbols.propertyType(for: propertySymbol)
                #expect(propertyType != nil)
                #expect(propertyType != sema.types.anyType,
                    "Object literal property with initializer should not fall back to Any.")
                #expect(propertyType == sema.types.intType)
                assertNoDiagnostic("KSWIFTK-SEMA-0101", in: sample0Diagnostics)
            }

            do {
                let sample1Diagnostics = diagnosticsForPath(paths[1], in: ctx)
                guard let declID = firstUserObjectLiteralDeclID(in: ast, path: paths[1], sourceManager: ctx.sourceManager),
                      let decl = ast.arena.decl(declID),
                      case let .objectDecl(objectDecl) = decl,
                      let propertyDeclID = objectDecl.memberProperties.first,
                      let propertySymbol = sema.bindings.declSymbol(for: propertyDeclID)
                else {
                    Issue.record("Expected object literal with property.")
                    return
                }
                let propertyType = sema.symbols.propertyType(for: propertySymbol)
                #expect(propertyType == sema.types.stringType,
                    "Object literal property with type annotation should use annotated type.")
                assertNoDiagnostic("KSWIFTK-SEMA-0101", in: sample1Diagnostics)
            }

            do {
                let sample2Diagnostics = diagnosticsForPath(paths[2], in: ctx)
                let mainBody = try #require(findMainBodyStatements(in: ast, path: paths[2], sourceManager: ctx.sourceManager, interner: interner))
                for exprID in mainBody {
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(_, _, _, initializer, _, _, _) = expr,
                          let initializer,
                          let boundType = sema.bindings.exprType(for: initializer)
                    else { continue }
                    #expect(boundType != sema.types.anyType,
                        "Resolved callable reference should not be Any.")
                    #expect(boundType != sema.types.errorType,
                        "Resolved callable reference should not be errorType.")
                }
                #expect(!sample2Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(sample2Diagnostics.map { "\($0.code): \($0.message)" })")
            }

            do {
                let sample3Diagnostics = diagnosticsForPath(paths[3], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-0022", in: sample3Diagnostics)
            }
        }
    }
}

@Suite
struct AnyReceiverArrayExtensionOverloadTests {
    @Test
    func staticallyAnyReceiverSelectsAnyExtension() throws {
        let source = """
        fun <T> Array<T>.getLength(): Int = size
        fun Any.getLength(): Int = if (this is Array<*>) size else -1

        fun check(array1: Array<String>, array2: Any): Int =
            array1.getLength() + array2.getLength()
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var calls: [(offset: Int, receiverType: TypeID, declaredReceiverType: TypeID)] = []
        var sizeReceiverTypes: [(offset: Int, type: TypeID)] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            if case let .nameRef(name, _) = ast.arena.expr(id),
               ctx.interner.resolve(name) == "size",
               let receiverType = sema.bindings.implicitReceiverMemberReceiverType(for: id),
               let range = ast.arena.exprRange(id),
               ctx.sourceManager.origin(of: range.start.file) == .user
            {
                sizeReceiverTypes.append((range.start.offset, receiverType))
            }
            guard case let .memberCall(receiver, callee, _, _, _) = ast.arena.expr(id),
                  ctx.interner.resolve(callee) == "getLength",
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let receiverType = sema.bindings.exprType(for: receiver),
                  let chosen = sema.bindings.callBinding(for: id)?.chosenCallee,
                  let declaredReceiverType = sema.symbols.functionSignature(for: chosen)?.receiverType
            else {
                continue
            }
            calls.append((range.start.offset, receiverType, declaredReceiverType))
        }
        calls.sort { $0.offset < $1.offset }

        #expect(calls.count == 2)
        guard calls.count == 2 else { return }
        #expect(calls[0].receiverType != sema.types.anyType)
        #expect(calls[0].declaredReceiverType != sema.types.anyType)
        #expect(calls[1].receiverType == sema.types.anyType)
        #expect(calls[1].declaredReceiverType == sema.types.anyType)

        sizeReceiverTypes.sort { $0.offset < $1.offset }
        #expect(sizeReceiverTypes.count == 2)
        guard sizeReceiverTypes.count == 2 else { return }
        let classifier = ReceiverClassifier(sema: sema, interner: ctx.interner)
        #expect(classifier.isArrayLikeType(sizeReceiverTypes[0].type))
        #expect(classifier.isArrayLikeType(sizeReceiverTypes[1].type))
    }
}
#endif
