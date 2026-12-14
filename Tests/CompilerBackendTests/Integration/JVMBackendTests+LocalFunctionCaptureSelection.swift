#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [0, 2, 80])
    func localFunctionCapturePlanPreservesLookupOrder(receiverCount: Int) {
        typealias Plan = LeanJVMLocalFunctionCapturePlan
        let tokens: [Plan.Source?] = [
            nil, .reifiedMutableKind, .reifiedNullable, .reifiedNullable,
            .reifiedClass, .reifiedClass, .reifiedClass, .reifiedClass,
        ]
        let receivers = (0..<receiverCount).map(Plan.Source.contextualReceiver)
        for hasLocal in [false, true] {
            for hasSymbol in [false, true] {
                for hasExtension in [false, true] {
                    for (tokenFlags, token) in tokens.enumerated() {
                        let plan = Plan(JVMLocalFunctionCaptureInput(
                            hasLocal: hasLocal,
                            hasLocalSymbol: hasSymbol,
                            receiverCount: UInt64(receiverCount),
                            hasExtensionReceiver: hasExtension,
                            hasReifiedClass: tokenFlags & 4 != 0,
                            hasReifiedNullable: tokenFlags & 2 != 0,
                            hasReifiedMutableKind: tokenFlags & 1 != 0
                        ))
                        if hasLocal {
                            #expect(plan.localLookup == (hasSymbol ? .symbol : .name))
                            #expect(plan.sources == [.cell, .localValue])
                        } else {
                            let extensionSources: [Plan.Source] = hasExtension ? [.extensionReceiver] : []
                            #expect(plan.localLookup == .none)
                            #expect(plan.sources == receivers + extensionSources + [token].compactMap { $0 })
                        }
                    }
                }
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func localFunctionCapturesKeepReceiversAndSharedCell(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11(
                """
                class Base(val offset: Int)

                context(base: Base)
                fun Int.counter(): (Int) -> Int {
                    var total = 0
                    fun add(delta: Int): Int {
                        total += delta
                        return base.offset + this@counter + total
                    }
                    println(add(1))
                    return ::add
                }

                fun main() {
                    val count = with(Base(10)) { 20.counter() }
                    println(count(2))
                    println(count(3))
                }
                """,
                expected: "31\n33\n36\n",
                mode: mode,
                root: root
            )
        }
    }
}
#endif
