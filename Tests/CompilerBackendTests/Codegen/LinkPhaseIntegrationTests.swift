@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct LinkPhaseIntegrationTests {
    @Test
    func testImportedStoredTopLevelPropertiesInitializeBeforeConsumerProperties() throws {
        let librarySource = """
        package extdemo

        var initializationCount = 0
        fun nextValue(): String {
            initializationCount += 1
            return "ready"
        }
        val storedValue: String = nextValue()
        """

        try withCompiledLibrary(source: librarySource, moduleName: "StoredValues") { libraryPath in
            let manifestURL = URL(fileURLWithPath: libraryPath).appendingPathComponent("manifest.json")
            let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any]
            #expect(manifest?["topLevelInitializerLinkName"] as? String != nil)

            let appSource = """
            import extdemo.storedValue
            import extdemo.initializationCount

            val valueSeenAtStartup = storedValue
            fun main() {
                println(valueSeenAtStartup)
                println(storedValue.length)
                println(initializationCount)
            }
            """
            try withTemporaryFile(contents: appSource) { appPath in
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { removeTestExecutable(atPath: outputPath) }
                let ctx = makeCompilationContext(
                    inputs: [appPath],
                    moduleName: "StoredValuesApp",
                    emit: .executable,
                    outputPath: outputPath,
                    searchPaths: [libraryPath],
                    includeStdlib: true
                )
                try runToKIR(ctx)
                try LoweringPhase().run(ctx)
                try CodegenPhase().run(ctx)
                assertLinkSucceeds(ctx)

                let result = try CommandRunner.run(executable: outputPath, arguments: [])
                #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "ready\n5\n1\n")
            }
        }
    }

    @Test
    func testImportedTopLevelPropertyCapturesPreinitializedObjectHandle() throws {
        let librarySource = """
        package extdemo

        interface Greeting {
            fun message(): String
        }

        object GreetingImpl : Greeting {
            override fun message() = "ready"
        }

        val greeting: Greeting = GreetingImpl
        """

        try withCompiledLibrary(source: librarySource, moduleName: "ObjectHandleInit") { libraryPath in
            let appSource = """
            import extdemo.greeting

            fun main() {
                println(greeting.message())
            }
            """
            try withTemporaryFile(contents: appSource) { appPath in
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { removeTestExecutable(atPath: outputPath) }
                let ctx = makeCompilationContext(
                    inputs: [appPath],
                    moduleName: "ObjectHandleInitApp",
                    emit: .executable,
                    outputPath: outputPath,
                    searchPaths: [libraryPath],
                    includeStdlib: true
                )
                try runToKIR(ctx)
                try LoweringPhase().run(ctx)
                try CodegenPhase().run(ctx)
                assertLinkSucceeds(ctx)

                let result = try CommandRunner.run(executable: outputPath, arguments: [])
                #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "ready\n")
            }
        }
    }

    @Test
    func testLinkPhaseDoesNotCollectObjectSymlinkOutsideLibrary() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libraryDir = baseDir.appendingPathExtension("kklib")
        defer {
            try? fm.removeItem(at: baseDir)
            try? fm.removeItem(at: libraryDir)
        }
        let objectsDir = libraryDir.appendingPathComponent("objects")
        try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: objectsDir, withIntermediateDirectories: true)
        let outsideObject = baseDir.appendingPathComponent("external.o")
        try Data().write(to: outsideObject)
        try fm.createSymbolicLink(
            at: objectsDir.appendingPathComponent("external.o"),
            withDestinationURL: outsideObject
        )
        let manifest = #"{"formatVersion":2,"moduleName":"ExternalObject","objects":["objects/external.o"]}"#
        try manifest.write(to: libraryDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        let linkedObjects = try LinkPhase().discoverLibraryObjects(searchPaths: [libraryDir.path])
        #expect(linkedObjects.isEmpty)
    }

    @Test
    func testLinkPhaseUsesCompatiblePrelinkedStdlibAndFallsBackWhenStale() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        let objects = directory.appendingPathComponent("objects")
        try fm.createDirectory(at: objects, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        let stdlibObject = objects.appendingPathComponent("KSwiftKStdlib_0.o")
        let prelinkedObject = objects.appendingPathComponent("KSwiftKStdlibRuntime_prelinked.o")
        try Data("stdlib".utf8).write(to: stdlibObject)
        try Data("prelinked".utf8).write(to: prelinkedObject)
        let target = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        let targetName = "\(target.arch)-\(target.vendor)-\(target.os)"
        let runtimeFingerprint = try CodegenRuntimeSupport.runtimeBuildCacheKey(
            target: target,
            configuration: .release
        )
        let phase = LinkPhase()
        let swiftcPath = CommandRunner.resolveExecutable("swiftc", fallback: "/usr/bin/swiftc")
        let linkPlanKey = MacOSLinkerPlan.cacheIdentity(
            swiftcPath: swiftcPath,
            driverArguments: phase.linkerDriverArgs(for: target),
            environment: ProcessInfo.processInfo.environment
        )

        func writeManifest(
            manifestFormatVersion: Int = 2,
            stdlibManifestHash: String? = BundledStdlib.manifestHash(),
            compilerVersion: String? = CompilerBuildInfo.version,
            manifestTarget: String? = targetName,
            prelinkedCompilerVersion: String? = CompilerBuildInfo.version,
            prelinkedFormatVersion: Int? = 1,
            prelinkedRuntimeFingerprint: String? = runtimeFingerprint,
            prelinkedLinkPlanKey: String? = linkPlanKey,
            objectPaths: [String] = ["objects/KSwiftKStdlib_0.o"]
        ) throws {
            var manifest: [String: Any] = [
                "formatVersion": manifestFormatVersion,
                "moduleName": "KSwiftKStdlib",
                "libraryKind": "stdlib",
                "objects": objectPaths,
                "prelinkedObject": "objects/KSwiftKStdlibRuntime_prelinked.o",
                "prelinkedObjectIncludesRuntime": true,
            ]
            if let stdlibManifestHash { manifest["stdlibManifestHash"] = stdlibManifestHash }
            if let compilerVersion { manifest["compilerVersion"] = compilerVersion }
            if let manifestTarget { manifest["target"] = manifestTarget }
            if let prelinkedCompilerVersion { manifest["prelinkedCompilerVersion"] = prelinkedCompilerVersion }
            if let prelinkedFormatVersion { manifest["prelinkedFormatVersion"] = prelinkedFormatVersion }
            if let prelinkedRuntimeFingerprint { manifest["prelinkedRuntimeFingerprint"] = prelinkedRuntimeFingerprint }
            if let prelinkedLinkPlanKey { manifest["prelinkedLinkPlanKey"] = prelinkedLinkPlanKey }
            let data = try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
            try data.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
        }

        func expectManifestFallback() throws {
            let result = try phase.discoverLibraryLinkInputs(searchPaths: [directory.path], target: target)
            #expect(result.objects == [stdlibObject.path])
            #expect(!result.includesRuntime)
        }

        try writeManifest()
        let compatible = try phase.discoverLibraryLinkInputs(searchPaths: [directory.path], target: target)
        #expect(compatible.objects == [prelinkedObject.path])
        #expect(compatible.includesRuntime)

        try writeManifest(manifestFormatVersion: 1)
        try expectManifestFallback()

        try writeManifest(stdlibManifestHash: "stale-manifest-hash")
        try expectManifestFallback()

        try writeManifest(compilerVersion: "stale-compiler")
        try expectManifestFallback()

        try writeManifest(prelinkedCompilerVersion: "stale-prelinked-compiler")
        try expectManifestFallback()

        try writeManifest(prelinkedFormatVersion: 2)
        try expectManifestFallback()

        try writeManifest(prelinkedRuntimeFingerprint: "stale-runtime-fingerprint")
        try expectManifestFallback()

        try writeManifest(prelinkedRuntimeFingerprint: nil)
        try expectManifestFallback()

        try writeManifest(prelinkedLinkPlanKey: "stale-link-plan-key")
        try expectManifestFallback()

        try writeManifest(prelinkedLinkPlanKey: nil)
        try expectManifestFallback()

        try writeManifest(manifestTarget: "x86_64-apple-macosx")
        try expectManifestFallback()

        try writeManifest(manifestTarget: nil)
        try expectManifestFallback()

        try writeManifest()
        let unspecifiedTarget = try phase.discoverLibraryLinkInputs(searchPaths: [directory.path], target: nil)
        #expect(unspecifiedTarget.objects == [stdlibObject.path])
        #expect(!unspecifiedTarget.includesRuntime)

        try writeManifest()
        try fm.removeItem(at: prelinkedObject)
        try expectManifestFallback()
    }

    @Test
    func testLinkPhaseUsesDirectoryObjectsWhenManifestHasNoUsableObjects() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        let objects = directory.appendingPathComponent("objects")
        try fm.createDirectory(at: objects, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        let directoryObject = objects.appendingPathComponent("orphan.o")
        try Data("object".utf8).write(to: directoryObject)
        let manifest = #"{"formatVersion":2,"moduleName":"OldLibrary","objects":["objects/missing.o"]}"#
        try manifest.write(
            to: directory.appendingPathComponent("manifest.json"),
            atomically: true,
            encoding: .utf8
        )

        let result = try LinkPhase().discoverLibraryLinkInputs(searchPaths: [directory.path], target: nil)
        #expect(result.objects == [directoryObject.path])
        #expect(!result.includesRuntime)
    }

    @Test
    func testLinkPhaseLinksPrelinkedStdlibWithoutAddingRuntimeObjects() throws {
        let target = CompilerTestSupport.defaultTargetTriple()
        guard target.vendor == "apple", target.os == "macosx" else { return }

        let stdlibPath = try testStdlibArtifactPath()
        let libraryInputs = try LinkPhase().discoverLibraryLinkInputs(
            searchPaths: [stdlibPath],
            target: target
        )
        #expect(libraryInputs.includesRuntime)
        #expect(libraryInputs.objects.count == 1)
        #expect(libraryInputs.objects[0].hasSuffix("KSwiftKStdlibRuntime_prelinked.o"))

        let source = """
        fun main() {
            println("prelinked runtime")
        }
        """
        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = makeCompilationContext(
                inputs: [inputPath],
                moduleName: "PrelinkedRuntimeLink",
                emit: .executable,
                outputPath: outputPath,
                includeStdlib: true,
                stdlibLibraryPath: stdlibPath
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "prelinked runtime\n")
        }
    }

    @Test
    func testImportedObjectAndCompanionLazyInitializersRunThroughKklib() throws {
        let librarySource = """
        package extdemo

        object ExternalObject {
            var initCount = 0
            init { initCount += 1 }
            val value = 41
        }

        class ExternalClass {
            companion object {
                var initCount = 0
                init { initCount += 1 }
                val value = 42
            }
        }
        """

        try withCompiledLibrary(source: librarySource, moduleName: "ExternalLazyInit") { libraryPath in
            let appSource = """
            import extdemo.ExternalClass
            import extdemo.ExternalObject

            val objectValue = ExternalObject.value
            val companionValue = ExternalClass.value

            fun main() {
                println(objectValue)
                println(companionValue)
                println(ExternalObject.initCount)
                println(ExternalClass.initCount)
            }
            """

            try withTemporaryFile(contents: appSource) { appPath in
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .path
                defer { removeTestExecutable(atPath: outputPath) }
                let appCtx = makeCompilationContext(
                    inputs: [appPath],
                    moduleName: "ExternalLazyInitApp",
                    emit: .executable,
                    outputPath: outputPath,
                    searchPaths: [libraryPath],
                    includeStdlib: true
                )
                try runToKIR(appCtx)
                try LoweringPhase().run(appCtx)
                try CodegenPhase().run(appCtx)
                assertLinkSucceeds(appCtx)

                let result = try CommandRunner.run(executable: outputPath, arguments: [])
                #expect(
                    result.stdout.replacingOccurrences(of: "\r\n", with: "\n") ==
                        "41\n42\n1\n1\n"
                )
            }
        }
    }

    @Test
    func testLinkPhaseAutoLinksKotlinLibraryObjectForCrossModuleCall() throws {
        let librarySource = """
        package extdemo
        fun plus(v: Int) = v + 1
        """
        try withTemporaryFile(contents: librarySource) { libraryPath in
            let libraryBase = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: libraryBase) }
            let libraryCtx = makeCompilationContext(
                inputs: [libraryPath],
                moduleName: "ExtDemo",
                emit: .library,
                outputPath: libraryBase,
                includeStdlib: true
            )
            try runToKIR(libraryCtx)
            try LoweringPhase().run(libraryCtx)
            try CodegenPhase().run(libraryCtx)

            // Observe the cross-module result on stdout: `main`'s own value is
            // never the process status (see
            // `testEntryWrapperDiscardsNonUnitMainResult`).
            let appSource = """
            import extdemo.plus
            fun main() {
                println(plus(41))
            }
            """
            try withTemporaryFile(contents: appSource) { appPath in
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .path
                defer { removeTestExecutable(atPath: outputPath) }
                let appCtx = makeCompilationContext(
                    inputs: [appPath],
                    moduleName: "CrossModuleApp",
                    emit: .executable,
                    outputPath: outputPath,
                    searchPaths: [libraryBase + ".kklib"],
                    includeStdlib: true
                )
                try runToKIR(appCtx)
                try LoweringPhase().run(appCtx)
                try CodegenPhase().run(appCtx)
                assertLinkSucceeds(appCtx)

                #expect(FileManager.default.fileExists(atPath: outputPath))
                let result = try CommandRunner.run(executable: outputPath, arguments: [])
                #expect(result.stdout.trimmingCharacters(in: .newlines) == "42")
            }
        }
    }

    @Test
    func testLinkPhaseReportsMissingMainAndCanLinkExecutable() throws {
        try withTemporaryFile(contents: "fun notMain() = 0") { path in
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let ctx = makeCompilationContext(inputs: [path], moduleName: "NoMain", emit: .executable, outputPath: out, includeStdlib: true)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            #expect(throws: (any Error).self) {
                try LinkPhase().run(ctx)
            }
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LINK-0002" })
        }

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let options = CompilerOptions(
                moduleName: "HasMain",
                inputs: [path],
                outputPath: out,
                emit: .executable,
                target: defaultTargetTriple()
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )

            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            #expect(FileManager.default.fileExists(atPath: out))
        }
    }

    @Test
    func testMemberLocalMainDoesNotReplaceTopLevelEntryPoint() throws {
        let source = """
        class T {
            fun f() {
                fun main(x: Int) = x + 1
                fun mainArgs(vararg args: String) { println(args.size) }
                println(main(1))
                mainArgs("unused")
            }
        }
        fun main() { println("REAL MAIN") }
        """

        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "MemberLocalMain",
                emit: .executable,
                outputPath: outputPath,
                includeStdlib: true
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "REAL MAIN\n")
        }
    }

    @Test
    func testLinkPhaseWrapperReportsTopLevelThrownException() throws {
        let source = """
        fun main(): Any? {
            val arr = IntArray(1)
            return arr[2]
        }
        """
        try withTemporaryFile(contents: source) { path in
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let ctx = makeCompilationContext(inputs: [path], moduleName: "TopLevelThrow", emit: .executable, outputPath: out, includeStdlib: true)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            #expect(FileManager.default.fileExists(atPath: out))

            let result: CommandResult
            do {
                result = try CommandRunner.run(executable: out, arguments: [])
                Issue.record("Expected executable to fail on unhandled top-level exception.")
                return
            } catch let CommandRunnerError.nonZeroExit(failed) {
                result = failed
            } catch {
                Issue.record("Unexpected error: \(error)")
                return
            }

            #expect(result.exitCode == 1)
            #expect(result.stderr.contains("KSWIFTK-LINK-0003"))
            #expect(result.stderr.contains("KSwiftK panic"))
            // KUU-3991: the escaped exception is reported JVM-style before the
            // LINK-0003 trailer — type name and saved frames reach stderr.
            #expect(result.stderr.contains("Exception in thread \"main\""))
            #expect(result.stderr.contains("ArrayIndexOutOfBoundsException"))
        }
    }

    /// KUU-3991: an exception escaping `main` must surface its type and
    /// message on stderr (`Exception in thread "main" <type>: <message>`)
    /// instead of only the KSWIFTK-LINK-0003 panic line, and still exit 1.
    @Test
    func testEntryWrapperReportsUncaughtExceptionTypeAndMessage() throws {
        let source = """
        fun main() {
            throw Exception("boom")
        }
        """
        try withTemporaryFile(contents: source) { path in
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let ctx = makeCompilationContext(inputs: [path], moduleName: "UncaughtReport", emit: .executable, outputPath: out, includeStdlib: true)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            let result: CommandResult
            do {
                result = try CommandRunner.run(executable: out, arguments: [])
                Issue.record("Expected executable to fail on unhandled top-level exception.")
                return
            } catch let CommandRunnerError.nonZeroExit(failed) {
                result = failed
            } catch {
                Issue.record("Unexpected error: \(error)")
                return
            }

            #expect(result.exitCode == 1)
            #expect(result.stderr.contains("Exception in thread \"main\" java.lang.Exception: boom"))
            #expect(result.stderr.contains("\tat "))
            #expect(result.stderr.contains("KSWIFTK-LINK-0003"))
        }
    }

    /// KUU-4301: Kotlin-defined exception classes are allocated as
    /// RuntimeObjectBox, not RuntimeThrowableBox. The uncaught report must
    /// still walk their `Caused by:`/`Suppressed:` chains — suppressed first,
    /// then cause, matching `Throwable.stackTraceToString` and the JVM.
    @Test
    func testEntryWrapperReportsUncaughtExceptionCauseAndSuppressedChains() throws {
        let source = """
        class CustomException(message: String, cause: Throwable?) : Exception(message, cause)

        fun main() {
            val e = CustomException("boom", IllegalStateException("root"))
            e.addSuppressed(RuntimeException("extra"))
            throw e
        }
        """
        try withTemporaryFile(contents: source) { path in
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let ctx = makeCompilationContext(inputs: [path], moduleName: "UncaughtChains", emit: .executable, outputPath: out, includeStdlib: true)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            let result: CommandResult
            do {
                result = try CommandRunner.run(executable: out, arguments: [])
                Issue.record("Expected executable to fail on unhandled top-level exception.")
                return
            } catch let CommandRunnerError.nonZeroExit(failed) {
                result = failed
            } catch {
                Issue.record("Unexpected error: \(error)")
                return
            }

            #expect(result.exitCode == 1)
            #expect(result.stderr.contains("Exception in thread \"main\" CustomException: boom"))
            let suppressedRange = result.stderr.range(of: "Suppressed: java.lang.RuntimeException: extra")
            let causedRange = result.stderr.range(of: "Caused by: java.lang.IllegalStateException: root")
            #expect(suppressedRange != nil, "missing Suppressed chain in stderr: \(result.stderr)")
            #expect(causedRange != nil, "missing Caused by chain in stderr: \(result.stderr)")
            if let suppressedRange, let causedRange {
                #expect(suppressedRange.lowerBound < causedRange.lowerBound)
            }
            #expect(result.stderr.contains("KSWIFTK-LINK-0003"))
        }
    }

    /// KUU-4320: mutually suppressed throwables must not send the uncaught
    /// report into unbounded recursion — the walker emits JVM-style
    /// "[CIRCULAR REFERENCE: ...]" lines and still exits via LINK-0003.
    @Test
    func testEntryWrapperReportsUncaughtExceptionCircularSuppressedChain() throws {
        let source = """
        class MyException(msg: String) : Exception(msg)

        fun main() {
            val a = MyException("a")
            val b = MyException("b")
            a.addSuppressed(b)
            b.addSuppressed(a)
            throw a
        }
        """
        try withTemporaryFile(contents: source) { path in
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let ctx = makeCompilationContext(inputs: [path], moduleName: "UncaughtCircular", emit: .executable, outputPath: out, includeStdlib: true)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            let result: CommandResult
            do {
                result = try CommandRunner.run(executable: out, arguments: [])
                Issue.record("Expected executable to fail on unhandled top-level exception.")
                return
            } catch let CommandRunnerError.nonZeroExit(failed) {
                result = failed
            } catch {
                Issue.record("Unexpected error: \(error)")
                return
            }

            #expect(result.exitCode == 1)
            #expect(result.stderr.contains("Exception in thread \"main\" MyException: a"))
            #expect(result.stderr.contains("Suppressed: MyException: b"))
            #expect(result.stderr.contains("[CIRCULAR REFERENCE: MyException: a]"))
            #expect(result.stderr.contains("KSWIFTK-LINK-0003"))
        }
    }

    /// KUU-4322: the uncaught report follows `printEnclosedStackTrace`
    /// formatting — `Suppressed:` captions indent one tab deeper than their
    /// parent (accumulating with nesting), `Caused by:` keeps the parent's
    /// indent, and frame tails shared with the enclosing trace collapse into
    /// a `\t... N more` line. Assigned `stackTrace` elements make the shared
    /// suffix deterministic.
    @Test
    func testEntryWrapperUncaughtReportUsesJvmEnclosedTraceFormat() throws {
        let source = """
        class CustomException(message: String, cause: Throwable?) : Exception(message, cause)

        fun ste(cls: String, m: String, f: String, l: Int) = StackTraceElement(cls, m, f, l)

        fun main() {
            val e = CustomException("boom", IllegalStateException("root"))
            val sup = RuntimeException("extra")
            e.addSuppressed(sup)
            val common = arrayOf(ste("s.Bot", "z", "S.kt", 2), ste("r.Root", "m", "R.kt", 1))
            e.stackTrace = common
            e.cause!!.stackTrace = arrayOf(ste("i.Top", "z", "I.kt", 7)) + common
            sup.stackTrace = arrayOf(ste("x.Top", "z", "X.kt", 5)) + common
            throw e
        }
        """
        try withTemporaryFile(contents: source) { path in
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let ctx = makeCompilationContext(inputs: [path], moduleName: "UncaughtFormat", emit: .executable, outputPath: out, includeStdlib: true)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            let result: CommandResult
            do {
                result = try CommandRunner.run(executable: out, arguments: [])
                Issue.record("Expected executable to fail on unhandled top-level exception.")
                return
            } catch let CommandRunnerError.nonZeroExit(failed) {
                result = failed
            } catch {
                Issue.record("Unexpected error: \(error)")
                return
            }

            #expect(result.exitCode == 1)
            #expect(result.stderr.contains("Exception in thread \"main\" CustomException: boom"))
            // Root frames print in full at one tab.
            #expect(result.stderr.contains("\n\tat s.Bot.z(S.kt:2)\n\tat r.Root.m(R.kt:1)\n"))
            // Suppressed caption + frames indent one level deeper; the two
            // shared tail frames collapse into "... 2 more".
            #expect(
                result.stderr.contains(
                    "\n\tSuppressed: java.lang.RuntimeException: extra\n\t\tat x.Top.z(X.kt:5)\n\t\t... 2 more\n"
                ),
                "missing JVM-format Suppressed block in stderr: \(result.stderr)"
            )
            // Caused by keeps the enclosing (root) indent: caption at column 0,
            // frames at one tab, elision at one tab.
            #expect(
                result.stderr.contains(
                    "\nCaused by: java.lang.IllegalStateException: root\n\tat i.Top.z(I.kt:7)\n\t... 2 more\n"
                ),
                "missing JVM-format Caused by block in stderr: \(result.stderr)"
            )
            #expect(result.stderr.contains("KSWIFTK-LINK-0003"))
        }
    }

    /// `main`'s own value must never reach the process status.
    ///
    /// kotlinc does not recognise a `main` whose return type is not `Unit` as
    /// an entry point at all, so it emits a jar without a `Main-Class`.
    /// KSwiftK keeps accepting such a `main` — rejecting it is not an option
    /// while `runBlocking`/`coroutineScope`/`Deferred.await` are modelled as
    /// returning `Any`, which makes every `fun main() = runBlocking { ... }`
    /// non-`Unit` regardless of its body — but the value is discarded, which
    /// is what a Kotlin program observes: a non-zero status comes only from
    /// `exitProcess` or an unhandled exception. The entry wrapper used to
    /// truncate the entry function's `i64` result into `main`'s `i32` ABI, so
    /// `fun main(): Int = 42` exited 42, and a boxed result leaked the low
    /// bits of a heap pointer — a different status on each run of one binary.
    @Test
    func testEntryWrapperDiscardsNonUnitMainResult() throws {
        let cases: [(module: String, source: String, expectedStdout: String)] = [
            (
                "IntMainExitStatus",
                """
                fun main(): Int = 42
                """,
                ""
            ),
            (
                // A boxed result is the shape whose leaked status varied
                // run-to-run, so this case is checked more than once below.
                "BoxedMainExitStatus",
                """
                fun main(): Any {
                    println("ran")
                    return "boxed"
                }
                """,
                "ran\n"
            ),
        ]

        for testCase in cases {
            try withTemporaryFile(contents: testCase.source) { path in
                let out = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { removeTestExecutable(atPath: out) }
                let ctx = makeCompilationContext(
                    inputs: [path],
                    moduleName: testCase.module,
                    emit: .executable,
                    outputPath: out,
                    includeStdlib: true
                )
                try runToKIR(ctx)
                try LoweringPhase().run(ctx)
                try CodegenPhase().run(ctx)
                assertLinkSucceeds(ctx)

                for attempt in 1...3 {
                    do {
                        let result = try CommandRunner.run(executable: out, arguments: [])
                        #expect(result.exitCode == 0)
                        #expect(result.stdout == testCase.expectedStdout)
                    } catch let CommandRunnerError.nonZeroExit(failed) {
                        Issue.record(
                            """
                            \(testCase.module) run \(attempt) exited \(failed.exitCode); \
                            expected 0 because main's value is not the exit status.
                            """
                        )
                    }
                }
            }
        }
    }

    /// The coroutine shape from the original report: `coroutineScope` and
    /// `Deferred.await` are modelled as returning `Any`, so a `try` whose body
    /// is a `coroutineScope { ... }` widens `main` to `Any` and used to leak a
    /// boxed pointer into the exit status.
    @Test
    func testEntryWrapperDiscardsCoroutineMainResult() throws {
        let source = """
        import kotlinx.coroutines.*

        suspend fun boom(): Int {
            throw RuntimeException("boom")
        }

        fun main() = runBlocking {
            try {
                coroutineScope {
                    val a = async { 10 }
                    val b = async { boom() }
                    a.await()
                    b.await()
                }
            } catch (e: Throwable) {
                println(e.message)
            }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: out) }
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "CoroutineMainExitStatus",
                emit: .executable,
                outputPath: out,
                includeStdlib: true
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            for attempt in 1...3 {
                do {
                    let result = try CommandRunner.run(executable: out, arguments: [])
                    #expect(result.exitCode == 0)
                    #expect(result.stdout.trimmingCharacters(in: .newlines) == "boom")
                } catch let CommandRunnerError.nonZeroExit(failed) {
                    Issue.record(
                        """
                        Coroutine main run \(attempt) exited \(failed.exitCode); \
                        expected 0 because main's value is not the exit status.
                        """
                    )
                }
            }
        }
    }

    @Test
    func testLinkPhaseAutoLinksKklibManifestObjectsAndDeduplicates() throws {
        let fm = FileManager.default
        let workspaceDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: workspaceDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workspaceDir) }

        let libraryDir = workspaceDir.appendingPathComponent("NativePlus.kklib")
        let objectsDir = libraryDir.appendingPathComponent("objects")
        try fm.createDirectory(at: objectsDir, withIntermediateDirectories: true)

        let cSource = """
        #include <stdint.h>
        intptr_t plus(intptr_t value, intptr_t* outThrown) {
            (void)outThrown;
            return value + 1;
        }
        """
        let cSourceURL = workspaceDir.appendingPathComponent("native_plus.c")
        try cSource.write(to: cSourceURL, atomically: true, encoding: .utf8)

        let objectURL = objectsDir.appendingPathComponent("native_plus.o")
        let clangPath = CommandRunner.resolveExecutable("clang", fallback: "/usr/bin/clang")
        _ = try CommandRunner.run(
            executable: clangPath,
            arguments: ["-c", cSourceURL.path, "-o", objectURL.path]
        )

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "NativePlus",
          "kotlinLanguageVersion": "2.3.10",
          "compilerVersion": "0.1.0",
          "target": "arm64-apple-macosx",
          "objects": ["objects/native_plus.o", "objects/native_plus.o"],
          "metadata": "metadata.bin"
        }
        """
        try manifest.write(
            to: libraryDir.appendingPathComponent("manifest.json"),
            atomically: true,
            encoding: .utf8
        )
        try MetadataEncoder().serializeCompactIndexed([]).write(
            to: libraryDir.appendingPathComponent("metadata.bin"),
            options: .atomic
        )

        // `plus` comes from the hand-written object in the manifest and carries no
        // Kotlin type information (the compact metadata has no records), so its
        // result cannot be printed — `println` would render the raw value as
        // "null". Route it through `exitProcess`, the only way a Kotlin program
        // picks a process status: `main`'s own value is discarded by the entry
        // wrapper (see `testEntryWrapperDiscardsNonUnitMainResult`).
        let appSource = """
        import kotlin.system.exitProcess
        fun main() {
            exitProcess(plus(41))
        }
        """
        try withTemporaryFile(contents: appSource) { appPath in
            let outputPath = workspaceDir.appendingPathComponent("AppExecutable").path
            let appCtx = makeCompilationContext(
                inputs: [appPath],
                moduleName: "App",
                emit: .executable,
                outputPath: outputPath,
                searchPaths: [libraryDir.path, workspaceDir.path],
                includeStdlib: true
            )
            try runToKIR(appCtx)
            try LoweringPhase().run(appCtx)
            try CodegenPhase().run(appCtx)
            assertLinkSucceeds(appCtx)

            #expect(fm.fileExists(atPath: outputPath))
            do {
                _ = try CommandRunner.run(executable: outputPath, arguments: [])
                Issue.record("Expected exitProcess(plus(41)) to exit with 42")
            } catch let CommandRunnerError.nonZeroExit(failed) {
                #expect(failed.exitCode == 42)
            } catch {
                Issue.record("Unexpected error: \(error)")
            }
        }
    }

    @Test
    func testLinkPhaseSkipsForObjectEmitMode() throws {
        let objectCtx = makeCompilationContext(inputs: [], moduleName: "SkipLink", emit: .object)
        try LinkPhase().run(objectCtx)
    }

    @Test
    func testLinkPhaseFailsWhenObjectIsMissingForExecutable() throws {
        let missingObjectCtx = makeCompilationContext(inputs: [], moduleName: "MissingObj", emit: .executable)
        #expect(throws: CompilerPipelineError.self) {
            try LinkPhase().run(missingObjectCtx)
        }
        #expect(missingObjectCtx.errorDiagnostics.map(\.code) == ["KSWIFTK-LINK-0004"])
    }

    @Test
    func testLinkPhaseFailsWhenKIRModuleIsMissing() throws {
        let tempObjectURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".o")
        defer { try? FileManager.default.removeItem(at: tempObjectURL) }
        try Data().write(to: tempObjectURL)

        let noKirCtx = makeCompilationContext(inputs: [], moduleName: "NoKir", emit: .executable)
        noKirCtx.storeGeneratedObjectPath(tempObjectURL.path)
        #expect(throws: CompilerPipelineError.self) {
            try LinkPhase().run(noKirCtx)
        }
        #expect(noKirCtx.errorDiagnostics.isEmpty)
    }

    @Test
    func testLinkPhasePassesDebugFlagToExecutableLink() throws {
        let source = "fun main() = 0"
        try withTemporaryFile(contents: source) { path in
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let outputPath = directory.appendingPathComponent("debug-app").path
            let options = CompilerOptions(
                moduleName: "DebugLink",
                inputs: [path],
                outputPath: outputPath,
                emit: .executable,
                target: TargetTriple.hostDefault(),
                debugInfo: true,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            timer.beginPhase(LinkPhase.name)
            try LinkPhase().run(ctx)
            timer.endPhase()
            #expect(!ctx.diagnostics.hasError)
            #expect(timer.phaseRecords.flatMap(\.subRecords).contains { $0.name == "Link/swiftc" })
            #expect(FileManager.default.fileExists(atPath: outputPath))
            #if os(macOS)
                let debugSymbols = URL(fileURLWithPath: outputPath + ".dSYM")
                    .appendingPathComponent("Contents/Resources/DWARF/debug-app")
                #expect(!(try Data(contentsOf: debugSymbols)).isEmpty)
            #endif
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0)
            #expect(result.stdout.isEmpty)
        }
    }

    @Test
    func testLinkerDriverArgsDisablePieForLinuxTargets() {
        let linuxTarget = TargetTriple(arch: "x86_64", vendor: "unknown", os: "linux-gnu", osVersion: nil)
        let args = LinkPhase().linkerDriverArgs(for: linuxTarget)

        #expect(Array(args.prefix(2)) == ["-target", "x86_64-unknown-linux-gnu"])
        #expect(Array(args.suffix(5)) == [
            "-Xlinker", "--gc-sections",
            "-Xlinker", "-no-pie",
            "-parse-as-library",
        ])
    }

    @Test
    func testLinkerDriverArgsEnableDeadStripForAppleTargets() {
        let macTarget = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        let args = LinkPhase().linkerDriverArgs(for: macTarget)

        #expect(Array(args.suffix(2)) == ["-Xlinker", "-dead_strip"])
        #expect(!args.contains("--gc-sections"))
    }

    @Test
    func testLinuxAutolinkStubDoesNotReuseCorruptedStub() throws {
        let linuxTarget = TargetTriple(arch: "x86_64", vendor: "kswiftkstubtest", os: "linux-gnu", osVersion: nil)
        let linkPhase = LinkPhase()

        let stubPath = try #require(try linkPhase.emitSwiftAutolinkStubIfNeeded(target: linuxTarget))
        defer {
            try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: stubPath).deletingLastPathComponent().path)
        }
        try "corrupted".write(toFile: stubPath, atomically: true, encoding: .utf8)

        let nextStubPath = try #require(try linkPhase.emitSwiftAutolinkStubIfNeeded(target: linuxTarget))
        defer {
            try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: nextStubPath).deletingLastPathComponent().path)
        }

        let contents = try String(contentsOfFile: nextStubPath, encoding: .utf8)
        #expect(contents != "corrupted")
        #expect(contents.contains("_kswiftkRuntimeAutolinkAnchor"))
        #expect(contents.contains("NSLock()"))
        #expect(contents.contains("DispatchQueue.global"))
        #expect(contents.contains("DispatchSemaphore(value: 0)"))
    }

    @Test
    func testExecutableEmissionWithOutputExtensionUsesSeparateObjectPath() throws {
        let source = """
        fun main() {
            println("%b %B".format(true, false))
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("out")
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "ExtensionOutput",
                emit: .executable,
                outputPath: outputPath,
                includeStdlib: true
            )

            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            #expect(ctx.generatedObjectPath == outputPath + ".o")
            #expect(ctx.generatedObjectPath != outputPath)

            assertLinkSucceeds(ctx)

            #expect(FileManager.default.fileExists(atPath: outputPath))
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "true FALSE")
        }
    }

    @Test
    func testExecutableEmissionWithObjectOutputPathUsesSeparateIntermediateObjectPath() throws {
        let source = """
        fun main() {
            println(42)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("o")
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "ObjectSuffixOutput",
                emit: .executable,
                outputPath: outputPath,
                includeStdlib: true
            )

            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            #expect(
                ctx.generatedObjectPath ==
                URL(fileURLWithPath: outputPath)
                    .deletingPathExtension()
                    .appendingPathExtension("executable")
                    .appendingPathExtension("o")
                    .path
            )
            #expect(ctx.generatedObjectPath != outputPath)

            assertLinkSucceeds(ctx)

            #expect(FileManager.default.fileExists(atPath: outputPath))
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "42")
        }
    }

    @Test
    func testExecutableEmissionCanLinkPartitionedObjects() throws {
        let source = """
        fun helperValue(): Int = 40
        fun main() {
            var result = helperValue()
            result += 2
            if (result != 42) {
                result = -1
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: [path],
                moduleName: "PartitionedExecutable",
                emit: .executable,
                outputPath: outputPath,
                frontendFlags: ["jobs=2", "codegen-parallel"],
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )

            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            #expect(ctx.generatedObjectPaths.count > 1)
            #expect(ctx.generatedObjectPath == ctx.generatedObjectPaths.first)

            assertLinkSucceeds(ctx)

            #expect(FileManager.default.fileExists(atPath: outputPath))
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0)
        }
    }

    @Test
    func testOptimizedPartitionedExecutableKeepsGlobalSlotsReferencedOnlyByPartitions() throws {
        // The primary globals object has no function bodies, so at -O2 nothing
        // in that module references the global slots it defines.
        let source = """
        var counter = 40
        fun helperValue(): Int = counter
        fun main() {
            counter += 2
            var result = helperValue()
            if (result != 42) {
                result = -1
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let options = CompilerOptions(
                moduleName: "OptimizedPartitionedExecutable",
                inputs: [path],
                outputPath: outputPath,
                emit: .executable,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: .O2,
                frontendFlags: ["jobs=2", "codegen-parallel"],
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )

            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            #expect(ctx.generatedObjectPaths.count > 1)

            assertLinkSucceeds(ctx)

            #expect(FileManager.default.fileExists(atPath: outputPath))
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0)
        }
    }

    @Test
    func testExecutableStringFormatHandlesBoxedScalarsInRuntimeObjects() throws {
        let source = """
        fun main() {
            val big: Any? = 9223372036854775807L
            val fp: Any? = 2.5
            val ch: Any? = 'A'
            val flag: Any? = true
            println("%d %x %s %s %s".format(big, big, fp, ch, flag))
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "StringFormatBoxes",
                emit: .executable,
                outputPath: outputPath,
                includeStdlib: true
            )

            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            #expect(FileManager.default.fileExists(atPath: outputPath))
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(
                result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ==
                "9223372036854775807 7fffffffffffffff 2.5 A true"
            )
        }
    }

    @Test
    func testExecutableStringFormatSupportsScientificNotation() throws {
        let source = """
        fun main() {
            println("%.2e".format(1234.5))
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "StringFormatScientific",
                emit: .executable,
                outputPath: outputPath,
                includeStdlib: true
            )

            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            assertLinkSucceeds(ctx)

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "1.23e+03")
        }
    }

    @Test
    func testLinkPhaseReportsDiagnosticForUnsupportedTargetArchitecture() throws {
        try withTemporaryFile(contents: "fun main() {}") { inputPath in
            let tempObjectURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".o")
            try Data().write(to: tempObjectURL)
            defer { try? FileManager.default.removeItem(at: tempObjectURL) }

            let options = CompilerOptions(
                moduleName: "BadTarget",
                inputs: [inputPath],
                outputPath: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path,
                emit: .executable,
                target: TargetTriple(arch: "definitely-bad-arch", vendor: "apple", os: "macosx", osVersion: nil),
                includeStdlib: false
            )
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            // Entry resolution needs real AST/bindings; a KIR-only fixture
            // reports missing main before it can exercise target diagnostics.
            try runToKIR(ctx)
            ctx.storeGeneratedObjectPath(tempObjectURL.path)

            #expect(throws: (any Error).self) {
                try LinkPhase().run(ctx)
            }
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LINK-0001" })
        }
    }

    #if os(macOS)
        @Test
        func testRuntimeObjectPathsBuildForAlternateAppleArchitecture() throws {
            let hostTarget = TargetTriple.hostDefault()
            let alternateArch = hostTarget.arch == "arm64" ? "x86_64" : "arm64"
            let alternateTarget = TargetTriple(
                arch: alternateArch,
                vendor: hostTarget.vendor,
                os: hostTarget.os,
                osVersion: hostTarget.osVersion
            )

            let runtimeObjects = try CodegenRuntimeSupport.runtimeObjectPaths(target: alternateTarget)

            #expect(!runtimeObjects.isEmpty)
            #expect(runtimeObjects.allSatisfy { FileManager.default.fileExists(atPath: $0) })
            #expect(runtimeObjects.allSatisfy { $0.contains("\(alternateArch)-apple-macosx") })
        }
    #endif
}

private func assertLinkSucceeds(_ ctx: CompilationContext) {
    do {
        try LinkPhase().run(ctx)
    } catch {
        let diagnostics = ctx.diagnostics.diagnostics
            .map { "\($0.code): \($0.message)" }
            .joined(separator: "\n")
        let diagnosticSummary = diagnostics.isEmpty ? "No diagnostics were recorded." : diagnostics
        Issue.record(
            """
            LinkPhase failed with error: \(error)
            Diagnostics:
            \(diagnosticSummary)
            """
        )
    }
}
