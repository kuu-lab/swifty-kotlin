@testable import KSwiftKCLI
import Testing

extension CLIParserTests {
    @Test
    func signingCredentialReferencesRequireTheInvokingProcessEnvironment() {
        #expect(CLIParser.requestsAndroidSigningPassword(["--android-store-pass", "env:STORE"]))
        #expect(CLIParser.requestsAndroidSigningPassword(["--android-key-pass=env:KEY"]))
        #expect(!CLIParser.requestsAndroidSigningPassword(["--android-key-alias", "release"]))
    }

    @Test
    func rejectsUnresolvedOrInlineSigningPassword() {
        let option = "--android-store-pass"
        let expected = CLIParseError.missingValue("\(option) requires env:<name> for a set environment variable")
        for value in ["inline-test-value", "env:", "env:MISSING_SETTING"] {
            #expect(throws: expected) {
                try CLIParser.parse(args: ["--emit", "apk", "\(option)=\(value)", "main.kt"], environment: [:])
            }
        }
    }
}
