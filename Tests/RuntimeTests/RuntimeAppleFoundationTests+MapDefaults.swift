#if os(macOS)
import Foundation
@testable import Runtime
import Testing

extension RuntimeAppleFoundationTests {
    @Test func rejectedMapPreservesExistingDefaultWhileNullRemovesIt() throws {
        var thrown = 0
        let suite = "KSwiftK-\(UUID().uuidString)"
        let defaults = __kk_foundation_defaults_create_suite(runtimeMakeStringRaw(suite), &thrown)
        try #require(thrown == 0)
        defer {
            UserDefaults.standard.removePersistentDomain(forName: suite)
            runtimeForeignResourceDiscardUnattached(defaults)
        }
        let key = runtimeMakeStringRaw("sample")
        _ = __kk_foundation_defaults_set_integer(defaults, 42, key, &thrown)
        try #require(thrown == 0)
        let invalid = registerRuntimeObject(RuntimeMapBox(
            keys: [runtimeMakeStringRaw("nested")], values: [runtimeNullSentinelInt]
        ))
        defer { _ = runtimeReleaseObject(invalid) }
        _ = __kk_foundation_defaults_set_object(defaults, invalid, key, &thrown)
        try #require(thrown != 0)
        _ = runtimeReleaseObject(thrown)
        thrown = 0
        #expect(__kk_foundation_defaults_integer_for_key(defaults, key, &thrown) == 42)
        try #require(thrown == 0)
        _ = __kk_foundation_defaults_set_object(defaults, runtimeNullSentinelInt, key, &thrown)
        try #require(thrown == 0)
        #expect(__kk_foundation_defaults_object_for_key(defaults, key, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
    }
}
#endif
