@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct CrossFileInferredExtensionReturnTests {
    @Test(arguments: [false, true])
    func unselectedCallableReferenceOverloadDoesNotCreateACycle(broadOverloadFirst: Bool) throws {
        let broad = "fun text(value: Any) = first()"
        let specific = "fun text(value: String): String = value"
        let (sema, interner) = try SemaFixture(surface: "unselected callable reference overload", includeStdlib: false).make(source: """
        fun first() = consume(::text)
        \(broadOverloadFirst ? broad : specific)
        \(broadOverloadFirst ? specific : broad)
        fun consume(action: (String) -> String): String = action("abc")
        """)
        let symbol = try #require(sema.symbols.lookup(fqName: [interner.intern("first")]))
        #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.stringType)
    }

    @Test(arguments: [false, true], [false, true])
    func pendingMemberPropertiesDoNotFreezeTheExtensionReturn(
        declarationFirst: Bool,
        readLength: Bool
    ) throws {
        let use = "fun main() { println(1.measure()) }"
        let declaration = """
        fun text() = "abc"
        class Holder { val word = text() }
        fun Int.measure() = Holder().word\(readLength ? ".length" : "")
        """
        let (sema, interner) = try SemaFixture(surface: "pending member property dependency", includeStdlib: true).make(
            sources: sources(declaration: declaration, use: use, declarationFirst: declarationFirst)
        )
        let symbol = try #require(sema.symbols.lookup(fqName: [interner.intern("measure")]))
        let expectedReturnType = readLength ? sema.types.intType : sema.types.stringType
        #expect(sema.symbols.functionSignature(for: symbol)?.returnType == expectedReturnType)
    }

    @Test(arguments: [false, true], [0, 1])
    func getterAndDelegatedPropertyDependenciesUseTheirDeclarationContext(
        declarationFirst: Bool,
        form: Int
    ) throws {
        let use = "fun main() { println(1.measure()) }"
        let declaration = """
        fun text() = "abc"
        \(form == 0 ? "val word get() = text()" : "val word by lazy { text() }")
        fun Int.measure() = word.length
        """
        _ = try SemaFixture(surface: "getter and delegate extension dependencies", includeStdlib: true).make(
            sources: sources(declaration: declaration, use: use, declarationFirst: declarationFirst)
        )
    }

    @Test
    func inferredReturnPreservesGenericUpperBoundMetadata() throws {
        let (sema, interner) = try SemaFixture(surface: "inferred extension signature metadata", includeStdlib: true).make(source: """
        fun read() = "abc".measure()
        fun <T: CharSequence> T.measure() = length
        """)
        let symbol = try #require(sema.symbols.lookup(fqName: [interner.intern("measure")]))
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.returnType == sema.types.intType)
        #expect(signature.typeParameterUpperBoundsList.count == 1)
        #expect(signature.typeParameterUpperBoundsList.first?.isEmpty == false)
    }

    @Test(arguments: [false, true])
    func overloadedCallableReferenceUsesItsParameterShape(declarationFirst: Bool) throws {
        let use = "fun main() { println(1.measure()) }"
        let declaration = """
        fun text() = 1
        fun text(value: String) = value
        fun consume(action: (String) -> String) = action("abc").length
        fun Int.measure() = consume(::text)
        """
        _ = try SemaFixture(surface: "inferred overloaded callable reference dependency", includeStdlib: true).make(
            sources: sources(declaration: declaration, use: use, declarationFirst: declarationFirst)
        )
    }

    @Test
    func speculativeMemberCheckingRetainsDependencyWarnings() throws {
        let ctx = try semaContext(from: """
        class Caller { fun call() = wrapped() }
        @Deprecated("old") fun old(): Int = 1
        fun wrapped() = old()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .warning && $0.message.contains("old")
        })
    }

    @Test
    func unselectedOverloadDoesNotCreateADependencyCycle() throws {
        _ = try SemaFixture(surface: "unselected inferred overload dependency", includeStdlib: false).make(source: """
        fun Int.start() = this.foo(1)
        fun Int.foo(value: Int) = 1
        fun Int.foo(value: Any) = this.start()
        """)
    }

    @Test(arguments: [false, true])
    func speculativeMemberCheckingRetainsInvalidDependencyErrors(throughProperty: Bool) throws {
        let source = throughProperty ? """
        class Caller { fun call() = 1.use() }
        val word = missing()
        fun Int.use() = word
        """ : """
        class Caller { fun call() = broken() }
        fun broken() = missing()
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.message.contains("missing") })
    }

    @Test
    func callableReferenceDependencyRetainsItsInferredReturn() throws {
        _ = try SemaFixture(surface: "inferred callable reference dependency", includeStdlib: true).make(sources: [
            "fun main() { println(1.measure()) }",
            """
            fun text() = "abc"
            val producer = ::text
            fun Int.measure() = producer().length
            """,
        ])
    }

    @Test
    func rolledBackDependencyErrorCanBeEmittedAgain() {
        let diagnostics = DiagnosticEngine()
        let checkpoint = diagnostics.checkpoint()
        diagnostics.error("KSWIFTK-SEMA-0022", "Unresolved reference 'missing'.", range: nil)
        diagnostics.rollback(to: checkpoint)
        #expect(!diagnostics.hasError)
        diagnostics.error("KSWIFTK-SEMA-0022", "Unresolved reference 'missing'.", range: nil)
        #expect(diagnostics.hasError)
        #expect(diagnostics.count == 1)
    }

    @Test(arguments: [false, true], [false, true])
    func extensionDependenciesResolveFunctionsAndProperties(
        declarationFirst: Bool,
        throughProperty: Bool
    ) throws {
        let use = "fun main() { println(1.measure()) }"
        let declaration = """
        fun text() = "abc"
        \(throughProperty ? "val word = text()" : "")
        fun Int.measure() = \(throughProperty ? "word" : "text()").length
        """
        let (sema, interner) = try SemaFixture(surface: "inferred extension declaration dependencies", includeStdlib: true).make(
            sources: sources(declaration: declaration, use: use, declarationFirst: declarationFirst)
        )
        let symbol = try #require(sema.symbols.lookup(fqName: [interner.intern("measure")]))
        #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.intType)
    }

    @Test
    func sameNamedOverloadDoesNotFormAnInferenceCycle() throws {
        _ = try SemaFixture(surface: "inferred extension overload dependencies", includeStdlib: true).make(source: """
        fun keep() = listOf(1).filter { it.checked() }
        fun Int.checked() = this.checked(1)
        fun Int.checked(value: Int) = value > 0
        """)
    }

    @Test
    func moreSpecificOverloadDoesNotFormAnInferenceCycle() throws {
        _ = try SemaFixture(surface: "more specific inferred extension overload", includeStdlib: true).make(source: """
        fun keep() = listOf(1).filter { it.checked("value") }
        fun Int.checked(value: Any) = this.checked(1)
        fun Int.checked(value: Int) = true
        """)
    }

    @Test
    func explicitReturnBreaksARecursiveInferenceDependency() throws {
        _ = try SemaFixture(surface: "explicit extension return breaks recursion", includeStdlib: false).make(source: """
        fun Int.first() = this.second()
        fun Int.second(): Boolean = this == 0 || (this - 1).first()
        """)
    }

    @Test(arguments: [false, true])
    func genericNullableReturnKeepsItsTypeParameter(declarationFirst: Bool) throws {
        let use = """
        package sample
        fun read(value: String?): String? = value.identity()
        """
        let declaration = """
        package sample
        fun <T> T.identity() = this
        """
        let (sema, interner) = try SemaFixture(surface: "forward generic nullable extension return", includeStdlib: false).make(
            sources: sources(declaration: declaration, use: use, declarationFirst: declarationFirst)
        )
        let symbol = try #require(sema.symbols.lookup(fqName: ["sample", "identity"].map(interner.intern)))
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.returnType == signature.receiverType)
    }

    @Test(arguments: [false, true])
    func dependenciesUseTheDeclarationFileScope(declarationFirst: Bool) throws {
        let use = """
        package consumer
        import sample.isSafe
        fun keep() = listOf(1).filter { it.isSafe() }
        fun helper(): String = "caller scope"
        """
        let declaration = """
        package sample
        fun Int.isSafe() = this.checked()
        fun Int.checked() = helper(this)
        fun helper(value: Int): Boolean = value > 0
        """
        let sources = sources(declaration: declaration, use: use, declarationFirst: declarationFirst)
        let (sema, interner) = try SemaFixture(surface: "forward extension dependencies", includeStdlib: true).make(sources: sources)
        for name in ["isSafe", "checked"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["sample", name].map(interner.intern)))
            #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.booleanType)
        }
    }

    @Test(arguments: [false, true])
    func nonBooleanPredicateStillFails(declarationFirst: Bool) throws {
        let use = """
        package sample
        fun keep() = listOf(1).filter { it.isSafe() }
        """
        let declaration = """
        package sample
        fun Int.isSafe() = 1
        """
        let ctx = try semaContext(from: sources(declaration: declaration, use: use, declarationFirst: declarationFirst), expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let symbol = try #require(ctx.symbol("sample.isSafe"))
        #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.intType)
    }

    @Test(arguments: [false, true])
    func inferredRecursiveExtensionsRequireAReturnType(mutual: Bool) throws {
        let source = """
        fun Int.first() = \(mutual ? "this.second()" : "this.first()")
        \(mutual ? "fun Int.second() = this.first()" : "")
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" })
    }

    @Test(arguments: [false, true], [false, true])
    func arrayPredicateResolvesBeforeOrAfterItsDeclaration(
        declarationFirst: Bool,
        explicitReturn: Bool
    ) throws {
        let use = """
        package sample
        fun main(){val grid=arrayOf("...".toCharArray());println(listOf(Point(0,0)).filter {grid.isSafe(it)})}
        """
        let declaration = """
        package sample
        data class Point(val x:Int,val y:Int)
        fun Array<CharArray>.isSafe(at:Point)\(explicitReturn ? ": Boolean" : "") = at.y in this.indices && at.x in this[at.y].indices
        """
        let sources = sources(declaration: declaration, use: use, declarationFirst: declarationFirst)
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbol = try #require(ctx.symbol("sample.isSafe"))
        #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.booleanType)
        let ast = try #require(ctx.ast)
        // The arena also retains discarded parse alternatives. Check the call
        // that Sema actually visited, then require its source callee binding.
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, _)? = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "isSafe",
                  sema.bindings.exprType(for: id) != nil
            else { return nil }
            return id
        }
        #expect(calls.count == 1)
        for call in calls {
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee == symbol)
            #expect(sema.bindings.exprType(for: call) == sema.types.booleanType)
        }
    }

    private func sources(declaration: String, use: String, declarationFirst: Bool) -> [String] {
        declarationFirst ? [declaration, use] : [use, declaration]
    }
}

/// KUU-3944: an expression-bodied member function inferred ahead of source
/// order must resolve its inferred *member property* dependencies on demand.
/// Otherwise a caller in an earlier-compiled file sees the header `Any?`
/// placeholder, and an extension call on the result — `joinToString` here —
/// stays unresolved (KSWIFTK-SEMA-0024).
@Suite
struct CrossFileInferredMemberDependencyTests {
    @Test
    func inferredMemberReturnDependingOnInferredMemberPropertyResolvesInEitherFileOrder() throws {
        let use = """
        package sample
        fun joined(box: Box<Int>): String = box.items(1).joinToString(",")
        """
        let declarations = """
        package sample
        class Box<T> {
            private val data = linkedMapOf<T, MutableList<Int>>()
            fun items(key: T) = data[key] ?: emptyList()
        }
        """

        for sources in [[use, declarations], [declarations, use]] {
            let (sema, interner) = try SemaFixture(
                surface: "inferred member return reading an inferred member property",
                includeStdlib: true
            ).make(sources: sources)

            let items = try #require(sema.symbols.lookup(
                fqName: ["sample", "Box", "items"].map(interner.intern)
            ))
            // The inferred return must not stay at the header `Any?`
            // placeholder — `joinToString` resolved only because it is a
            // concrete List type.
            let returnType = try #require(sema.symbols.functionSignature(for: items)?.returnType)
            #expect(returnType != sema.types.nullableAnyType)
            #expect(returnType != sema.types.errorType)
            guard case let .classType(returnClass) = sema.types.kind(of: returnType) else {
                Issue.record("Expected a nominal List return type, got kind \(sema.types.kind(of: returnType))")
                return
            }
            #expect(returnClass.nullability == .nonNull)
            let returnSymbolName = sema.symbols.symbol(returnClass.classSymbol)?.name
            #expect(returnSymbolName == interner.intern("List") || returnSymbolName == interner.intern("MutableList"))
        }
    }

    @Test
    func inferredMemberReturnDependingOnConstructorParameterBackedPropertyResolvesInEitherFileOrder() throws {
        let use = """
        package sample
        fun readLabel(tag: Tag): Int = tag.read()
        fun readZero(tag: Tag): Int = tag.viaNoArgs()
        fun readOne(tag: Tag): Int = tag.viaArg()
        """
        let declarations = """
        package sample
        class Tag(seed: Int) {
            private val label = seed + 1
            fun read() = label
            fun viaNoArgs() = route()
            fun viaArg() = route(2)
            fun Tag.route(): Int = label
            fun Tag.route(value: Int): Int = value
        }
        fun route(): String = "outer"
        fun route(value: Int): String = "outer"
        """

        for sources in [[use, declarations], [declarations, use]] {
            let (sema, interner) = try SemaFixture(
                surface: "inferred member return reading a ctor-parameter property",
                includeStdlib: false
            ).make(sources: sources)

            let read = try #require(sema.symbols.lookup(
                fqName: ["sample", "Tag", "read"].map(interner.intern)
            ))
            #expect(sema.symbols.functionSignature(for: read)?.returnType == sema.types.intType)
            for name in ["viaNoArgs", "viaArg"] {
                let function = try #require(sema.symbols.lookup(
                    fqName: ["sample", "Tag", name].map(interner.intern)
                ))
                #expect(sema.symbols.functionSignature(for: function)?.returnType == sema.types.intType)
            }
        }
    }

    @Test
    func inferredMemberReturnDependingOnExplicitThisPropertyResolvesInEitherFileOrder() throws {
        let use = """
        package sample
        fun joined(box: Box<Int>): String = box.items(1).joinToString(",")
        """
        let declarations = """
        package sample
        class Box<T> {
            private val data = linkedMapOf<T, MutableList<Int>>()
            fun items(key: T) = this.data[key] ?: emptyList()
        }
        """

        for sources in [[use, declarations], [declarations, use]] {
            let (sema, interner) = try SemaFixture(
                surface: "inferred member return reading an inferred property via this",
                includeStdlib: true
            ).make(sources: sources)

            let items = try #require(sema.symbols.lookup(
                fqName: ["sample", "Box", "items"].map(interner.intern)
            ))
            let returnType = try #require(sema.symbols.functionSignature(for: items)?.returnType)
            #expect(returnType != sema.types.nullableAnyType)
            #expect(returnType != sema.types.errorType)
            guard case let .classType(returnClass) = sema.types.kind(of: returnType) else {
                Issue.record("Expected a nominal List return type, got kind \(sema.types.kind(of: returnType))")
                return
            }
            let returnSymbolName = sema.symbols.symbol(returnClass.classSymbol)?.name
            #expect(returnSymbolName == interner.intern("List") || returnSymbolName == interner.intern("MutableList"))
        }
    }

    @Test
    func inferredObjectMemberReturnDependingOnInferredMemberPropertyResolvesInEitherFileOrder() throws {
        let use = """
        package sample
        fun sizeOf(text: String): Int = Registry.sizeOf(text)
        """
        let declarations = """
        package sample
        object Registry {
            private val table = linkedMapOf<String, Int>()
            fun sizeOf(key: String) = table[key] ?: 0
        }
        """

        for sources in [[use, declarations], [declarations, use]] {
            let (sema, interner) = try SemaFixture(
                surface: "inferred object member return reading an inferred member property",
                includeStdlib: true
            ).make(sources: sources)

            let sizeOf = try #require(sema.symbols.lookup(
                fqName: ["sample", "Registry", "sizeOf"].map(interner.intern)
            ))
            #expect(sema.symbols.functionSignature(for: sizeOf)?.returnType == sema.types.intType)
        }
    }

    /// KUU-4479: operator desugars (`o[i]`, `o + x`, `-o`, `o[i] += v`) must
    /// infer a forward-declared operator member's expression-body return type
    /// on demand instead of reading the header's `Any` placeholder, which used
    /// to surface as KSWIFTK-SEMA-0469 against the caller's declared return.
    @Test
    func forwardDeclaredOperatorMembersInferReturnTypesForOperatorSyntax() throws {
        let uses = """
        package sample
        fun selGet(o: OpBox, i: Int): Int = o[i]
        fun selPlus(o: OpBox, x: Int): Int = o + x
        fun selMinus(o: OpBox, x: Int): Int = o - x
        fun selNeg(o: OpBox): Int = -o
        fun selSet(o: OpBox, i: Int, v: Int) { o[i] = v }
        fun selInvoke(o: OpBox): Int = o()
        fun selCompare(o: OpBox, x: OpBox): Boolean = o < x
        fun selContains(o: OpBox, i: Int): Boolean = i in o
        fun selCompound(o: OpBox, i: Int) { o[i] += 5 }
        """
        let declarations = """
        package sample
        class OpBox(val x: Int) {
            operator fun get(i: Int) = i
            operator fun set(i: Int, v: Int) {}
            operator fun plus(v: Int) = v
            operator fun minus(v: Int) = v
            operator fun unaryMinus() = -x
            operator fun compareTo(o: OpBox) = x - o.x
            operator fun contains(i: Int) = i == x
            operator fun invoke() = 7
        }
        """

        for sources in [[uses + "\n" + declarations], [uses, declarations], [declarations, uses]] {
            _ = try SemaFixture(
                surface: "forward-declared operator member inferred returns",
                includeStdlib: false
            ).make(sources: sources)
        }
    }
}
