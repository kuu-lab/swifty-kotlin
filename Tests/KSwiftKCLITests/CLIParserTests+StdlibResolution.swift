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
}
