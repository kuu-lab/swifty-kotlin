#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {

    @Test
    func collectionBuilderJavaHelpersAndFrozenViewsMatchKotlin() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionBuilderViews.out"), encoding: .utf8)
        try withWorkspace { root in
            let own = try ownStdlibLibrary()
            _ = try jvmTool("javac", ["-cp", own.path, fixtures.appendingPathComponent("CollectionBuilderViews.java").path, "-d", root.path], root: root)
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + own.path, "CollectionBuilderViews"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)

            // The live Kotlin map views and AbstractMutableMap physical
            // subclass contract must both agree with the official runtime.
            for (fixture, mainClass, ownOnly) in [
                ("mutableMapViewsMetadata.kt", "MutableMapViewsMetadataKt", false),
                ("mutableMapViewsOwnMetadata.kt", "MutableMapViewsOwnMetadataKt", true),
            ] {
                let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
                try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
                let stockJar = root.appendingPathComponent(mainClass + "-stock.jar").path
                let ownJar = root.appendingPathComponent(mainClass + "-own.jar").path
                let stockCompile = try jvmTool("kotlinc", [fixture, "-d", stockJar], root: root)
                try #require(stockCompile.exitCode == 0, "\(stockCompile.stderr)")
                let stockRun = try java(["-Xverify:all", "-cp", stockJar + ":" + m11Runtime(), mainClass])
                try #require(stockRun.exitCode == 0, "\(stockRun.stderr)")
                let linked = try java(["-Xverify:all", "-cp", stockJar + ":" + own.path, mainClass])
                #expect(linked.exitCode == 0, "\(linked.stderr)")
                #expect(linked.stderr.isEmpty)
                #expect(linked.stdout == stockRun.stdout)
                if ownOnly {
                    let ownCompile = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own.path, fixture, "-d", ownJar], root: root)
                    try #require(ownCompile.exitCode == 0, "\(ownCompile.stderr)")
                    let ownRun = try java(["-Xverify:all", "-cp", ownJar + ":" + own.path, mainClass])
                    #expect(ownRun.exitCode == 0, "\(ownRun.stderr)")
                    #expect(ownRun.stderr.isEmpty)
                    #expect(ownRun.stdout == stockRun.stdout)
                }
            }
        }
    }
}

#endif
