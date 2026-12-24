#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func signingUsesEnvironmentReferencesAndSuppressesChildOutput() throws {
        let keystore = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: keystore) }
        try Data().write(to: keystore)
        let password = "test-environment-value"
        let options = CompilerOptions(
            moduleName: "test", inputs: [], outputPath: "test.apk", emit: .apk, target: .hostDefault(),
            android: AndroidOptions(keystorePath: keystore.path, storePassword: password)
        )
        let signing = try AndroidPackaging.signingInvocation(options: options, phaseTimer: nil)
        #expect(!signing.arguments.joined().contains(password))
        #expect(signing.arguments.contains("env:KSWIFTK_APKSIGN_STORE_PASSWORD"))
        #expect(signing.environment["KSWIFTK_APKSIGN_STORE_PASSWORD"] == password)
        #expect(signing.environment["KSWIFTK_APKSIGN_KEY_PASSWORD"] == password)

        do {
            try AndroidBuildTool.run(
                tool: "fixture", executable: "/bin/sh",
                arguments: [
                    "-c",
                    "test \"$KSWIFTK_APKSIGN_STORE_PASSWORD\" = test-environment-value || exit 2; "
                        + "printf '%s' \"$KSWIFTK_APKSIGN_STORE_PASSWORD\" >&2; exit 1",
                ],
                signingEnvironment: signing.environment, phaseTimer: nil, subPhaseName: "SigningTest"
            )
            Issue.record("expected the fixture command to fail")
        } catch {
            #expect(String(describing: error).contains("exit 1"))
            #expect(!String(describing: error).contains(password))
        }
    }
}

extension JVMBackendTests {
}
#endif
