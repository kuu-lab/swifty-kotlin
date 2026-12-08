@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct NumberNameResolutionTests {
    @Test(arguments: [false, true], [
        "import kotlinx.coroutines.CancellationException\nimport kotlinx.coroutines.TimeoutCancellationException",
        "import kotlinx.coroutines.*",
    ])
    func importedAliasesOverrideSyntheticRootTypes(useArtifact: Bool, importDecl: String) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: ["""
        \(importDecl)
        fun asCancellation(timeout: TimeoutCancellationException): CancellationException = timeout
        """],
            emit: useArtifact ? .executable : .kirDump,
            allowDefaultStdlibLibrary: useArtifact
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let canonical = try #require(ctx.symbol("kotlin.coroutines.cancellation.CancellationException"))
        let function = try #require(ctx.symbol("asCancellation"))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: canonical))))
    }

    @Test(arguments: [false, true], ["", "package counters"])
    func operatorsReturnTheirOwnNumber(useArtifact: Bool, packageDecl: String) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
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
            emit: useArtifact ? .executable : .kirDump,
            allowDefaultStdlibLibrary: useArtifact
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

    @Test(arguments: [false, true], ["import models.Number", "import models.*", "import models.Number as Count"])
    func importedNumberResolvesInSignaturesAndExpressions(useArtifact: Bool, importDecl: String) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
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
            emit: useArtifact ? .executable : .kirDump,
            allowDefaultStdlibLibrary: useArtifact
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

    @Test(arguments: [false, true])
    func defaultNumberRemainsKotlinNumberOutsideTheRootPackage(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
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
            emit: useArtifact ? .executable : .kirDump,
            allowDefaultStdlibLibrary: useArtifact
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
    @Test(arguments: [false, true])
    func rootPackageNumberDoesNotShadowKotlinNumberSupertype(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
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
            emit: useArtifact ? .executable : .kirDump,
            allowDefaultStdlibLibrary: useArtifact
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
