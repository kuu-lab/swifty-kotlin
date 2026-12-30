@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct PrivateMemberCandidateSelectionTests {
    @Test
    func accessibleInterfacePropertyWinsOverInheritedPrivateProperties() throws {
        try assertNoSemaErrors("""
        package test

        interface A {
            val c: String
                get() = "OK"
        }

        interface B {
            private val c: String
                get() = "FAIL"
        }

        open class C {
            private val c: String = "FAIL"
        }

        open class D : C(), A, B {
            val b = c
        }

        fun box(): String = D().c
        """)
    }

    @Test
    func lateinitPropertyWithPrivateSetterAllowsCompoundAssignment() throws {
        try assertNoSemaErrors("""
        class X {
            var value = ""

            operator fun plusAssign(data: String) {
                value += data
            }
        }

        abstract class A {
            lateinit var x: X
                private set

            fun init() {
                x = X()
            }
        }

        class B : A()

        fun box(): String {
            val a = B()
            a.init()
            a.x += "OK"
            return a.x.value
        }
        """)
    }

    @Test
    func propertyWithPrivateSetterAllowsCompoundAssignment() throws {
        try assertNoSemaErrors("""
        class X {
            var value = ""

            operator fun plusAssign(data: String) {
                value += data
            }
        }

        abstract class A {
            var x: X = X()
                private set
        }

        class B : A()

        fun box(): String {
            val a = B()
            a.x += "OK"
            return a.x.value
        }
        """)
    }

    private func assertNoSemaErrors(_ source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }
}

@Suite
struct PrivateMemberExtensionTests {
    @Test(arguments: [false, true])
    func stringHelperResolvesInsideItsDeclaringClass(nested: Bool) throws {
        let host = """
        class Host {
            private fun String.helper(): String = this
            fun use(s: String) = s.helper()
            fun use2() = "x".helper()
        }
        """
        let ctx = try kirContext(from: nested ? "class Outer { \(host) }" : host, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let helper = try findKIRFunction(named: "helper", in: module, interner: ctx.interner)
        #expect(helper.params.count == 2)
        #expect(helper.params[1].type == sema.types.stringType)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: helper.symbol) != nil)
        for name in ["use", "use2"] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            #expect(function.returnType == sema.types.stringType)
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else {
                    return false
                }
                return symbol == helper.symbol && arguments.count == 2
            })
        }
    }

    /// KUU-3746: `C().length` must resolve to the member `length`, not the
    /// same-named private member extension `Box.length` — the extension is
    /// never applicable (its receiver is `Box`, not `C`) and is invisible
    /// outside `C` anyway, so its privacy must not be diagnosed.
    @Test
    func memberAccessPrefersMemberOverPrivateMemberExtension() throws {
        let ctx = try kirContext(from: """
        class Box(val size: Int)
        class C {
            private val Box.length: Int
                get() = size
            val length: Int get() = 2
        }
        fun main() = println(C().length)
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let memberProperties = sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("C"), ctx.interner.intern("length"),
        ]).filter { candidate in
            sema.symbols.symbol(candidate)?.kind == .property
                && sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
        }
        let member = try #require(memberProperties.first)
        #expect(sema.bindings.identifierSymbols.values.contains(member))
    }

    /// The member extension remains reachable where both receivers exist:
    /// `b.length` inside a `C` member binds the private extension getter.
    @Test
    func memberExtensionResolvesInsideDeclaringClass() throws {
        let ctx = try kirContext(from: """
        class Box(val size: Int)
        class C {
            private val Box.length: Int
                get() = size
            fun read(b: Box) = b.length
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    /// A member extension that is applicable via an implicit dispatch
    /// receiver must still report its `private` visibility from outside the
    /// declaring class — only non-applicable extension candidates are
    /// discarded before the access check (KUU-3746).
    @Test
    func privateMemberExtensionGetterStillErrorsFromOutside() throws {
        let ctx = try semaContext(from: """
        class Box(val size: Int)
        class C {
            private val Box.length: Int
                get() = size
        }
        fun main() {
            val c = C()
            with(c) { println(Box(3).length) }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0040", atLeast: true)], includeStdlib: true)

        let privateAccessErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0040")
        #expect(privateAccessErrors.count == 1, "\(ctx.diagnostics.diagnostics)")
    }

    /// Same FQName shape without the private modifier: the member still
    /// wins over the non-private member extension on `C().length`.
    @Test
    func memberAccessPrefersMemberOverNonPrivateMemberExtension() throws {
        let ctx = try kirContext(from: """
        class Box(val size: Int)
        class C {
            val Box.length: Int
                get() = size
            val length: Int get() = 2
        }
        fun main() = println(C().length)
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let memberProperties = sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("C"), ctx.interner.intern("length"),
        ]).filter { candidate in
            sema.symbols.symbol(candidate)?.kind == .property
                && sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
        }
        let member = try #require(memberProperties.first)
        #expect(sema.bindings.identifierSymbols.values.contains(member))
    }

    @Test
    func privateMemberExtensionSetterUsesLexicalClassVisibility() throws {
        let ctx = try semaContext(from: """
        class Owner {
            var Int.value: String
                get() = "before"
                private set(value) {}

            fun writeFromLocalClass() {
                class Local {
                    fun write() { 42.value = "inside" }
                }
                Local().write()
            }
        }

        fun withOwner(owner: Owner, block: Owner.() -> Unit) { owner.block() }

        class Outsider {
            fun write(owner: Owner) {
                withOwner(owner) { 42.value = "outside" }
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0040", atLeast: true)], includeStdlib: false)

        let privateAccessErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0040")
        #expect(privateAccessErrors.count == 1, "\(ctx.diagnostics.diagnostics)")
        let errorRange = try #require(privateAccessErrors.first?.primaryRange)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("Owner.value"))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
        let assignments = ast.arena.exprs.enumerated().compactMap { index, expression -> (ExprID, String, SourceRange)? in
            guard case let .memberAssign(_, name, value, range) = expression,
                  ctx.interner.resolve(name) == "value",
                  case let .stringLiteral(literal, _) = ast.arena.expr(value)
            else { return nil }
            return (ExprID(rawValue: Int32(index)), ctx.interner.resolve(literal), range)
        }
        #expect(assignments.count == 2)
        let inside = try #require(assignments.first { $0.1 == "inside" })
        let outside = try #require(assignments.first { $0.1 == "outside" })
        #expect(sema.bindings.callBinding(for: inside.0)?.chosenCallee == setter)
        #expect(sema.bindings.callBinding(for: inside.0)?.parameterMapping == [0: 0])
        #expect(errorRange == outside.2)
    }
}

@Suite
struct PrivateNestedComparableTests {
    @Test
    func privateNestedComparableSequenceCanBeSortedAndIndexed() throws {
        let ctx = try semaContext(from: """
        class Solver {
            private class Hand(val bid: Int) : Comparable<Hand> {
                override fun compareTo(other: Hand): Int = bid - other.bid
            }
            fun run(): Int = sequenceOf(Hand(3), Hand(1)).sorted().mapIndexed { index,hand -> hand.bid * (index+1) }.sum()
        }
        fun main() { println(Solver().run())}
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected error codes: \(errors.map(\.code))")
    }
}

@Suite
struct PrivateNestedContainsFoldTests {
    @Test(arguments: ["{ 3L in it }", "{ range -> 3L in range }"])
    func cachedPredicateRetainsGenericReceiverSubstitution(predicate: String) throws {
        let source = """
        interface Values<T>
        interface SpecificValues<T> : Values<T>
        fun <T> SpecificValues<T>.firstOrNull(): T? = null
        fun <T> Values<T>.firstOrNull(predicate: (T) -> Boolean): T? = null
        class Solver {
            private class Range(val start: Long) {
                operator fun contains(n: Long) = n == start
                fun translate(n: Long) = n + 10L
            }
            private val ranges: SpecificValues<Range> = null!!
            fun solve(): Long = ranges.firstOrNull \(predicate)?.translate(3L) ?: 3L
        }
        """
        let path = "__cached_receiver_predicate.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        try expectPredicateBindings(in: ctx, nested: true)
    }

    @Test(arguments: [false, true], ["{ acc in it }", "{ range -> acc in range }", "{ it.contains(acc) }"])
    func nestedPredicatePreservesElementType(nested: Bool, predicate: String) throws {
        let ctx = try semaContext(from: program(nested: nested, predicate: predicate), includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        try expectPredicateBindings(in: ctx, nested: nested)
    }

    @Test(arguments: [false, true])
    func emptySetRetainsPrivateNestedElementType(explicitPropertyType: Bool) throws {
        let source = program(nested: true, predicate: "{ acc in it }", elements: "emptySet<Range>()")
        let ctx = try semaContext(from: explicitPropertyType
            ? source.replacingOccurrences(of: "private val maps=", with: "private val maps:List<Set<Range>> = ")
            : source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        try expectPredicateBindings(in: ctx, nested: true)
    }

    @Test(
        arguments: ["Int", "String", "Boolean"],
        [
            ("{ wrong in it }", "KSWIFTK-TYPE-0001"),
            ("{ it.contains(wrong) }", "KSWIFTK-SEMA-0473"),
        ]
    )
    func nonLongContainsArgumentsRemainRejected(
        argumentType: String,
        predicateCase: (predicate: String, expectedCode: String)
    ) throws {
        let (predicate, expectedCode) = predicateCase
        let source = program(nested: true, predicate: predicate)
            .replacingOccurrences(of: "fun solve():Long", with: "fun solve(wrong:\(argumentType)):Long")
            .replacingOccurrences(of: "fun main(){println(Solver().solve())}", with: "")
        let ctx = try semaContext(from: source, expecting: [.error(count: 1)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1)
        #expect(errors.allSatisfy { $0.code == expectedCode },
                "Reject the contains operand after resolving the predicate parameter: \(errors)")
        try expectPredicateBindings(in: ctx, nested: true, containsIsValid: false)
    }

    private func program(nested: Bool, predicate: String, elements: String = "setOf(Range(3L))") -> String {
        let range = "private data class Range(val start:Long) { operator fun contains(n:Long)=n==start; fun translate(n:Long)=n+10L }"
        return """
        \(nested ? "class Solver { " + range : range + "\nclass Solver {")
        private val maps=listOf(\(elements))
        fun solve():Long=maps.fold(3L){acc,ranges->ranges.firstOrNull \(predicate)?.translate(acc) ?: acc} }
        fun main(){println(Solver().solve())}
        """
    }

    private func expectPredicateBindings(
        in ctx: CompilationContext, nested: Bool, containsIsValid: Bool = true
    ) throws {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ownerName = nested ? ["Solver", "Range"] : ["Range"]
        let rangeSymbol = try #require(sema.symbols.lookup(fqName: ownerName.map(ctx.interner.intern)))
        let rangeType = sema.types.make(.classType(ClassType(classSymbol: rangeSymbol)))
        var searchCalls = 0
        var containsCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let sourceRange = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: sourceRange.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee)
            else { continue }
            if ctx.interner.resolve(symbol.name) == "firstOrNull" {
                let resultType = sema.bindings.exprType(for: id)
                let expectedType = sema.types.makeNullable(rangeType)
                #expect(resultType == expectedType)
                #expect(binding.substitutedTypeArguments == [rangeType])
                searchCalls += 1
            } else if ctx.interner.resolve(symbol.name) == "contains" {
                #expect(symbol.fqName.map(ctx.interner.resolve) == ownerName + ["contains"])
                containsCalls += 1
            }
        }
        #expect(searchCalls == 1)
        #expect(containsCalls == (containsIsValid ? 1 : 0))
    }
}

@Suite
struct PrivateNestedWildcardImportTests {
    @Test
    func nestedClassifierStarImportIsAvailableInsideItsPrivateOwner() throws {
        let source = """
        package sample
        import sample.A.B.*

        class A {
            private class B { class D }
            fun make(): String {
                D()
                return "OK"
            }
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fileID = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath()))
        let scope = try #require(TypeCheckScopeBuilder().buildFileScopes(
            ast: ast,
            sema: sema,
            interner: ctx.interner,
            sourceManager: ctx.sourceManager
        )[fileID.rawValue])
        let nestedType = try #require(ctx.symbol("sample.A.B.D"))
        #expect(scope.lookup(ctx.interner.intern("D")).contains(nestedType))
    }

    @Test
    func nestedClassifierStarImportStillRejectsUseOutsideItsPrivateOwner() throws {
        let declaration = """
        package sample

        class A {
            private class B { class D }
            fun make(): String = D().toString()
        }
        """
        let usage = """
        package client
        import sample.A.B.*

        class Outside { fun outside(): Any = D() }
        """
        try withTemporaryFiles(contents: [declaration, usage]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            do { try runSema(ctx) } catch {}
            let sema = try #require(ctx.sema)
            let privateOwner = try #require(ctx.symbol("sample.A.B"))
            let nestedType = try #require(ctx.symbol("sample.A.B.D"))
            #expect(sema.symbols.parentSymbol(for: nestedType) == privateOwner)
            let outside = try #require(ctx.symbol("client.Outside"))
            #expect(sema.symbols.parentSymbol(for: outside) == nil)
            let fileID = try #require(ctx.sourceManager.fileID(forPath: paths[1]))
            let ast = try #require(ctx.ast)
            let scope = try #require(TypeCheckScopeBuilder().buildFileScopes(
                ast: ast,
                sema: sema,
                interner: ctx.interner,
                sourceManager: ctx.sourceManager
            )[fileID.rawValue])
            #expect(scope.lookup(ctx.interner.intern("D")).contains(nestedType))
            #expect(!VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: ctx.interner)
                .isAccessible(try #require(sema.symbols.symbol(nestedType)), fromFile: fileID, enclosingClass: nil))
            let errors = ctx.errorDiagnostics
            #expect(!errors.isEmpty, "Expected the inaccessible nested type use to be rejected")
            #expect(errors.allSatisfy { ["KSWIFTK-SEMA-0040", "KSWIFTK-SEMA-0023"].contains($0.code) }, "Unexpected diagnostics: \(errors)")
        }
    }

    @Test
    func qualifiedNestedTypeControlNeedsNoImport() throws {
        let source = """
        package sample

        class A {
            private class B { class D }
            fun make(): String {
                B.D()
                return "OK"
            }
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitNestedClassifierImportIsCheckedAtItsUseSite() throws {
        let source = """
        package sample
        import sample.Obj.CInObj.Tt

        private object Obj {
            private class CInObj { class Tt }
            fun make(): Any {
                Tt()
                return "OK"
            }
        }

        fun box(): Any = Obj.make()
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
