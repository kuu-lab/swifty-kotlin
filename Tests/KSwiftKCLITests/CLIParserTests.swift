#if canImport(Testing)
import CompilerBackend
@testable import CompilerCore
@testable import KSwiftKCLI
import Testing

// .serialized: parsesStdlibFlags() and
// defaultEmitModesHonorProcessDefaultStdlibLibrary() both mutate the
// process-wide CompilerOptions.defaultStdlibLibraryPath; running this
// suite's tests concurrently races on that global.
@Suite("CLI.Parser", .serialized)
struct CLIParserTests {
    @Test(arguments: [
        "", "../escape", "a/b", "a\\b", ".hidden", "a..b", "a\u{0000}b", "a\nb", "a\u{007F}b",
        "a/\u{0301}b", "a\\\u{0301}b", ".\u{0301}hidden", "a..\u{0301}b",
    ])
    func rejectsUnsafeModuleNames(name: String) {
        #expect(throws: CLIParseError.invalidModuleName) {
            try CLIParser.parse(args: ["--emit", "library", "-m", name, "hello.kt"])
        }
    }

    @Test(arguments: ["Main", "module_1", "my-module", "a.b", "日本語"])
    func acceptsValidModuleNames(name: String) throws {
        #expect(try CLIParser.parse(args: ["--emit", "library", "-m", name, "hello.kt"]).moduleName == name)
    }

    @Test(arguments: ["class", "jar"])
    func parsesM22JVMStdlibBuild(mode: String) throws {
        for args in [["--stdlib-only", "--emit", mode], ["--emit", mode, "--no-stdlib", "--stdlib-only"]] {
            let options = try CLIParser.parse(args: args)
            #expect(options.stdlibOnly)
            #expect(options.inputs.isEmpty)
            #expect(options.emit == (mode == "jar" ? .jvmJar : .jvmClass))
            #expect(options.outputPath == (mode == "jar" ? "./kswiftk-stdlib.jar" : "./classes"))
            #expect(!options.includeStdlib)
        }
    }

    @Test
    func serialCodegenPartitionsRequireCompatibleNativeLibraryOptions() throws {
        let flag = ["-Xfrontend", "codegen-serial-partitions"]
        let library = ["--emit", "library", "hello.kt"]
        let valid = try CLIParser.parse(args: flag + library + ["-Xfrontend", "jobs=4"])
        #expect(NativeLibraryPartitionConfiguration.isEnabled(valid))
        #expect(valid.codegenWorkers == 1)
        #expect(valid.frontendJobs == 4)
        #expect(try NativeLibraryPartitionConfiguration.isEnabled(CLIParser.parse(args: flag + ["--stdlib-only"])))
        #expect(try !NativeLibraryPartitionConfiguration.isEnabled(CLIParser.parse(args: library)))
        let invalid: [([String], String)] = [
            (["hello.kt"], "codegen-serial-partitions requires Native --emit library"),
            (["--emit", "kir", "hello.kt"], "codegen-serial-partitions requires Native --emit library"),
            (["--emit", "jar", "hello.kt"], "codegen-serial-partitions requires Native --emit library"),
            (library + ["--target", "wasm32-unknown-wasi"], "codegen-serial-partitions requires Native --emit library"),
            (library + ["-g"], "codegen-serial-partitions cannot be combined with -g"),
            (library + ["-Xfrontend", "stdlib-bitcode"], "codegen-serial-partitions cannot be combined with stdlib-bitcode"),
            (library + ["-Xfrontend", "codegen-parallel"], "codegen-serial-partitions cannot be combined with codegen-parallel or codegen-jobs"),
            (library + ["-Xfrontend", "codegen-jobs=1"], "codegen-serial-partitions cannot be combined with codegen-parallel or codegen-jobs"),
            (library + ["-Xfrontend", "codegen-partition-instructions=0"], "codegen-serial-partitions requires a positive codegen-partition-instructions budget"),
            (library + ["-Xfrontend", "codegen-partition-instructions=nope"], "codegen-serial-partitions requires a positive codegen-partition-instructions budget")
        ]
        for (args, message) in invalid {
            #expect(throws: CLIParseError.incompatibleNativeCodegenOptions(message)) {
                try CLIParser.parse(args: flag + args)
            }
        }
    }

    @Test
    func parsesStdlibProfile() throws {
        #expect(try CLIParser.parse(args: ["hello.kt"]).stdlibProfile == .full)
        #expect(try CLIParser.parse(args: ["--profile", "full", "hello.kt"]).stdlibProfile == .full)
        #expect(try CLIParser.parse(args: ["--profile", "minimal", "hello.kt"]).stdlibProfile == .minimal)
        #expect(try CLIParser.parse(args: ["--stdlib-only", "--profile", "minimal"]).stdlibProfile == .minimal)
        #expect(throws: CLIParseError.unsupportedStdlibProfile("tiny")) {
            try CLIParser.parse(args: ["--profile", "tiny", "hello.kt"])
        }
        #expect(throws: CLIParseError.missingValue("--profile")) {
            try CLIParser.parse(args: ["--profile"])
        }
        #expect(throws: CLIParseError.incompatibleStdlibOptions("--profile minimal is not supported with --emit class, jar, dex or apk")) {
            try CLIParser.parse(args: ["--profile", "minimal", "--emit", "jar", "hello.kt"])
        }
    }

    @Test(arguments: ["class", "jar"])
    func parsesJVMOutputModes(mode: String) throws {
        let options = try CLIParser.parse(args: ["--emit", mode, "hello.kt"])
        #expect(options.emit == (mode == "class" ? .jvmClass : .jvmJar))
        #expect(options.outputPath == (mode == "class" ? "./classes" : "./main.jar"))
        #expect(!options.includeStdlib)
        #expect(options.stdlibLibraryPath == nil)
        #expect(!CompilerOptions.shouldUseDefaultStdlib(
            allowDefaultStdlibLibrary: true, includeStdlib: true, stdlibOnly: false,
            stdlibLibraryPath: nil, emit: options.emit
        ))
        let explicit = try CLIParser.parse(args: ["-o", "custom", "--emit", mode, "hello.kt"])
        #expect(explicit.outputPath == "custom")
    }

    @Test
    func parsesJvmTargetForClassfiles() throws {
        #expect(try CLIParser.parse(args: ["--emit", "class", "-jvm-target", "21", "hello.kt"]).jvmTarget == .java21)
        #expect(try CLIParser.parse(args: ["--emit", "jar", "-jvm-target=16", "hello.kt"]).jvmTarget == .java16)
        #expect(try CLIParser.parse(args: ["--emit", "class", "hello.kt"]).jvmTarget == .java8)
        #expect(throws: CLIParseError.unsupportedJVMTarget("8")) {
            try CLIParser.parse(args: ["--emit", "class", "-jvm-target", "8", "hello.kt"])
        }
        #expect(throws: CLIParseError.missingValue("-jvm-target")) {
            try CLIParser.parse(args: ["--emit", "class", "-jvm-target"])
        }
        #expect(throws: CLIParseError.incompatibleJVMTargetOptions("-jvm-target requires --emit class, jar, dex or apk")) {
            try CLIParser.parse(args: ["-jvm-target", "21", "hello.kt"])
        }
    }

    @Test(arguments: ["class", "jar"])
    func parsesJavaParametersForClassfiles(mode: String) throws {
        #expect(try CLIParser.parse(args: ["-java-parameters", "--emit", mode, "hello.kt"]).javaParameters)
        #expect(try !CLIParser.parse(args: ["--emit", mode, "hello.kt"]).javaParameters)
    }

    @Test(arguments: ["executable", "dex", "apk"])
    func rejectsJavaParametersForOtherOutputs(mode: String) {
        #expect(throws: CLIParseError.javaParametersRequireClassOrJar) {
            try CLIParser.parse(args: ["--emit", mode, "-java-parameters", "hello.kt"])
        }
    }

    @Test(arguments: ["--classpath", "-classpath", "-cp"])
    func parsesJVMClasspath(flag: String) throws {
        let options = try CLIParser.parse(args: ["--emit", "jar", flag, "a.jar::classes", flag, "b.jar", "hello.kt"])
        #expect(options.jvmClasspath == ["a.jar", ".", "classes", "b.jar"])
        #expect(throws: CLIParseError.missingValue(flag)) { try CLIParser.parse(args: [flag]) }
        #expect(throws: CLIParseError.incompatibleStdlibOptions("--classpath requires --emit class, jar, dex or apk")) { try CLIParser.parse(args: [flag, "a.jar", "hello.kt"]) }
    }

    @Test(arguments: ["dex", "apk"])
    func parsesAndroidEmitModes(mode: String) throws {
        let options = try CLIParser.parse(args: ["--emit", mode, "hello.kt"])
        #expect(options.emit == (mode == "dex" ? .dex : .apk))
        #expect(options.emit.isJVM)
        #expect(options.outputPath == (mode == "dex" ? "./classes.dex.jar" : "./app.apk"))
        #expect(!options.includeStdlib)
        let explicit = try CLIParser.parse(args: ["-o", "custom.out", "--emit", mode, "hello.kt"])
        #expect(explicit.outputPath == "custom.out")
    }

    @Test
    func parsesAndroidOptions() throws {
        let options = try CLIParser.parse(args: [
            "--emit", "apk", "hello.kt",
            "--android-sdk", "/opt/android-sdk",
            "--android-build-tools=36.0.0",
            "--android-compile-sdk", "36",
            "--android-min-api", "24",
            "--manifest", "app/src/main/AndroidManifest.xml",
            "--android-res", "app/src/main/res",
            "--android-assets", "app/src/main/assets",
            "--android-keystore", "release.jks",
            "--android-key-alias", "release",
            "--android-store-pass", "env:TEST_STORE_PASSWORD",
            "--android-key-pass=env:TEST_KEY_PASSWORD",
        ], environment: ["TEST_STORE_PASSWORD": "store-value", "TEST_KEY_PASSWORD": "key-value"])
        #expect(options.android.sdkPath == "/opt/android-sdk")
        #expect(options.android.buildToolsVersion == "36.0.0")
        #expect(options.android.compileSdk == "36")
        #expect(options.android.minAPI == 24)
        #expect(options.android.manifestPath == "app/src/main/AndroidManifest.xml")
        #expect(options.android.resourcePath == "app/src/main/res")
        #expect(options.android.assetPath == "app/src/main/assets")
        #expect(options.android.keystorePath == "release.jks")
        #expect(options.android.keyAlias == "release")
        #expect(options.android.storePassword == "store-value")
        #expect(options.android.keyPassword == "key-value")
        #expect(throws: CLIParseError.missingValue("--android-min-api requires a positive API level")) {
            try CLIParser.parse(args: ["--emit", "dex", "--android-min-api", "abc", "hello.kt"])
        }
        #expect(throws: CLIParseError.missingValue("--android-sdk")) {
            try CLIParser.parse(args: ["--emit", "dex", "--android-sdk"])
        }
    }

    @Test
    func validatesAndroidOptionsAgainstEmitMode() throws {
        #expect(throws: CLIParseError.androidOptionsRequireDEXOrAPK("--android-sdk requires --emit dex or apk")) {
            try CLIParser.parse(args: ["--emit", "jar", "--android-sdk", "/opt/sdk", "hello.kt"])
        }
        #expect(throws: CLIParseError.androidOptionsRequireDEXOrAPK("--android-min-api requires --emit dex or apk")) {
            try CLIParser.parse(args: ["hello.kt", "--android-min-api=21"])
        }
        // SDK-level options are allowed for dex; packaging options need apk.
        #expect(try CLIParser.parse(args: ["--emit", "dex", "--android-min-api", "21", "hello.kt"]).android.minAPI == 21)
        #expect(throws: CLIParseError.androidPackagingRequiresAPK("--manifest requires --emit apk")) {
            try CLIParser.parse(args: ["--emit", "dex", "--manifest", "AndroidManifest.xml", "hello.kt"])
        }
        #expect(throws: CLIParseError.androidPackagingRequiresAPK("--android-keystore requires --emit apk")) {
            try CLIParser.parse(args: ["--emit", "class", "--android-keystore", "k.jks", "hello.kt"])
        }
        #expect(try CLIParser.parse(args: ["--emit", "apk", "--android-res", "res", "hello.kt"]).android.resourcePath == "res")
    }

    @Test
    func parsesAndroidDependencyAndManifestOptions() throws {
        let options = try CLIParser.parse(args: [
            "--emit", "apk", "Main.kt", "Bridge.java",
            "--android-dependency", "androidx.core:core:1.13.1",
            "--android-dependency", "androidx.activity:activity:1.9.3",
            "--android-library", "libs/local.aar",
            "--maven-repository", "file:///repo", "--maven-cache", "cache", "--offline",
            "--android-namespace", "org.example", "--android-application-id", "org.example.debug",
            "--android-target-sdk", "34", "--android-version-code", "7", "--android-version-name", "1.7",
            "--android-debuggable",
        ])
        #expect(options.inputs == ["Main.kt"])
        #expect(options.android.javaSources == ["Bridge.java"])
        #expect(options.android.dependencies == ["androidx.core:core:1.13.1", "androidx.activity:activity:1.9.3"])
        #expect(options.android.libraries == ["libs/local.aar"])
        #expect(options.android.mavenRepositories == ["file:///repo"])
        #expect(!options.android.allowLocalMavenRepositories)
        #expect(options.android.mavenCachePath == "cache")
        #expect(options.android.offline)
        #expect(options.android.namespace == "org.example")
        #expect(options.android.applicationID == "org.example.debug")
        #expect(options.android.targetSdk == 34)
        #expect(options.android.versionCode == 7)
        #expect(options.android.versionName == "1.7")
        #expect(options.android.debuggable)
        #expect(throws: CLIParseError.missingValue("--android-dependency requires group:artifact:version")) {
            try CLIParser.parse(args: ["--emit", "apk", "--android-dependency", "androidx.core:core", "Main.kt"])
        }
        // Dependencies and Java sources also work for dex; manifest values need apk.
        #expect(try CLIParser.parse(args: ["--emit", "dex", "--android-dependency", "g:a:1", "Main.kt", "B.java"])
            .android.javaSources == ["B.java"])
        #expect(throws: CLIParseError.androidPackagingRequiresAPK("--android-namespace requires --emit apk")) {
            try CLIParser.parse(args: ["--emit", "dex", "--android-namespace", "org.example", "Main.kt"])
        }
        #expect(throws: CLIParseError.androidOptionsRequireDEXOrAPK(".java input requires --emit dex or apk")) {
            try CLIParser.parse(args: ["--emit", "jar", "Main.kt", "Bridge.java"])
        }
    }

    @Test(arguments: ["--test", "-generate-test-runner"])
    func parsesTestRunnerFlag(flag: String) throws {
        let options = try CLIParser.parse(args: [flag, "tests.kt"])
        #expect(options.frontendFlags.contains("generate-test-runner"))
        #expect(options.emit == .executable)
    }

    @Test(arguments: ["-Xfull-value-classes", "-XXLanguage:+FullValueClasses"])
    func parsesFullValueClassesFlag(flag: String) throws {
        let options = try CLIParser.parse(args: [flag, "input.kt"])
        #expect(options.frontendFlags.contains("full-value-classes"))
        #expect(options.fullValueClassesEnabled)
    }
    @Test
    func selectsQualifiedExecutableEntryWithoutRewritingLibraryMains() throws {
        let options = try CLIParser.parse(args: [
            "--entry-point", "consumer.main", "--stdlib-from-source", "producer.kt", "consumer.kt",
        ])
        #expect(options.entryPointFQName == "consumer.main")
        #expect(options.inputs == ["producer.kt", "consumer.kt"])
        #expect(options.includeStdlib && !options.allowDefaultStdlibLibrary)
        #expect(throws: CLIParseError.missingValue("--entry-point")) {
            try CLIParser.parse(args: ["input.kt", "--entry-point"])
        }
    }

    @Test
    func parsesMinimalInput() throws {
        let options = try CLIParser.parse(args: ["input.kt"])
        #expect(options.inputs == ["input.kt"])
        #expect(options.outputPath == "./a.out")
        #expect(options.moduleName == "Main")
        #expect(options.emit == .executable)
        #expect(options.incrementalCachePath == nil)
        #expect(!options.frontendFlags.contains("incremental"))
    }

    @Test
    func parsesOptionsAndFlags() throws {
        let options = try CLIParser.parse(args: [
            "-o", "out.bin",
            "-m", "Demo",
            "--emit", "kir",
            "-O2",
            "-I", "include",
            "-L", "lib",
            "-l", "runtime",
            "--target", "x86_64-apple-macos",
            "-Xfrontend", "time-phases",
            "-Xfrontend", "common-module",
            "-Xir", "trace-lowering",
            "-Xruntime", "trace=true",
            "-g",
            "main.kt",
        ])

        #expect(options.outputPath == "out.bin")
        #expect(options.moduleName == "Demo")
        #expect(options.emit == .kirDump)
        #expect(options.optLevel == .O2)
        #expect(options.searchPaths == ["include"])
        #expect(options.libraryPaths == ["lib"])
        #expect(options.linkLibraries == ["runtime"])
        #expect(options.frontendFlags == ["time-phases", "common-module"])
        #expect(options.isCommonModule)
        #expect(options.irFlags == ["trace-lowering"])
        #expect(options.runtimeFlags == ["trace=true"])
        #expect(options.debugInfo)
        #expect(options.inputs == ["main.kt"])
        #expect(options.target.arch == "x86_64")
        #expect(options.target.vendor == "apple")
        #expect(options.target.os == "macos")
    }

    @Test
    func parsesCompleteNameBasedDestructuringMode() throws {
        let options = try CLIParser.parse(args: [
            "-Xname-based-destructuring=complete", "main.kt",
        ])
        #expect(options.nameBasedDestructuringMode == .complete)
        #expect(throws: CLIParseError.unsupportedNameBasedDestructuringMode("only-syntax")) {
            try CLIParser.parse(args: ["-Xname-based-destructuring=only-syntax", "main.kt"])
        }
    }

    @Test(arguments: ["--incremental", "-Xfrontend"])
    func parsesIncrementalEnableFlag(flag: String) throws {
        let flags = flag == "-Xfrontend" ? [flag, "incremental"] : [flag]
        let options = try CLIParser.parse(args: flags + ["input.kt"])
        #expect(options.frontendFlags == ["incremental"])
        #expect(options.incrementalCachePath == nil)
    }

    @Test
    func parsesIncrementalCachePathAndDisableFlag() throws {
        let options = try CLIParser.parse(args: [
            "--incremental-cache", "build/cache with spaces",
            "--no-incremental", "--incremental", "input.kt",
        ])
        #expect(options.incrementalCachePath == "build/cache with spaces")
        #expect(options.frontendFlags == ["no-incremental", "incremental"])
        for arguments in [
            ["input.kt", "--incremental-cache"],
            ["input.kt", "--incremental-cache", ""],
            ["input.kt", "--incremental-cache", "--no-incremental"],
        ] {
            #expect(throws: CLIParseError.missingValue("--incremental-cache")) {
                try CLIParser.parse(args: arguments)
            }
        }
    }

    @Test
    func parsesReflectionMetadataRuntimeFlag() throws {
        let options = try CLIParser.parse(args: [
            "-Xruntime",
            "reflection-metadata=all",
            "main.kt",
        ])

        #expect(options.runtimeFlags == ["reflection-metadata=all"])
        #expect(options.includeNonPublicReflectionMetadata)
    }

    @Test
    func parsesAssertionsModeFlags() throws {
        // Default: the runtime environment decides (kotlinc without -ea).
        #expect(try CLIParser.parse(args: ["main.kt"]).assertionsMode == .jvm)
        for mode in ["jvm", "legacy", "always-enable", "always-disable"] {
            let options = try CLIParser.parse(args: ["-Xassertions=\(mode)", "main.kt"])
            #expect(options.assertionsMode == AssertionsMode(rawValue: mode))
            #expect(options.runtimeFlags == ["assertions=\(mode)"])
        }
        // kotlinc-native spellings map onto the same modes.
        for flag in ["-ea", "-enable-assertions"] {
            #expect(try CLIParser.parse(args: [flag, "main.kt"]).assertionsMode == .alwaysEnable)
        }
        for flag in ["-da", "-disable-assertions"] {
            #expect(try CLIParser.parse(args: [flag, "main.kt"]).assertionsMode == .alwaysDisable)
        }
        // Last flag wins, matching kotlinc option ordering.
        #expect(
            try CLIParser.parse(args: ["-Xassertions=always-enable", "-da", "main.kt"])
                .assertionsMode == .alwaysDisable
        )
        // The normalized runtime flag spelling works too.
        #expect(
            try CLIParser.parse(args: ["-Xruntime", "assertions=always-enable", "main.kt"])
                .assertionsMode == .alwaysEnable
        )
        #expect(throws: CLIParseError.unsupportedAssertionsMode("sometimes")) {
            try CLIParser.parse(args: ["-Xassertions=sometimes", "main.kt"])
        }
    }

    @Test
    func parsesAdvancedTypeInferenceFlags() throws {
        let options = try CLIParser.parse(args: [
            "-Xnew-inference",
            "-Xunrestricted-builder-inference",
            "-Xproper-type-inference-constraints-processing",
            "main.kt",
        ])

        #expect(options.useNewInference)
        #expect(options.useUnrestrictedBuilderInference)
        #expect(options.useProperTypeInferenceConstraintsProcessing)
    }

    @Test
    func parsesOptInFlag() throws {
        let options = try CLIParser.parse(args: [
            "-opt-in=kotlin.ExperimentalVersionOverloading",
            "main.kt",
        ])

        #expect(options.frontendFlags == ["opt-in=kotlin.ExperimentalVersionOverloading"])
        #expect(options.optInMarkerNames == ["kotlin.ExperimentalVersionOverloading"])
    }

    @Test
    func parsesOptInFlagWithSeparateValue() throws {
        let options = try CLIParser.parse(args: [
            "-opt-in",
            "kotlin.ExperimentalVersionOverloading,kotlin.ExperimentalStdlibApi",
            "main.kt",
        ])

        #expect(options.frontendFlags == ["opt-in=kotlin.ExperimentalVersionOverloading,kotlin.ExperimentalStdlibApi"])
        #expect(
            options.optInMarkerNames
                == ["kotlin.ExperimentalVersionOverloading", "kotlin.ExperimentalStdlibApi"]
        )
    }

    @Test
    func throwsMissingValue() {
        #expect(throws: CLIParseError.missingValue("-o")) {
            try CLIParser.parse(args: ["-o"])
        }
    }

    @Test
    func throwsInvalidTargetTriple() {
        #expect(throws: CLIParseError.invalidTargetTriple("invalid")) {
            try CLIParser.parse(args: ["--target", "invalid", "main.kt"])
        }
    }

    @Test
    func throwsUnknownOption() {
        #expect(throws: CLIParseError.unknownOption("--unknown")) {
            try CLIParser.parse(args: ["--unknown", "main.kt"])
        }
    }

    @Test
    func parsesStdlibFlags() throws {
        // CompilerOptions.init (CompilerTypes.swift) reads the process-wide
        // CompilerOptions.defaultStdlibLibraryPath whenever
        // shouldUseDefaultStdlib(...) holds, which is exactly the CLI
        // default for the "--stdlib"/plain-args cases below (no
        // --stdlib-library, includeStdlib == true,
        // allowDefaultStdlibLibrary == true). If another test in this
        // process already published a path there (e.g. via
        // TestStdlibCache.shared.prepare(), as several CompilerCoreTests/
        // CompilerBackendTests helpers do), CLIParser.parse would silently
        // resolve stdlibLibraryPath from that global and flip includeStdlib
        // to false out from under us — see
        // defaultEmitModesHonorProcessDefaultStdlibLibrary below,
        // which pins that behavior as an intentional contract. Isolate from
        // that shared state so this test's result depends only on the CLI
        // flags being parsed.
        let savedDefaultStdlibLibraryPath = CompilerOptions.defaultStdlibLibraryPath
        defer { CompilerOptions.defaultStdlibLibraryPath = savedDefaultStdlibLibraryPath }
        CompilerOptions.defaultStdlibLibraryPath = nil

        let noStdlib = try CLIParser.parse(args: ["--no-stdlib", "main.kt"])
        #expect(noStdlib.includeStdlib == false)

        let stdlib = try CLIParser.parse(args: ["--stdlib", "main.kt"])
        #expect(stdlib.includeStdlib == true)

        let defaultOptions = try CLIParser.parse(args: ["main.kt"])
        #expect(defaultOptions.includeStdlib == true)
    }

    @Test
    func defaultEmitModesHonorProcessDefaultStdlibLibrary() throws {
        // Pins the main.swift two-phase parse contract: after resolving or
        // building a prebuilt stdlib artifact and publishing its path to
        // CompilerOptions.defaultStdlibLibraryPath, main.swift re-parses the
        // same args so CompilerOptions.init picks that path up as
        // stdlibLibraryPath and turns off source-injection stdlib
        // inclusion. This is why parsesStdlibFlags() above must isolate
        // itself from this same global.
        let saved = CompilerOptions.defaultStdlibLibraryPath
        defer { CompilerOptions.defaultStdlibLibraryPath = saved }
        CompilerOptions.defaultStdlibLibraryPath = "/tmp/KSwiftKStdlib.kklib"

        for mode in ["executable", "object", "llvm", "kir", "library"] {
            let args = ["--emit", mode, "main.kt"]
            let options = try CLIParser.parse(args: args)
            #expect(options.stdlibLibraryPath == "/tmp/KSwiftKStdlib.kklib")
            #expect(!options.includeStdlib)

            let source = try CLIParser.parse(args: ["--stdlib-from-source"] + args)
            #expect(source.stdlibLibraryPath == nil)
            #expect(source.includeStdlib)
            let noStdlib = try CLIParser.parse(args: ["--no-stdlib"] + args)
            #expect(noStdlib.stdlibLibraryPath == nil)
            #expect(!noStdlib.includeStdlib)
            let explicit = try CLIParser.parse(args: ["--stdlib-library", "/tmp/explicit.kklib"] + args)
            #expect(explicit.stdlibLibraryPath == "/tmp/explicit.kklib")
            #expect(!explicit.includeStdlib)
        }
        for mode in ["class", "jar"] {
            let options = try CLIParser.parse(args: ["--emit", mode, "main.kt"])
            #expect(options.stdlibLibraryPath == nil)
            #expect(!options.includeStdlib)
        }
        let stdlibOnly = try CLIParser.parse(args: ["--stdlib-only"])
        #expect(stdlibOnly.stdlibLibraryPath == nil)
        #expect(stdlibOnly.includeStdlib)
    }

    @Test
    func parsesStdlibOnly() throws {
        let options = try CLIParser.parse(args: ["--stdlib-only"])

        #expect(options.inputs.isEmpty)
        #expect(options.emit == .library)
        #expect(options.moduleName == "KSwiftKStdlib")
        #expect(options.stdlibOnly)
        #expect(options.stdlibLibraryPath == nil)
        #expect(options.includeStdlib)
    }

    @Test
    func parsesStdlibLibraryAndDisablesSourceInjection() throws {
        let options = try CLIParser.parse(args: ["--stdlib-library", "/tmp/KSwiftKStdlib.kklib", "main.kt"])

        #expect(options.stdlibLibraryPath == "/tmp/KSwiftKStdlib.kklib")
        #expect(!options.includeStdlib)
        #expect(!options.stdlibOnly)
    }

    @Test
    func parsesStdlibFromSourceDebugFallback() throws {
        let options = try CLIParser.parse(args: ["--stdlib-from-source", "main.kt"])

        #expect(options.allowDefaultStdlibLibrary == false)
        #expect(options.includeStdlib)
        #expect(options.stdlibLibraryPath == nil)
    }

    @Test
    func rejectsStdlibLibraryWithSourceFallback() {
        #expect(throws: CLIParseError.incompatibleStdlibOptions(
            "--stdlib-library cannot be combined with --stdlib-from-source"
        )) {
            try CLIParser.parse(args: [
                "--stdlib-library", "/tmp/KSwiftKStdlib.kklib",
                "--stdlib-from-source",
                "main.kt",
            ])
        }
    }

    @Test
    func runFlagSelectsExecutableWithTemporaryOutput() throws {
        let options = try CLIParser.parse(args: ["--run", "main.kt"])
        #expect(options.runsImmediately)
        #expect(options.emit == .executable)
        #expect(options.frontendFlags.contains("run-temp-output"))
        #expect(options.outputPath != "./a.out")
    }

    @Test
    func runFlagHonorsExplicitOutputAndRejectsOtherEmitModes() throws {
        let options = try CLIParser.parse(args: ["--run", "-o", "out", "main.kt"])
        #expect(options.outputPath == "out")
        #expect(!options.frontendFlags.contains("run-temp-output"))
        #expect(throws: CLIParseError.runRequiresExecutableEmit) {
            try CLIParser.parse(args: ["--run", "--emit", "kir", "main.kt"])
        }
    }

    @Test
    func rejectsStdlibOnlyWithInput() {
        #expect(throws: CLIParseError.incompatibleStdlibOptions("--stdlib-only cannot be combined with input files")) {
            try CLIParser.parse(args: ["--stdlib-only", "main.kt"])
        }
    }

    @Test
    func rejectsStdlibOnlyWithNonLibraryEmit() {
        #expect(throws: CLIParseError.stdlibOnlyRequiresLibraryEmit) {
            try CLIParser.parse(args: ["--stdlib-only", "--emit", "object"])
        }
        #expect(throws: CLIParseError.stdlibOnlyRequiresLibraryEmit) {
            try CLIParser.parse(args: ["--emit", "object", "--stdlib-only"])
        }
    }

    @Test
    func rejectsStdlibLibraryWithExplicitStdlib() {
        #expect(throws: CLIParseError.incompatibleStdlibOptions("--stdlib-library cannot be combined with --stdlib")) {
            try CLIParser.parse(args: ["--stdlib-library", "/tmp/KSwiftKStdlib.kklib", "--stdlib", "main.kt"])
        }
    }

    @Test
    func helpFlagRequestsUsage() {
        #expect(throws: CLIParseError.usageRequested) {
            try CLIParser.parse(args: ["--help"])
        }
    }

    @Test
    func parsesXpluginFlagVariants() throws {
        let single = try CLIParser.parse(args: ["-Xplugin=/tmp/allopen.jar", "main.kt"], environment: [:])
        #expect(single.frontendFlags.contains("-Xplugin=/tmp/allopen.jar"))
        #expect(!single.allowDynamicJVMPlugins)
        let trusted = try CLIParser.parse(args: ["-Xplugin=/tmp/allopen.jar", "main.kt"],
                                          environment: ["KSWIFTK_ALLOW_DYNAMIC_JVM_PLUGINS": "1"])
        #expect(trusted.allowDynamicJVMPlugins)
        let daemon = try CLIParser.parse(args: ["-Xplugin=/tmp/allopen.jar", "main.kt"],
                                         environment: ["KSWIFTK_ALLOW_DYNAMIC_JVM_PLUGINS": "1"],
                                         allowOperatorPluginOptIn: false)
        #expect(!daemon.allowDynamicJVMPlugins)

        let multi = try CLIParser.parse(args: ["-Xplugin=/tmp/a.jar,/tmp/b.jar", "main.kt"])
        #expect(multi.frontendFlags.contains("-Xplugin=/tmp/a.jar"))
        #expect(multi.frontendFlags.contains("-Xplugin=/tmp/b.jar"))

        let spaced = try CLIParser.parse(args: ["-Xplugin", "/tmp/noarg.jar", "main.kt"])
        #expect(spaced.frontendFlags.contains("-Xplugin=/tmp/noarg.jar"))
    }

    @Test
    func rejectsEmptyXpluginEquals() {
        #expect(throws: CLIParseError.missingValue("-Xplugin=")) {
            try CLIParser.parse(args: ["-Xplugin=", "main.kt"])
        }
    }
}
#endif
