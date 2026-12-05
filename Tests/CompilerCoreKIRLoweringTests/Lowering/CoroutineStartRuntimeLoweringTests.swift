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
        let module = try #require(ctx.kir)
        let function = try findKIRFunction(named: "build", in: module, interner: ctx.interner)
        let selected = extractCallees(from: function.body, interner: ctx.interner).filter {
            $0.hasPrefix("kk_kxmini_launch") || $0.hasPrefix("kk_kxmini_async")
        }
        let launch = "kk_kxmini_launch\(launchSuffix)"
        let async = "kk_kxmini_async\(asyncSuffix)"
        #expect(selected == [launch, "\(launch)_with_cont", async, "\(async)_with_cont"])
    }

    @Test(arguments: ["UNKNOWN", "lazy", "LAZY-extra", "未知"])
    func unrecognizedEntrySpellingUsesDefault(entry: String) {
        let launch = LeanParser.coroutineStartRuntimeSymbols(entry: entry, isAsync: false)
        #expect(launch.zeroArg == "kk_kxmini_launch")
        #expect(launch.withCont == "kk_kxmini_launch_with_cont")

        let async = LeanParser.coroutineStartRuntimeSymbols(entry: entry, isAsync: true)
        #expect(async.zeroArg == "kk_kxmini_async")
        #expect(async.withCont == "kk_kxmini_async_with_cont")
    }
}
