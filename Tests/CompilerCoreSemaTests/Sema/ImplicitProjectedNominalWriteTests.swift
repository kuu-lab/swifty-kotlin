@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitProjectedNominalWriteTests {
    private static let negative = """
        interface Read<out E>
        class Sink<T> {
            fun put(source: Read<T>): Boolean = false
        }
        fun Sink<out Int>.badOut(b: Read<Int>): Boolean = put(b)
        fun Sink<*>.badStar(b: Read<Int>): Boolean = put(b)
        fun badDirect(s: Sink<out Int>, b: Read<Int>): Boolean = s.put(b)
        fun Sink<out Int>.badNamed(b: Read<Int>): Boolean = put(source = b)
        """

    private static let positive = """
        interface Read<out E>
        interface ValueRead<out T> { fun contains(value: @UnsafeVariance T): Boolean }
        class Sink<T> {
            fun put(source: Read<T>): Boolean = false
        }
        fun Sink<*>.put(source: Read<Int>): Boolean = true
        fun Sink<out Int>.extensionOut(b: Read<Int>): Boolean = put(b)
        fun Sink<*>.extensionStar(b: Read<Int>): Boolean = put(b)
        fun extensionDirect(s: Sink<out Int>, b: Read<Int>): Boolean = s.put(b)
        fun Sink<out Int>.extensionNamed(b: Read<Int>): Boolean = put(source = b)
        fun Sink<out Int>.memberBottom(b: Read<Nothing>): Boolean = put(b)
        fun Sink<Int>.memberNormal(b: Read<Int>): Boolean = put(b)
        fun Sink<in Int>.memberIn(b: Read<Int>): Boolean = put(b)
        fun ValueRead<out Int>.allowedUnsafe(v: Int): Boolean = contains(v)
        fun ValueRead<*>.allowedUnsafeStar(v: Int): Boolean = contains(v)
        """

    @Test
    func implicitAndExplicitWritesThroughProjectedMembersRejectNonBottom() throws {
        let ctx = try semaContext(from: Self.negative, expecting: [.error(count: 4)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-VAR-OUT" })
    }

    @Test
    func applicableExtensionsAndMembersRetainOrdinaryTowerPrecedence() throws {
        let ctx = try kirContext(from: Self.positive, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var checked = Set<String>()
        let expected: [String: String] = [
            "extensionOut": "put",
            "extensionStar": "put",
            "extensionDirect": "put",
            "extensionNamed": "put",
            "memberBottom": "Sink.put",
            "memberNormal": "Sink.put",
            "memberIn": "Sink.put",
            "allowedUnsafe": "ValueRead.contains",
            "allowedUnsafeStar": "ValueRead.contains",
        ]
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let callee = sema.symbols.symbol(binding.chosenCallee),
                  let last = callee.fqName.last,
                  ["put", "contains"].contains(ctx.interner.resolve(last))
            else { continue }
            let prefix = String(decoding: Self.positive.utf8.prefix(range.start.offset), as: UTF8.self)
            let line = prefix.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            guard let function = expected.keys.first(where: { line.contains(".\($0)(") || line.contains("fun \($0)(") }),
                  let expectedOwner = expected[function]
            else {
                Issue.record("Unexpected source call at offset \(range.start.offset): \(line)")
                continue
            }
            #expect(callee.fqName.map(ctx.interner.resolve).joined(separator: ".") == expectedOwner,
                    "\(function)")
            checked.insert(function)
        }
        #expect(checked == Set(expected.keys))
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
}
