@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CoroutineStartRuntimeLoweringTests {
    @Test(arguments: [
        (nil as String?, "", ""),
        ("DEFAULT", "", ""),
        ("LAZY", "_lazy", "_lazy"),
        ("ATOMIC", "", "_atomic"),
        ("UNDISPATCHED", "_undispatched", "_undispatched"),
    ])
    func syntheticBuildersEmitBothABIs(
        entry: String?, launchSuffix: String, asyncSuffix: String
    ) throws {
        let start = entry.map { "CoroutineStart.\($0)" } ?? "start"
        let ctx = try loweringContext(from: """
        import kotlinx.coroutines.*

        fun consume(value: Int) {}

        fun build(start: CoroutineStart, captured: Int) {
            launch(start = \(start)) { consume(1) }
            launch(start = \(start)) { consume(captured) }
            async(start = \(start)) { 2 }
            async(start = \(start)) { captured }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let asyncFQName = ["kotlinx", "coroutines", "async"].map(ctx.interner.intern)
        let owners = sema.symbols.lookupAll(fqName: asyncFQName).filter {
            sema.symbols.symbol($0)?.kind == .function
        }
        #expect(owners.count == 2)
        let signatures = owners.compactMap { sema.symbols.functionSignature(for: $0) }
        #expect(signatures.map { $0.parameterTypes.count }.sorted() == [1, 2])
        #expect(signatures.allSatisfy { $0.receiverType == nil })
        #expect(owners.allSatisfy { sema.symbols.symbol($0)?.flags.contains(.synthetic) == true })
        let module = try #require(ctx.kir)
        let function = try findKIRFunction(named: "build", in: module, interner: ctx.interner)
        let selected = extractCallees(from: function.body, interner: ctx.interner).filter {
            $0.hasPrefix("kk_kxmini_launch") || $0.hasPrefix("kk_kxmini_async")
        }
        let launch = "kk_kxmini_launch\(launchSuffix)"
        let async = "kk_kxmini_async\(asyncSuffix)"
        #expect(selected == [launch, "\(launch)_with_cont", async, "\(async)_with_cont"])
    }
}
