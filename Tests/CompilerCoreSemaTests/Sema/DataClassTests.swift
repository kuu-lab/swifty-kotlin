#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct DataClassConstructorParameterTests {
    @Test(arguments: [EmitMode.kirDump, .jvmClass])
    func primaryVarargIsRejectedButOtherVarargsAreAllowed(emit: EmitMode) throws {
        let invalid = """
        data class Bad(vararg val values: Int)
        data class BadVar(vararg var values: String)
        data class BadMiddle(val first: String, vararg val rest: String, val last: String)
        data class BadNoProperty(vararg values: String)
        """
        let context = makeContextFromSource(invalid, emit: emit)
        try runSema(context)
        let varargs = context.diagnosticsWithCode("KSWIFTK-SEMA-DATA-CTOR-VARARG", severity: .error)
        #expect(varargs.count == 4)
        #expect(varargs.allSatisfy { $0.message == "Primary constructor vararg parameters are prohibited for data classes." })
        let ast = try #require(context.ast)
        let expectedRanges = ast.arena.decls.compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(value) = declaration else { return nil }
            return value
        }.flatMap { declaration in
            declaration.primaryConstructorParams.filter(\.isVararg).compactMap(\.varargRange)
        }
        #expect(expectedRanges.count == 4)
        #expect(varargs.compactMap(\.primaryRange).map(\.start.offset).sorted() == expectedRanges.map(\.start.offset).sorted())
        #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-DATA-CTOR", severity: .error).count == 1)

        let valid = """
        data class Good(val values: Array<String>)
        data class GoodSecondary(val text: String) {
            constructor(vararg values: String) : this("")
        }
        class Ordinary(vararg val values: String)
        class OrdinaryVar(vararg var values: String)
        fun ordinary(vararg names: String) {}
        """
        let control = makeContextFromSource(valid, emit: emit)
        try runSema(control)
        #expect(!control.diagnostics.hasError, "\(control.diagnostics.diagnostics)")
    }
}

@Suite
struct DataClassComponentNTests {

    // Regression test for the bug reported in PR #1281 follow-up:
    // specializeComponentReturnType was applied only to inferDestructuringDeclExpr
    // but NOT to inferForDestructuringExpr, so for-loop destructuring of generic
    // Pair/tuple types still returned the raw type-parameter instead of the
    // concrete substituted type.

    // MARK: - Consolidated runSema clean tests

    @Test
    func testRunSemaClean() throws {

        let sources: [String] = [
            // testForLoopDestructuringPairSpecializesComponentReturnType
            """
            package sample0

                    fun demo() {
                        val pairs: List<Pair<String, Int>> = listOf(Pair("a", 1), Pair("b", 2))
                        for ((k, v) in pairs) {
                            k.length + v
                        }
                    }

            """,
            // testComponentNUsesOwnerVisibilityForPrivateDataClass
            """
            package sample1

                    package test

                    private data class Secret(val value: Int)

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            _ = try #require(ctx.ast)

            let sema = try #require(ctx.sema)

            let interner = ctx.interner

            // === testForLoopDestructuringPairSpecializesComponentReturnType ===

            do {

                let sample0Path = paths[0]

                let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

                #expect(
                    !(sample0Diagnostics.contains { $0.severity == .error }),
                    "Expected for-loop pair destructuring to compile without sema errors, got: \(sample0Diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: ", "))"
                )

            }

            // === testComponentNUsesOwnerVisibilityForPrivateDataClass ===

            do {

                let sample1Path = paths[1]


                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                let componentFQName = [
                    interner.intern("test"),
                    interner.intern("Secret"),
                    interner.intern("component1"),
                ]

                let componentSymbolID = try #require(sema.symbols.lookupAll(fqName: componentFQName).first)
                let componentSymbol = try #require(sema.symbols.symbol(componentSymbolID))

                #expect(componentSymbol.visibility == .private)
                let owner = try #require(sema.symbols.lookup(fqName: Array(componentFQName.dropLast())))
                #expect(sema.symbols.symbol(owner)?.visibility == componentSymbol.visibility)
                #expect(sema.symbols.parentSymbol(for: componentSymbolID) == owner)
                #expect(sema.symbols.functionSignature(for: componentSymbolID)?.returnType == sema.types.intType)
                #expect(
                    !(sample1Diagnostics.contains { $0.severity == .error }),
                    "Unexpected diagnostics: \(sample1Diagnostics.map(\.message))"
                )

            }

        }
    }

    @Test
    func testForLoopDestructuringConcreteMapSubtype() throws {
        let source = """
        fun main() {
            val values = linkedMapOf("a" to 1)
            for ((key, value) in values) {
                println("$key=$value")
            }
        }
        """

        let ctx = try semaContext(from: [source], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "Concrete LinkedHashMap destructuring should type-check: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }

    @Test
    func testDataClassDestructuringReportsMissingComponents() throws {
        let source = """
        interface TestIterator<E> {
            operator fun hasNext(): Boolean
            operator fun next(): E
        }

        interface TestIterable<E> {
            operator fun iterator(): TestIterator<E>
        }

        data class C(val first: Int, val second: Int)

        fun parenthesizedForLoop(items: TestIterable<C>) {
            for ((x, _, z) in items) {}
        }

        fun bracketedForLoop(items: TestIterable<C>) {
            for ([x, _, z] in items) {}
        }

        fun destructuringDeclaration(value: C) {
            val (x, _, z) = value
        }
        """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            let missingComponentErrors = errors.filter { $0.message.contains("component3()") }

            #expect(
                missingComponentErrors.count == 3,
                "Expected a missing component3 diagnostic for both for-loop delimiters and a local declaration, got: \(errors.map { "\($0.code): \($0.message)" })"
            )
            #expect(
                errors.filter { $0.code == "KSWIFTK-SEMA-0087" }.count == 2,
                "Expected both for-loop forms to report KSWIFTK-SEMA-0087, got: \(errors.map { "\($0.code): \($0.message)" })"
            )
            #expect(
                errors.filter { $0.code == "KSWIFTK-SEMA-0086" }.count == 1,
                "Expected the local destructuring declaration to report KSWIFTK-SEMA-0086, got: \(errors.map { "\($0.code): \($0.message)" })"
            )
        }
    }

    @Test
    func testForLoopDestructuringBracketSyntaxWithArrayListPairs() throws {
        let source = """
        interface ArrayListIterator<E> {
            operator fun hasNext(): Boolean
            operator fun next(): E
        }

        interface ArrayList<E> {
            operator fun iterator(): ArrayListIterator<E>
        }

        interface Pair<A, B> {
            operator fun component1(): A
            operator fun component2(): B
        }

        fun probe(alist: ArrayList<Pair<Int, Int>>) {
            var result = 0
            for ([i: Int, z: Int] in alist) {
                result += i + z
            }
        }
        """

        let ctx = try semaContext(from: [source], includeStdlib: false)

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "Bracket destructuring over ArrayList<Pair<Int, Int>> should type-check: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }

    // KUU-3254: a generated componentN() must be able to override the
    // closest superclass member with the same name and arity. A member that
    // is effectively final, or whose return type is incompatible with the
    // generated one, reports KSWIFTK-SEMA-0442 at the data class. Interface,
    // abstract and private members never conflict.
    @Test
    func testComponentNSupertypeConflictDiagnostics() throws {
        let sources: [String] = [
            // 0: final-by-default class member conflicts.
            """
            package s0
            open class Base { fun component1(): String = "x" }
            data class FinalMember(val field: String) : Base()
            """,
            // 1: explicit `final` member conflicts too.
            """
            package s1
            open class Base { final fun component1(): String = "x" }
            data class ExplicitFinal(val field: String) : Base()
            """,
            // 2: the conflict follows the inheritance chain up to the
            //    defining class.
            """
            package s2
            open class Base { fun component1(): String = "x" }
            abstract class Mid : Base()
            data class DeepConflict(val field: String) : Mid()
            """,
            // 3: a different return type still conflicts for a final member.
            """
            package s3
            open class Base { fun component1(): Int = 1 }
            data class FinalReturnMismatch(val field: String) : Base()
            """,
            // 4: an overridable member with an incompatible return type
            //    also conflicts.
            """
            package s4
            open class Base { open fun component1(): Int = 1 }
            data class OpenReturnMismatch(val field: String) : Base()
            """,
            // 5: an overridable member with a covariant return type is a
            //    legitimate override target.
            """
            package s5
            open class Base { open fun component1(): Number = 1 }
            data class CovariantReturn(val field: Int) : Base()
            """,
            """
            package s6
            open class Base { open fun component1(): Any = "x" }
            data class AnyReturn(val field: String) : Base()
            """,
            // 7: interface members — abstract or default — are implemented
            //    by the generated componentN.
            """
            package s7
            interface I { fun component1(): String }
            data class InterfaceMember(val field: String) : I
            """,
            """
            package s8
            interface I { fun component1(): String = "i" }
            data class InterfaceDefault(val field: String) : I
            """,
            // 9: abstract class abstract members are implemented too.
            """
            package s9
            abstract class Base { abstract fun component1(): String }
            data class AbstractMember(val field: String) : Base()
            """,
            // 10: private superclass members are invisible.
            """
            package s10
            open class Base { private fun component1(): String = "x" }
            data class PrivateMember(val field: String) : Base()
            """,
            // 11: members with parameters never conflict.
            """
            package s11
            open class Base { fun component1(n: Int): String = "x" }
            data class ParameterisedMember(val field: String) : Base()
            """,
            // 12: only the generated indices conflict — component2 of the
            //     supertype does not clash with a single-property class.
            """
            package s12
            open class Base { fun component2(): Int = 2 }
            data class SingleProperty(val field: String) : Base()
            """,
            // 13: a conflicting index is diagnosed while later indices are
            //     still free to generate.
            """
            package s13
            open class Base { fun component1(): String = "x" }
            data class TwoProperties(val field: String, val n: Int) : Base()
            """,
            // 14: a property named componentN is not a function member.
            """
            package s14
            open class Base { val component1: String get() = "x" }
            data class PropertyMember(val field: String) : Base()
            """,
            // 15: an open member in the direct superclass is overridable.
            """
            package s15
            open class Base { open fun component1(): String = "x" }
            data class OpenMember(val field: String) : Base()
            """,
            // 16: an interface member with an incompatible return type
            //     conflicts — the generated member cannot validly implement it.
            """
            package s16
            interface I { fun component1(): Int }
            data class InterfaceMismatch(val field: String) : I
            """,
            // 17: an abstract member with different arity is not implemented
            //     by the generated componentN — reported by the abstract
            //     member check, not the conflict check.
            """
            package s17
            interface I { fun component1(n: Int): String }
            data class InterfaceArity(val field: String) : I
            """,
            // 18: an abstract class member with an incompatible return type
            //     conflicts just like an interface member.
            """
            package s18
            abstract class Base { abstract fun component1(): Int }
            data class AbstractMismatch(val field: String) : Base()
            """,
            // 19: with two interfaces, only the incompatible member conflicts.
            """
            package s19
            interface I1 { fun component1(): String }
            interface I2 { fun component1(): Int }
            data class TwoInterfaces(val field: String) : I1, I2
            """,
            // 20: the closest redeclaration is what the generated member must
            //     override — a final override mid-chain conflicts.
            """
            package s20
            open class Base { open fun component1(): Int = 1 }
            open class Mid : Base() { final override fun component1(): Int = 2 }
            data class ShadowedByFinal(val field: String) : Mid()
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            func componentConflicts(_ path: String) -> [CompilerCore.Diagnostic] {
                diagnosticsForPath(path, in: ctx).filter {
                    $0.severity == .error && $0.code == "KSWIFTK-SEMA-0442"
                }
            }
            func otherErrors(_ path: String) -> [CompilerCore.Diagnostic] {
                diagnosticsForPath(path, in: ctx).filter {
                    $0.severity == .error && $0.code != "KSWIFTK-SEMA-0442"
                }
            }

            let conflicted = [0, 1, 2, 3, 4, 13, 16, 18, 19, 20]
            let clean = [5, 6, 7, 8, 9, 10, 11, 12, 14, 15]

            for index in conflicted {
                let errors = componentConflicts(paths[index])
                #expect(
                    errors.count == 1,
                    "Source \(index) should report exactly one KSWIFTK-SEMA-0442, got: \(diagnosticsForPath(paths[index], in: ctx).map { "\($0.code): \($0.message)" })"
                )
            }
            for index in clean {
                let errors = componentConflicts(paths[index])
                #expect(
                    errors.isEmpty,
                    "Source \(index) should not report KSWIFTK-SEMA-0442, got: \(diagnosticsForPath(paths[index], in: ctx).map { "\($0.code): \($0.message)" })"
                )
            }

            // Source 17 has an arity-mismatched abstract member: no conflict,
            // but the abstract-completeness check must still report it.
            let arityErrors = diagnosticsForPath(paths[17], in: ctx).filter { $0.severity == .error }
            #expect(
                componentConflicts(paths[17]).isEmpty
                    && arityErrors.contains { $0.code == "KSWIFTK-SEMA-ABSTRACT" },
                "Source 17 should report SEMA-ABSTRACT only, got: \(arityErrors.map { "\($0.code): \($0.message)" })"
            )

            // Non-conflict sources must be otherwise error-free.
            for index in clean {
                let errors = otherErrors(paths[index])
                #expect(
                    errors.isEmpty,
                    "Source \(index) should compile without other errors, got: \(errors.map { "\($0.code): \($0.message)" })"
                )
            }
        }
    }

    @Test
    func testDataClassComponentNConflictsWithUserDeclaration() throws {
        let sources: [String] = [
            """
            data class P(var x: Int) {
                operator fun component1() = x
                operator fun component2() = x + 1
            }

            fun destructure(value: P) {
                val (first, second) = value
            }
            """,
            """
            data class Q(val x: Int) {
                fun component1(offset: Int) = x + offset
            }
            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0446", atLeast: true)], includeStdlib: false)

        let conflictingDiagnostics = diagnosticsForPath(ctx.inputPath(), in: ctx).filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0446"
        }
        #expect(
            conflictingDiagnostics.count == 1,
            "Expected a conflict for the user-declared component1(), got: \(diagnosticsForPath(ctx.inputPath(), in: ctx).map { "\($0.code): \($0.message)" })"
        )
        let conflict = try #require(conflictingDiagnostics.first)
        #expect(
            conflict.message.contains("component1()"),
            "Expected the diagnostic to identify component1(), got: \(conflict.message)"
        )

        let overloadErrors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(
            overloadErrors.isEmpty,
            "A parameterized component1 overload should coexist with the generated component: \(overloadErrors.map { "\($0.code): \($0.message)" })"
        )

        let sema = try #require(ctx.sema)
        let generatedComponent = sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("Q"),
            ctx.interner.intern("component1"),
        ]).first { id in
            sema.symbols.symbol(id)?.flags.contains(.synthetic) == true
        }
        #expect(generatedComponent != nil, "Expected the generated component1() to remain alongside the overload")
    }

    @Test
    func testForLoopDestructuringArrayListPairsFromBundledStdlib() throws {
        let source = """
        val alist = arrayListOf(1 to 2, 2 to 3, 3 to 4)

        fun box(): String {
            var result = 0
            for ([i: Int, z: Int] in alist) {
                result += i + z
            }
            return if (result == 15) "OK" else "fail: $result"
        }

        fun withIndexProbe() {
            val arrayList = ArrayList<Int>()
            for ((index, value) in arrayList.withIndex()) {
                println("$index:$value")
            }
        }
        """

        let ctx = try semaContext(from: [source], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "ArrayList destructuring with the bundled stdlib should type-check: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }

}

@Suite
struct DataClassUserHashCodeOverrideTests {
    @Test
    func testUserHashCodeSuppressesSyntheticHashCode() throws {
        let source = """
        data class OnlyHash(val a: Int) { override fun hashCode() = a * 7 }
        data class Typed(val a: Int) { override fun hashCode(): Int = 1 }
        open class FinalBase { final override fun hashCode(): Int = 7 }
        data class FinalHash(val a: Int) : FinalBase()
        open class OpenBase { override fun hashCode(): Int = 8 }
        open class OpenMid : OpenBase() { override fun hashCode(): Int = 9 }
        data class OpenHash(val a: Int) : OpenMid()
        fun main() { println(OnlyHash(3).hashCode()); println(Typed(3).hashCode()) }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")

        let sema = try #require(ctx.sema)
        for owner in ["OnlyHash", "Typed"] {
            let fqName = [ctx.interner.intern(owner), ctx.interner.intern("hashCode")]
            let candidates = sema.symbols.lookupAll(fqName: fqName).compactMap { sema.symbols.symbol($0) }
                .filter { $0.kind == .function }
            #expect(candidates.count == 1, "\(owner): expected only the user hashCode, got \(candidates.count)")
            #expect(candidates.first?.flags.contains(.synthetic) == false)
            #expect(candidates.first?.flags.contains(.overrideMember) == true)
        }

        for (owner, expectedCount) in [("FinalHash", 0), ("OpenHash", 1)] {
            let fqName = [ctx.interner.intern(owner), ctx.interner.intern("hashCode")]
            let synthetic = sema.symbols.lookupAll(fqName: fqName).compactMap { sema.symbols.symbol($0) }
                .filter { $0.kind == .function && $0.flags.contains(.synthetic) }
            #expect(synthetic.count == expectedCount, "\(owner): inherited hashCode finality")
        }
    }

    @Test
    func testDataClassWithoutUserHashCodeKeepsSyntheticHashCode() throws {
        let source = "data class Plain(val a: Int)\nfun main() { println(Plain(1).hashCode()) }"
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ownerName = ctx.interner.intern("Plain")
        let owner = try #require(sema.symbols.lookup(fqName: [ownerName]))
        let signatures: [(String, TypeID, [TypeID])] = [
            ("hashCode", sema.types.intType, []),
            ("toString", sema.types.stringType, []),
            ("equals", sema.types.booleanType, [sema.types.nullableAnyType]),
        ]
        for (name, returnType, parameterTypes) in signatures {
            let fqName = [ownerName, ctx.interner.intern(name)]
            let synthetic = sema.symbols.lookupAll(fqName: fqName).compactMap { sema.symbols.symbol($0) }
                .filter { $0.kind == .function && $0.flags.contains(.synthetic) }
            #expect(synthetic.count == 1)
            let member = try #require(synthetic.first)
            let signature = try #require(sema.symbols.functionSignature(for: member.id))
            #expect(sema.symbols.parentSymbol(for: member.id) == owner)
            #expect(signature.returnType == returnType)
            #expect(signature.parameterTypes == parameterTypes)
            #expect(signature.valueParameterSymbols.count == parameterTypes.count)
            #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: parameterTypes.count))
            #expect(signature.valueParameterIsVararg == Array(repeating: false, count: parameterTypes.count))
            #expect(signature.typeParameterSymbols.isEmpty)
            #expect(signature.classTypeParameterCount == 0)
            if name == "equals" {
                let other = try #require(signature.valueParameterSymbols.first)
                let parameter = try #require(sema.symbols.symbol(other))
                #expect(parameter.name == ctx.interner.intern("other"))
                #expect(parameter.kind == .valueParameter)
                #expect(parameter.visibility == .private)
                #expect(parameter.fqName == fqName + [parameter.name])
            }
        }
    }
}
#endif
