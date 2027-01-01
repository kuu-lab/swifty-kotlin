@testable import KSwiftKCLI
import Testing

#if canImport(Testing)
@testable import CompilerCore

// Extend the existing serialized suite; CLIParser consults process-global
// stdlib defaults in its normal option construction.
extension CLIParserTests {
    @Test
    func reportsFirstAndroidFlagInSortedOrderWithinEachCategory() {
        #expect(throws: CLIParseError.androidPackagingRequiresAPK("--android-assets requires --emit apk")) {
            try CLIParser.parse(args: ["--emit", "dex", "--manifest=file", "--android-assets", "dir", "hello.kt"])
        }
        #expect(throws: CLIParseError.androidOptionsRequireDEXOrAPK("--android-min-api requires --emit dex or apk")) {
            try CLIParser.parse(args: ["--android-sdk", "sdk", "--android-min-api=21", "hello.kt"])
        }
    }

    @Test
    func androidInlineAndSplitValuesProduceSameOptions() throws {
        let pairs: [(String, String)] = [
            ("--android-sdk", "/sdk=tenant"),
            ("--android-build-tools", ""),
            ("--android-compile-sdk", "36"),
            ("--android-min-api", "24"),
            ("--manifest", "--literal=manifest"),
            ("--android-res", "res"),
            ("--android-assets", "資産=assets"),
            ("--android-keystore", "keys=release.jks"),
            ("--android-key-alias", "release"),
            ("--android-store-pass", "env:TEST_STORE"),
            ("--android-key-pass", "env:TEST_KEY"),
        ]
        let prefix = ["--emit", "apk", "hello.kt"]
        let environment = ["TEST_STORE": "dummy-store", "TEST_KEY": "dummy-key"]
        let split = try CLIParser.parse(args: prefix + pairs.flatMap { [$0.0, $0.1] },
                                        environment: environment)
        let inline = try CLIParser.parse(args: prefix + pairs.map { "\($0.0)=\($0.1)" },
                                         environment: environment)
        let expected = AndroidOptions(
            sdkPath: "/sdk=tenant", buildToolsVersion: "", compileSdk: "36", minAPI: 24,
            manifestPath: "--literal=manifest", resourcePath: "res", assetPath: "資産=assets",
            keystorePath: "keys=release.jks", keyAlias: "release",
            storePassword: "dummy-store", keyPassword: "dummy-key"
        )
        #expect(split.android == expected)
        #expect(inline.android == expected)
        #expect(split.inputs == ["hello.kt"])
        #expect(inline.inputs == ["hello.kt"])

        let repeated = try CLIParser.parse(args: [
            "--android-sdk=first", "--android-sdk", "second", "--android-sdk=",
            "--emit", "dex", "hello.kt",
        ])
        #expect(repeated.android.sdkPath == "")
        #expect(repeated.inputs == ["hello.kt"])
    }

    @Test
    func androidInlineAndSplitValuesPreserveExactErrors() {
        for value in ["", "0", "-1", "not-a-number"] {
            #expect(throws: CLIParseError.missingValue("--android-min-api requires a positive API level")) {
                try CLIParser.parse(args: ["--emit", "dex", "--android-min-api=\(value)", "hello.kt"])
            }
            #expect(throws: CLIParseError.missingValue("--android-min-api requires a positive API level")) {
                try CLIParser.parse(args: ["--emit", "dex", "--android-min-api", value, "hello.kt"])
            }
        }
        for flag in ["--android-store-pass", "--android-key-pass"] {
            let expected = CLIParseError.missingValue("\(flag) requires env:<name> for a set environment variable")
            for value in ["", "not-env", "env:", "env:MISSING"] {
                #expect(throws: expected) {
                    try CLIParser.parse(args: ["--emit", "apk", "\(flag)=\(value)", "hello.kt"], environment: [:])
                }
                #expect(throws: expected) {
                    try CLIParser.parse(args: ["--emit", "apk", flag, value, "hello.kt"], environment: [:])
                }
            }
        }
        #expect(throws: CLIParseError.missingValue("--android-sdk")) {
            try CLIParser.parse(args: ["--emit", "dex", "--android-sdk"])
        }
        #expect(throws: CLIParseError.unknownOption("--maven-cache=cache")) {
            try CLIParser.parse(args: ["--emit", "dex", "--maven-cache=cache", "hello.kt"])
        }
        #expect(throws: CLIParseError.androidOptionsRequireDEXOrAPK("--android-sdk requires --emit dex or apk")) {
            try CLIParser.parse(args: ["--android-sdk=", "hello.kt"])
        }
        #expect(throws: CLIParseError.androidPackagingRequiresAPK("--manifest requires --emit apk")) {
            try CLIParser.parse(args: ["--emit", "dex", "--manifest=", "hello.kt"])
        }
    }
}
#endif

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
