@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrimitiveConversionExplicitTypeArgumentTests {
    private func sourceFiles(_ withSource: Bool) -> [String] {
        withSource ? [
            "kotlin/internal/Annotations.kt",
            "native/UIntConversions.kt",
            "native/SignedIntegerConversions.kt",
            "native/IntUnsignedConversions.kt",
            "native/UnsignedConversions.kt",
            "native/SignedFloatingConversions.kt",
            "native/SmallSignedConversions.kt",
        ] : []
    }

    @Test(arguments: [false, true])
    func nonGenericConversionsRejectExplicitTypeArguments(withSource: Bool) throws {
        let ctx = try semaContext(from: """
        fun a(x: UInt): Int = x.toInt<String>()
        fun b(x: Long?): Byte? = x?.toByte<Int>()
        fun c(x: Int): UInt = x.toUInt<String>()
        fun d(x: ULong?): Long? = x?.toLong<Int>()
        fun e(x: Long): Float = x.toFloat<String>()
        fun f(x: UInt?): Double? = x?.toDouble<Int>()
        fun g(x: Short): UByte = x.toUByte<String>()
        fun h(x: Byte?): UShort? = x?.toUShort<Int>()
        """, expecting: [.error(count: 8)], bundledStdlibFiles: sourceFiles(withSource))
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var observed = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case .memberCall, .safeMemberCall:
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
                #expect(sema.bindings.callBinding(for: id) == nil)
                observed += 1
            default: continue
            }
        }
        #expect(observed == 8)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.allSatisfy {
            $0.primaryRange.map { ctx.sourceManager.origin(of: $0.start.file) == .user } ?? false
        })
    }

    @Test(arguments: [false, true])
    func explicitGenericLexicalConversionsUseOrdinaryBinding(withSource: Bool) throws {
        let ctx = try semaContext(from: """
        fun a(x: UInt): String {
            fun <T> UInt.toInt(): String = "uint"
            return x.toInt<String>()
        }
        fun b(x: Long?): String? {
            fun <T> Long.toByte(): String = "long"
            return x?.toByte<String>()
        }
        fun c(x: Int): String {
            fun <T> Int.toUInt(): String = "int"
            return x.toUInt<String>()
        }
        fun d(x: ULong?): String? {
            fun <T> ULong.toLong(): String = "ulong"
            return x?.toLong<String>()
        }
        fun sameA(x: UInt): Int {
            fun <T> UInt.toInt(): Int = 991
            return x.toInt<String>()
        }
        fun sameB(x: Long?): Byte? {
            fun <T> Long.toByte(): Byte = 99
            return x?.toByte<String>()
        }
        fun sameC(x: Int): UInt {
            fun <T> Int.toUInt(): UInt = 991u
            return x.toUInt<String>()
        }
        fun sameD(x: ULong?): Long? {
            fun <T> ULong.toLong(): Long = 991L
            return x?.toLong<String>()
        }
        """, bundledStdlibFiles: sourceFiles(withSource))
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var observed = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case .memberCall, .safeMemberCall:
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.flags.contains(.localFunction))
                #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                observed += 1
            default: continue
            }
        }
        #expect(observed == 8)
    }

    @Test(arguments: [false, true])
    func ordinaryPrimitiveConversionsRemainAvailable(withSource: Bool) throws {
        _ = try semaContext(from: """
        fun a(x: UInt): Int = x.toInt()
        fun b(x: Long?): Byte? = x?.toByte()
        fun c(x: Int): UInt = x.toUInt()
        fun d(x: ULong?): Long? = x?.toLong()
        fun e(x: Long): Float = x.toFloat()
        fun f(x: UInt?): Double? = x?.toDouble()
        fun g(x: Short): UByte = x.toUByte()
        fun h(x: Byte?): UShort? = x?.toUShort()
        """, bundledStdlibFiles: sourceFiles(withSource))
    }
}
