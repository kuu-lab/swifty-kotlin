#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension ExpectActualCompatibilityTests {
    @Test
    func leanAbstractMemberFlagsQueryIsLazyAndUsesFullWidth() {
        for flags in 0..<16 {
            var trace: [[Int]] = []
            LeanParser.inheritAbstractActualMemberFlags(
                expectIsClass: flags & 1 != 0, actualIsClass: flags & 2 != 0,
                expectIsAbstract: flags & 4 != 0, actualIsAbstract: flags & 8 != 0
            ) { query, expected, actual in
                trace.append([Int(query.rawValue), expected, actual])
                switch query {
                case .expectCount, .expectHasSignature, .expectDeclaration, .actualDeclaration, .signaturesMatch:
                    return 1
                case .actualCount:
                    return 2
                case .expectName:
                    return UInt.max
                case .actualName:
                    return actual == 0 ? UInt.max - 1 : UInt.max
                case .inheritAbstract:
                    return UInt.max
                }
            }
            if flags == 15 {
                #expect(trace == [
                    [0, 0, 0], [1, 0, 0], [2, 0, 0], [3, 0, 0], [4, 0, 0],
                    [5, 0, 0], [5, 0, 1], [6, 0, 1], [7, 0, 1], [8, 0, 1],
                ])
            } else {
                #expect(trace.isEmpty)
            }
        }
    }

    @Test
    func leanAbstractMemberFlagsSelectsBodylessOverload() throws {
        let ctx = makeContextFromSource("""
        package sample
        expect abstract class Platform {
            fun read(value: Int): Int
            fun read(value: String): Int
            fun read(value: Long): Int
            fun read(value: Boolean): Int
        }
        """, includeStdlib: false)
        _ = ctx.sourceManager.addFile(
            path: "__bundled_actual_platform.kt",
            contents: Data("""
            package sample
            actual abstract class Platform {
                actual external fun read(value: Long): Int
                actual fun read(value: String): Int = 1
                @kotlin.internal.KsSymbolName("platform_read_bool")
                actual fun read(value: Boolean): Int
                actual fun read(value: Int): Int
            }
            """.utf8),
            origin: .bundledStdlib
        )
        try runSema(ctx)
        assertExpectedDiagnostics([], in: ctx)
        let sema = try #require(ctx.sema)
        let name = ["sample", "Platform", "read"].map { ctx.interner.intern($0) }
        let overloads = sema.symbols.lookupAll(fqName: name).compactMap { sema.symbols.symbol($0) }
        let abstractMembers = overloads.filter {
            $0.flags.contains(.actualDeclaration) && $0.flags.contains(.abstractType)
        }
        #expect(abstractMembers.count == 1)
        let abstractMember = try #require(abstractMembers.first)
        #expect(sema.symbols.functionSignature(for: abstractMember.id)?.parameterTypes == [sema.types.intType])
    }

    @Test
    func leanAbstractMemberFlagsRejectsMismatchedOverload() throws {
        let ctx = try semaContext(from: [
            """
            package sample
            expect abstract class Platform {
                fun read(value: Int): Int
            }
            """,
            """
            package sample
            actual abstract class Platform {
                actual fun read(value: Int): Int = value
                actual fun read(value: String): Int
            }
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0009", containing: "function 'read' without a body must be abstract")],
           includeStdlib: false)
        let sema = try #require(ctx.sema)
        let name = ["sample", "Platform", "read"].map { ctx.interner.intern($0) }
        let overloads = sema.symbols.lookupAll(fqName: name).compactMap { sema.symbols.symbol($0) }
        let actual = try #require(overloads.first {
            $0.flags.contains(.actualDeclaration)
                && sema.symbols.functionSignature(for: $0.id)?.parameterTypes == [sema.types.stringType]
        })
        #expect(!actual.flags.contains(.abstractType))
    }
}

extension ExpectActualCompatibilityTests {
    @Test
    func leanFunctionSignatureQueryPreservesBindingAndReturnDeferral() {
        for deferReturnType in [false, true] {
            var trace: [[Int]] = []
            let matched = LeanParser.matchExpectActualFunctionSignature(
                expectTypeParameterCount: 2, actualTypeParameterCount: 2,
                deferReturnType: deferReturnType
            ) { stage, index in
                trace.append([Int(stage.rawValue), index])
                return stage != .returnType
            }
            #expect(matched == deferReturnType)
            let common = [[0, 0], [1, 0], [2, 0], [3, 0], [4, 0], [5, 0],
                          [6, 0], [6, 1], [7, 0], [8, 0], [9, 0], [10, 0]]
            #expect(trace == (deferReturnType ? common : common + [[11, 0]]))
        }
    }

    @Test func leanFunctionSignaturePairsOwnerAndCallableTypeParameters() throws {
        let ctx = try semaContext(
            from: [
                """
                expect class Container<A> {
                    fun <T : A> A.choose(item: T): T
                    fun <T : A> shape(block: (Container<T>, Container<in T>, Container<*>, T) -> Container<out T>): Unit
                }
                """,
                """
                actual class Container<B> {
                    actual fun <U : B> B.choose(item: U): U = item
                    actual fun <U : B> shape(block: (Container<U>, Container<in U>, Container<*>, U) -> Container<out U>): Unit {}
                }
                """,
            ],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        for method in ["choose", "shape"] {
            let path = ["Container", method].map { ctx.interner.intern($0) }
            let declarations = sema.symbols.lookupAll(fqName: path).compactMap { sema.symbols.symbol($0) }
            let expected = try #require(declarations.first { $0.flags.contains(.expectDeclaration) })
            let actual = try #require(declarations.first { $0.flags.contains(.actualDeclaration) })
            #expect(sema.symbols.actualSymbol(for: expected.id) == actual.id)
        }
    }

    @Test func leanFunctionSignatureRejectsDifferentSecondaryUpperBound() throws {
        _ = try semaContext(
            from: [
                """
                interface First
                interface ExpectedSecond
                interface ActualSecond
                expect fun <T> choose(item: T): T where T : First, T : ExpectedSecond
                """,
                """
                actual fun <U> choose(item: U): U where U : First, U : ActualSecond = item
                """,
            ],
            expecting: [.error("KSWIFTK-MPP-UNRESOLVED", containing: "none were compatible")],
            includeStdlib: false
        )
    }
}

extension ExpectActualCompatibilityTests {
    @Test
    func inferenceDeferralValidatesPublishedPropertyAndReturnTypes() throws {
        _ = try semaContext(
            from: [
                """
                expect val acceptedProperty: Int
                expect val rejectedProperty: Int
                expect fun acceptedFunction(): Int
                expect fun rejectedFunction(): Int
                """,
                """
                actual val acceptedProperty = 1
                actual val rejectedProperty = "value"
                actual fun acceptedFunction() = 1
                actual fun rejectedFunction() = "value"
                """,
            ],
            expecting: [
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'rejectedProperty'. The actual declaration's inferred type"),
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'rejectedFunction'. The actual declaration's inferred type"),
            ],
            includeStdlib: false
        )
    }

    @Test
    func inferenceDeferralRejectsExplicitTypesAndBlockBodiesDuringMatching() throws {
        _ = try semaContext(
            from: [
                """
                expect val explicitProperty: Int
                expect fun explicitFunction(): Int
                expect fun blockFunction(): Int
                """,
                """
                actual val explicitProperty: Any? = 1
                actual fun explicitFunction(): Any = 1
                actual fun blockFunction() {}
                """,
            ],
            expecting: [
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'explicitProperty'. Found 1 actual candidates"),
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'explicitFunction'. Found 1 actual candidates"),
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'blockFunction'. Found 1 actual candidates"),
            ],
            includeStdlib: false
        )
    }
}

@Suite
struct ExpectActualAbstractCompletenessTests {
    @Test
    func concreteActualMayImplementAnAbstractMemberInheritedByExpectClass() throws {
        let ctx = try semaContext(from: [
            """
            abstract class Token { abstract fun match(): Int }
            expect class RegexToken : Token { constructor() }
            """,
            """
            actual class RegexToken actual constructor() : Token() {
                override fun match() = 3
            }
            """,
        ], includeStdlib: false)

        assertBareExpectActualFixture(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "The expect declaration must defer completeness to its actual: \(errors)")

        let sema = try #require(ctx.sema)
        let regexToken = [ctx.interner.intern("RegexToken")]
        let classes = sema.symbols.lookupAll(fqName: regexToken)
            .compactMap { sema.symbols.symbol($0) }
        let expectClass = try #require(classes.first { $0.flags.contains(.expectDeclaration) })
        let actualClass = try #require(classes.first { $0.flags.contains(.actualDeclaration) })
        #expect(sema.symbols.actualSymbol(for: expectClass.id) == actualClass.id)
    }

    @Test
    func concreteActualStillMustImplementAnInheritedAbstractMember() throws {
        let ctx = try semaContext(from: [
            """
            abstract class Token { abstract fun match(): Int }
            expect class RegexToken : Token { constructor() }
            """,
            """
            actual class RegexToken actual constructor() : Token()
            """,
        ], expecting: [.anySeverity("KSWIFTK-SEMA-ABSTRACT", atLeast: true)], includeStdlib: false)

        assertBareExpectActualFixture(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "Only the concrete actual should report the missing implementation: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-ABSTRACT")
        #expect(errors.first?.message.contains("'match'") == true)
    }

}

@Suite
struct ExpectActualCovariantOverrideReturnTypeTests {
    @Test
    func covariantOverrideOfExpectActualMemberTypeChecks() throws {
        // Regression: Okio 3.16.2's `expect class Buffer` overrides
        // `fun emit(): BufferedSink` with `override fun emit(): Buffer`.
        // Override validation ran before expect/actual linking, so the
        // return-type covariance check could not bridge the two class
        // symbols and reported a false KSWIFTK-SEMA-OVERRIDE-RETURN.
        let ctx = try semaContext(from: [
            """
            package sample.kmp
            expect interface Greeter {
              fun greet(): Greeter
            }
            expect class Impl : Greeter {
              override fun greet(): Impl
            }
            """,
            """
            package sample.kmp
            actual interface Greeter {
              actual fun greet(): Greeter
            }
            actual class Impl : Greeter {
              actual override fun greet(): Impl = this
            }
            """,
        ], includeStdlib: false)
        assertBareExpectActualFixture(ctx)
    }
}

private func assertBareExpectActualFixture(_ ctx: CompilationContext) {
    #expect(ctx.stdlibSemaSnapshot == nil)
    let files = ctx.sourceManager.fileIDs()
    #expect(files.count == ctx.options.inputs.count)
    #expect(files.allSatisfy { ctx.sourceManager.origin(of: $0) == .user })
}

#endif
