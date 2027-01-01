import CompilerCore
@testable import KSwiftKCLI
import Testing

extension CLIParserTests {
    @Test
    func defaultStdlibResolutionIsLocalToEachInvocation() throws {
        let saved = CompilerOptions.defaultStdlibLibraryPath
        defer { CompilerOptions.defaultStdlibLibraryPath = saved }
        CompilerOptions.defaultStdlibLibraryPath = nil

        for profile in [StdlibProfile.minimal, .full] {
            var options = try CLIParser.parse(args: ["--profile", profile.rawValue, "main.kt"])
            let expectedTarget = options.target
            let path = "/tmp/\(profile.rawValue).kklib"
            var requests = 0
            options.resolveDefaultStdlib { target, requested in
                requests += 1
                #expect(target == expectedTarget)
                #expect(requested == profile)
                return path
            }
            options.resolveDefaultStdlib { _, _ in
                requests += 1
                return "/tmp/unexpected.kklib"
            }
            #expect(requests == 1)
            #expect(options.stdlibLibraryPath == path)
            #expect(!options.includeStdlib)
            #expect(CompilerOptions.defaultStdlibLibraryPath == nil)
        }
    }

#if canImport(Testing)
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

    @Test
    func parsesStdlibFlags() throws {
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

#endif
}
