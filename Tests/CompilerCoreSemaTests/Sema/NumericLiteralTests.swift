@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct AppleNestedNumericConversionInferenceTests {
    private func context(_ source: String, library: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test
    func namedOverloadsAndSiblingArgumentsSupplyPrimitiveTypes() throws {
        let ctx = try context("""
        import kotlinx.cinterop.convert
        import kotlin.test.assertEquals
        fun select(bytes: Int, length: ULong) {}
        fun select(text: String, options: ULong) {}
        fun main() {
            select(bytes = 0, length = 2.convert())
            assertEquals(2uL.convert(), 2L)
            val negative: Long = (-1).convert()
            assertEquals(-1L, negative)
        }
        """, library: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func invalidNestedCallsKeepTheirDiagnostics() throws {
        let ctx = try context("""
        import kotlinx.cinterop.convert
        import kotlin.test.assertEquals
        fun select(bytes: Int, length: ULong) {}
        fun select(text: String, options: ULong) {}
        fun main() {
            select(bytes = 0, length = missingConversion())
            assertEquals(2uL.convert<String>(), 2L)
        }
        """, library: true)
        let errors = ctx.errorDiagnostics
        #expect(!errors.isEmpty)
        #expect(errors.contains { $0.message.contains("missingConversion") })

        let bounds = try context("""
        fun <R : Number> Int.number(): R = throw IllegalArgumentException()
        fun <T> same(first: T, second: T) {}
        fun main() { same(0.number(), 0uL) }
        """, library: true)
        let boundErrors = bounds.errorDiagnostics
        #expect(!boundErrors.isEmpty, "An unsigned expectation cannot satisfy the Number bound")

        let ambiguity = try context("""
        import kotlinx.cinterop.convert
        fun select(length: Long) {}
        fun select(length: ULong) {}
        fun main() { select(length = 2.convert()) }
        """, library: true)
        let ambiguityCodes = ambiguity.errorDiagnostics.map(\.code)
        #expect(ambiguityCodes.contains("KSWIFTK-SEMA-0003"), "\(ambiguityCodes)")
    }

    @Test
    func byteArrayEmptinessKeepsItsBooleanType() throws {
        let ctx = try context("""
        fun check(bytes: ByteArray): Boolean = bytes.isNotEmpty()
        fun main() {
            val empty: Boolean = check(byteArrayOf())
            val nonempty: Boolean = check(byteArrayOf(1, 2))
        }
        """, library: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func invalidArrayAllocationCountsAndElementsRemainRejected() throws {
        for call in ["allocArray<ByteVar>(2.5)", "allocArray<String>(3)"] {
            let ctx = try context("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun main() = memScoped { \(call) }
            """, library: true)
            let errors = ctx.errorDiagnostics
            #expect(!errors.isEmpty, "\(call) must remain invalid")
        }
    }

    @Test
    func bytePointersReturnValuesAndGenericPointersKeepVariables() throws {
        let ctx = try context("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun first(pointer: CPointer<ByteVar>): Byte = pointer[0]
        fun second(pointer: CPointer<ByteVar>): Byte = pointer.get(1)
        fun integerVariable(pointer: CPointer<IntVar>): IntVar = pointer[0]
        fun <T : CPointed> variable(pointer: CPointer<T>): T = pointer[0]
        """, library: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let duplicateCodes = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102").map(\.code)
        #expect(duplicateCodes.isEmpty)
    }
}

/// KUU-4167: an unsuffixed integer literal keeps its integer-literal type
/// through minOf/maxOf overload resolution, so it adapts to the wider
/// primitive parameter selected by a sibling argument (`maxOf(1, 2L)` binds
/// `maxOf(Long, Long)` like kotlinc).
@Suite
struct MinMaxOfLiteralWideningTests {
    @Test func primitiveArraySpreadsResolveAsVarargOverloads() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val b: Byte = minOf(4.toByte(), *byteArrayOf(2, -3))
            val s: Short = minOf(4.toShort(), *shortArrayOf(2, -3))
            val i: Int = minOf(4, *intArrayOf(2, -3))
            val l: Long = minOf(4L, *longArrayOf(2L, -3L))
            val f: Float = minOf(4.5f, *floatArrayOf(2.5f, -3.5f))
            val d: Double = minOf(4.5, *doubleArrayOf(2.5, -3.5))
            val mixed: Long = maxOf(4L, 5L, *longArrayOf(6L))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expected: Set<TypeID> = [sema.types.byteType, sema.types.shortType, sema.types.intType,
                                    sema.types.longType, sema.types.floatType, sema.types.doubleType]
        var seen: Set<TypeID> = []
        for type in expected {
            let call = try #require(firstExprID(in: ast) { id, expr in
                guard case let .call(callee, _, args, _) = expr, args.contains(where: \.isSpread),
                      case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == "minOf" && sema.bindings.exprType(for: id) == type
            })
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.parameterTypes == [type, type])
            #expect(signature.valueParameterIsVararg == [false, true])
            seen.insert(type)
        }
        #expect(seen == expected)
    }

    @Test func integerLiteralAdoptsLongParameterOfFixedArityOverload() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println(maxOf(1, 2L))
            println(minOf(1, 2L))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["maxOf", "minOf"] {
            let call = try #require(firstExprID(in: ast) { id, expr in
                guard isUserSourceExpr(id, in: ctx),
                      case let .call(callee, _, args, _) = expr, args.count == 2,
                      case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == name
            }, "Expected \(name)(1, 2L) call")
            #expect(sema.bindings.exprType(for: call) == sema.types.longType)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.typeParameterSymbols.isEmpty)
            #expect(signature.parameterTypes == [sema.types.longType, sema.types.longType])
        }
    }

    @Test func integerLiteralAdoptsLongParameterOfThreeArgOverload() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println(maxOf(1, 2, 3L))
            println(minOf(1, 2L, 3))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["maxOf", "minOf"] {
            let call = try #require(firstExprID(in: ast) { id, expr in
                guard isUserSourceExpr(id, in: ctx),
                      case let .call(callee, _, args, _) = expr, args.count == 3,
                      case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == name
            }, "Expected \(name) 3-arg call")
            #expect(sema.bindings.exprType(for: call) == sema.types.longType)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.typeParameterSymbols.isEmpty)
            #expect(signature.parameterTypes == [
                sema.types.longType, sema.types.longType, sema.types.longType,
            ])
        }
    }

    @Test func integerLiteralAdoptsLongParameterBesideDeclaredLong() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val x = 5L
            println(maxOf(1, x))
            println(minOf(x, 2))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["maxOf", "minOf"] {
            let call = try #require(firstExprID(in: ast) { id, expr in
                guard isUserSourceExpr(id, in: ctx),
                      case let .call(callee, _, args, _) = expr, args.count == 2,
                      case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == name
            }, "Expected \(name) call beside declared Long")
            #expect(sema.bindings.exprType(for: call) == sema.types.longType)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.parameterTypes == [sema.types.longType, sema.types.longType])
        }
    }

    @Test func integerLiteralAdoptsLongParameterWhenLiteralExceedsInt() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println(maxOf(1, 5000000000))
            println(minOf(1, 5000000000))
            println(maxOf(1, 2, 5000000000))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["maxOf", "minOf"] {
            let call = try #require(firstExprID(in: ast) { id, expr in
                guard isUserSourceExpr(id, in: ctx),
                      case let .call(callee, _, args, _) = expr, args.count == 2,
                      case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == name
            }, "Expected \(name)(1, 5000000000) call")
            #expect(sema.bindings.exprType(for: call) == sema.types.longType)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.parameterTypes == [sema.types.longType, sema.types.longType])
        }
        let threeArg = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx),
                  case let .call(callee, _, args, _) = expr, args.count == 3,
                  case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
            return ctx.interner.resolve(identifier) == "maxOf"
        }, "Expected maxOf(1, 2, 5000000000) call")
        let chosen = try #require(sema.bindings.callBinding(for: threeArg)?.chosenCallee)
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(signature.parameterTypes == [
            sema.types.longType, sema.types.longType, sema.types.longType,
        ])
    }

    @Test func declaredIntegerMismatchStillRejected() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val i = 1
            val b: Byte = 1
            val s: Short = 2
            println(maxOf(i, 2L))
            println(maxOf(b, s))
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func mixedFloatingPointLiteralStillRejected() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println(maxOf(1, 2.0))
            println(maxOf(1.0, 2))
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    /// kotlinc accepts mixed signed/unsigned literal calls like
    /// `maxOf(1, 2u)` but emits code that crashes with ClassCastException at
    /// runtime; kswiftc keeps rejecting them.
    @Test func mixedUnsignedLiteralStillRejected() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println(maxOf(1, 2u))
            println(maxOf(1u, 2))
            println(maxOf(1, 2uL))
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct NumberNameResolutionTests {
    @Test(arguments: [
        "import kotlinx.coroutines.CancellationException\nimport kotlinx.coroutines.TimeoutCancellationException",
        "import kotlinx.coroutines.*",
    ])
    func importedAliasesOverrideSyntheticRootTypes(importDecl: String) throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: ["""
        \(importDecl)
        fun asCancellation(timeout: TimeoutCancellationException): CancellationException = timeout
        """],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let canonical = try #require(ctx.symbol("kotlin.coroutines.cancellation.CancellationException"))
        let function = try #require(ctx.symbol("asCancellation"))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: canonical))))
    }

    @Test(arguments: ["", "package counters"])
    func operatorsReturnTheirOwnNumber(packageDecl: String) throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: ["""
        \(packageDecl)
        class Number(val n: Int) {
            operator fun plus(x: Int): Number = Number(n + x)
            operator fun inc(): Number = Number(n + 1)
        }
        fun main() {
            var n = Number(10)
            n += 5
            n++
            println(n.n)
        }
        """],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ownerPath = packageDecl.isEmpty ? ["Number"] : ["counters", "Number"]
        let owner = try #require(sema.symbols.lookup(fqName: ownerPath.map(ctx.interner.intern)))
        for name in ["plus", "inc"] {
            let method = try #require(sema.symbols.lookup(fqName: (ownerPath + [name]).map(ctx.interner.intern)))
            let signature = try #require(sema.symbols.functionSignature(for: method))
            #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: owner))))
        }
    }

    @Test(arguments: ["import models.Number", "import models.*", "import models.Number as Count"])
    func importedNumberResolvesInSignaturesAndExpressions(importDecl: String) throws {
        TestStdlibCache.shared.prepare()
        let name = importDecl.hasSuffix("Count") ? "Count" : "Number"
        let ctx = try semaContext(
            from: [
            "package models; class Number(val n: Int)",
            """
            package use
            \(importDecl)
            fun make(): \(name) = \(name)(10)
            fun copy(value: \(name)?): \(name)? {
                val result: \(name)? = value
                return result
            }
            fun qualified(): models.Number = models.Number(20)
            fun <Number> identity(value: Number): Number = value
            fun narrowed(value: Any): Int {
                if (value is \(name)) return value.n
                return 0
            }
            """,
        ],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("models.Number"))
        for function in ["make", "qualified", "copy"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["use", function].map(ctx.interner.intern)))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            let expected = sema.types.make(.classType(ClassType(
                classSymbol: owner,
                nullability: function == "copy" ? .nullable : .nonNull
            )))
            #expect(signature.returnType == expected)
        }
    }

    @Test
    func defaultNumberRemainsKotlinNumberOutsideTheRootPackage() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: [
            "class Number(val n: Int)",
            """
            package numeric
            fun defaultNumber(value: Number?): Number? = value
            fun qualifiedNumber(value: kotlin.Number): kotlin.Number = value
            fun <T : Number> bounded(value: T): T = value
            fun narrowed(value: Any): Int {
                if (value is Number) return value.toInt()
                return 0
            }
            fun whenNumber(value: Any): Int = when (value) {
                is Number -> value.toInt()
                else -> 0
            }
            fun main() { println(qualifiedNumber(10).toInt()) }
            """,
        ],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.types.numberClassSymbol)
        for function in ["defaultNumber", "qualifiedNumber"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["numeric", function].map(ctx.interner.intern)))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(signature.returnType == sema.types.make(.classType(ClassType(
                classSymbol: owner,
                nullability: function == "defaultNumber" ? .nullable : .nonNull
            ))))
        }
    }

    /// KUU-4304: a root-package `Number` must not hijack `Number` supertype
    /// resolution inside named packages (bundled `java.math.BigDecimal` /
    /// `BigInteger` rely on this). Files in the root package keep the user
    /// class as their same-package supertype; named packages resolve the
    /// default-import `kotlin.Number` first and only fall back to the root
    /// declaration when no imported candidate matches.
    @Test
    func rootPackageNumberDoesNotShadowKotlinNumberSupertype() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: [
            """
            open class Number(val n: Int)
            class RootSub : Number(1)
            """,
            """
            package numeric
            abstract class NamedSub : Number()
            """,
        ],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let rootNumber = try #require(ctx.symbol("Number"))
        let kotlinNumber = try #require(sema.types.numberClassSymbol)
        let rootSub = try #require(ctx.symbol("RootSub"))
        let namedSub = try #require(ctx.symbol("numeric.NamedSub"))
        #expect(sema.symbols.directSupertypes(for: rootSub).contains(rootNumber))
        #expect(!sema.symbols.directSupertypes(for: rootSub).contains(kotlinNumber))
        #expect(sema.symbols.directSupertypes(for: namedSub).contains(kotlinNumber))
        #expect(!sema.symbols.directSupertypes(for: namedSub).contains(rootNumber))
    }
}

@Suite
struct BranchLongLiteralJoinTests {
    @Test(arguments: [false, true])
    func literalsJoinLongBranches(useCache: Bool) throws {
        let source = """
            fun f(endIndex: Long): Long = endIndex
            fun g(x: Long): Long {
                val e = when (x) { -1L -> 5L; 0L -> 101; else -> x - 1 }
                return f(endIndex = e)
            }
            fun h(x: Long): Long {
                val e = if (x > 0) x else 102
                return f(e)
            }
            fun reversed(x: Long): Long {
                val e = if (x > 0) -103 else x
                return f(e)
            }
            fun blocks(x: Long): Long {
                val e = when { x > 0 -> { val unused = 1; +104 }; else -> x }
                return f(e)
            }
            fun nested(x: Long, flag: Boolean): Long {
                val e = if (flag) { if (flag) 105 else 106 } else x
                return f(e)
            }
            fun nullable(x: Long?, flag: Boolean): Long? {
                val e = if (flag) x else 107
                return e
            }
            """
        let ctx = try semaContext(from: source, frontendFlags: useCache ? ["sema-cache"] : [], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for value in 101 ... 107 {
            let literal = try #require(firstExprID(in: ast) { _, expr in
                if case let .intLiteral(actual, _) = expr { return actual == Int64(value) }
                return false
            })
            #expect(sema.bindings.exprType(for: literal) == sema.types.longType)
        }
    }

    @Test(arguments: [
        "val e = if (flag) x else i",
        "val e = when (x) { 0L -> i; else -> x }",
        "val e = when { flag -> i; else -> x }",
        "val e = if (flag) x else i + 1",
    ])
    func intExpressionsAreNotWidened(declaration: String) throws {
        let source = """
            fun f(value: Long): Long = value
            fun bad(x: Long, i: Int, flag: Boolean): Long {
                \(declaration)
                return f(e)
            }
            """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
    }
}

extension BranchLongLiteralJoinTests {

    @Test(arguments: ["other", "\"end\""])
    func ineligibleBranchPreservesEarlierLiteral(ineligible: String) throws {
        let ctx = try semaContext(from: """
            fun joined(flag: Boolean, selector: Int, wide: Long, other: Int): Any {
                val result = when (selector) {
                    0 -> wide
                    1 -> { if (flag) 201 else 202 }
                    else -> \(ineligible)
                }
                return result
            }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for value in [201, 202] {
            let literal = try #require(firstExprID(in: ast) { _, expr in
                if case let .intLiteral(actual, _) = expr { return actual == Int64(value) }
                return false
            })
            #expect(sema.bindings.exprType(for: literal) == sema.types.intType)
        }
    }
}
