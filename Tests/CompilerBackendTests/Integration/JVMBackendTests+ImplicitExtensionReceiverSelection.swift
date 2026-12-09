#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func implicitExtensionReceiverMatchesSwiftLookupOrder(memberExtension: Bool) {
        typealias Source = LeanParser.JVMImplicitReceiver
        let sources: [Source] = [.contextual, .outer, .extensionValue, .thisValue]
        for mask in 0..<16 {
            let available = Set(sources.enumerated().compactMap { index, source in
                mask & (1 << index) != 0 ? source : nil
            })
            var expectedLookups: [Source] = []
            func previousLookup(_ source: Source) -> Source? {
                expectedLookups.append(source)
                return available.contains(source) ? source : nil
            }
            let expected = previousLookup(.contextual)
                ?? (memberExtension ? nil : previousLookup(.outer))
                ?? previousLookup(.extensionValue)
                ?? previousLookup(.thisValue)

            var lookups: [Source] = []
            let actual = Source.resolve(memberExtension: memberExtension) { source in
                lookups.append(source)
                return available.contains(source) ? source : nil
            }

            #expect(actual == expected, "Available: \(available)")
            #expect(lookups == expectedLookups, "Available: \(available)")
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitMemberExtensionPrefersTheBoundReceiverOverTheFunctionReceiver(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            class Receiver(val rank: Int)
            class Owner(val base: Int) {
                fun Receiver.mark(): Int = rank * 10 + base
                fun Receiver.nested(): Int = with(Receiver(3)) { mark() }
                fun Receiver.direct(): Int = mark()
                fun run(other: Receiver) {
                    println(other.nested())
                    println(other.direct())
                }
            }
            fun main() { Owner(1).run(Receiver(2)) }
            """, expected: "31\n21\n", mode: mode, root: root)
        }
    }
}
#endif
