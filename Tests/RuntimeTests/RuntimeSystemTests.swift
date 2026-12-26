#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite
struct RuntimeSystemTests {
    @Test
    func testProcessStartNanosIsNotInFutureAndStableAcrossCalls() {
        let first = __kk_system_process_start_nanos()
        let now = __kk_system_nanoTime()
        let second = __kk_system_process_start_nanos()

        #expect(first > 0)
        #expect(first <= now, "processStartNanos should not be later than nanoTime.")
        #expect(first == second, "processStartNanos should remain stable across repeated calls.")
    }
}

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeSystemPropertyLookupTests {
    @Test func propertyLookupPreservesPreviousValueAndMissingState() {
        let name = runtimeMakeUTF8StringRaw("kswiftk.test.property.lookup." + UUID().uuidString)
        let empty = runtimeMakeUTF8StringRaw("")
        let value = runtimeMakeUTF8StringRaw("replacement")
        defer { _ = __kk_system_clearProperty(name) }

        #expect(__kk_system_getProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_setProperty(name, empty) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(name)) == "")
        #expect(runtimeStringFromRaw(__kk_system_setProperty(name, value)) == "")
        #expect(runtimeStringFromRaw(__kk_system_clearProperty(name)) == "replacement")
        #expect(__kk_system_getProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_clearProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_setProperty(name, value) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(name)) == "replacement")
    }

    @Test func builtInAndEnvironmentFallbacksRemainAvailable() {
        let vmName = runtimeMakeUTF8StringRaw("java.vm.name")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(vmName)) == "KSwiftK Native Runtime")
        let path = runtimeMakeUTF8StringRaw("PATH")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(path)) == ProcessInfo.processInfo.environment["PATH"])
    }
}
#endif
