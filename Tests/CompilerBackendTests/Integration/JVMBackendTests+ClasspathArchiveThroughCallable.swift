#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing


private final class JVMArchiveCacheCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

extension JVMBackendTests {
    @Test
    func jvmArchiveCacheUsesContentsAndKeepsCompilationStateLocal() throws {
        try withWorkspace { root in
            let input = root.appendingPathComponent("Library.java")
            let classes = root.appendingPathComponent("classes")
            let dependency = root.appendingPathComponent("dependency.jar")
            let modificationDate = Date(timeIntervalSince1970: 1_700_000_000)
            let cache = JVMClasspathArchiveCache()

            func writeDependency(value: Int) throws -> Int {
                let source = "package dep; public class Library { public static final int VALUE = \(value); }"
                try source.write(to: input, atomically: true, encoding: .utf8)
                _ = try javac(["--release", "8", "-d", classes.path, input.path])
                let classFile = try Data(contentsOf: classes.appendingPathComponent("dep/Library.class"))
                let archive = try JVMJarArchive.emit(className: "dep/Library", classFile: classFile, hasMain: false)
                try archive.write(to: dependency, options: .atomic)
                try FileManager.default.setAttributes([.modificationDate: modificationDate], ofItemAtPath: dependency.path)
                return archive.count
            }

            func expectValue(_ expected: Int32, in index: JVMClasspathIndex) throws {
                let type = try #require(index.classes["dep/Library"])
                let field = try #require(type.fields.first { $0.name == "VALUE" })
                guard case let .int(value)? = field.constantValue else {
                    Issue.record("Expected an integer constant")
                    return
                }
                #expect(value == expected)
            }

            let originalSize = try writeDependency(value: 1)
            let classPath = "dep/Library.class"
            let classURL = classes.appendingPathComponent(classPath)
            let originalBytes = try Data(contentsOf: classURL)
            let originalPlatform = [JVMJDKClasspath.ClassFile(path: classPath, contents: originalBytes)]
            let platformIndex = try JVMClasspathIndex.load([], platformClassFiles: originalPlatform, archiveCache: cache)
            try expectValue(1, in: platformIndex)
            platformIndex.classes.removeValue(forKey: "dep/Library")
            try expectValue(1, in: JVMClasspathIndex.load([], platformClassFiles: originalPlatform, archiveCache: cache))

            let first = try JVMClasspathIndex.load([dependency.path], archiveCache: cache)
            try expectValue(1, in: first)
            first.classes.removeValue(forKey: "dep/Library")
            try expectValue(1, in: JVMClasspathIndex.load([dependency.path], archiveCache: cache))

            #expect(try writeDependency(value: 2) == originalSize)
            try expectValue(2, in: JVMClasspathIndex.load([dependency.path], archiveCache: cache))
            let changedBytes = try Data(contentsOf: classURL)
            #expect(originalBytes.count == changedBytes.count)
            let changedPlatform = [JVMJDKClasspath.ClassFile(path: classPath, contents: changedBytes)]
            try expectValue(2, in: JVMClasspathIndex.load([], platformClassFiles: changedPlatform, archiveCache: cache))
            try expectValue(1, in: JVMClasspathIndex.load([], platformClassFiles: originalPlatform, archiveCache: cache))
            let wrongPathPlatform = [JVMJDKClasspath.ClassFile(path: "dep/Other.class", contents: originalBytes)]
            do {
                _ = try JVMClasspathIndex.load([], platformClassFiles: wrongPathPlatform, archiveCache: cache)
                Issue.record("Expected platform class path mismatch to fail")
            } catch {}
            try expectValue(1, in: JVMClasspathIndex.load([], platformClassFiles: originalPlatform, archiveCache: cache))

            // The exact ordered archive-classfile key must not alias by bytes alone.
            let platformCache = JVMClasspathArchiveCache()
            let platformDecodes = JVMArchiveCacheCounter()
            let ordered = originalPlatform + changedPlatform
            for files in [ordered, ordered, Array(ordered.reversed()), originalPlatform, changedPlatform] {
                _ = platformCache.loadPlatform(files) { platformDecodes.increment(); return [] }
            }
            #expect(platformDecodes.count == 4)
            _ = platformCache.load(path: classPath, data: originalBytes) { platformDecodes.increment(); return [] }
            #expect(platformDecodes.count == 5)
            _ = platformCache.loadPlatform(originalPlatform) { platformDecodes.increment(); return [] }
            #expect(platformDecodes.count == 5)

            // A cold, shared archive decode must be coalesced by exact bytes.
            // Concurrent callers still get independent per-compilation indexes.
            let data = try Data(contentsOf: dependency)
            let concurrencyCache = JVMClasspathArchiveCache()
            let decodes = JVMArchiveCacheCounter()
            let failures = JVMArchiveCacheCounter()
            let entered = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            let group = DispatchGroup()
            let queue = DispatchQueue(label: "JVMArchiveCacheConcurrent", attributes: .concurrent)
            for _ in 0..<8 {
                group.enter()
                queue.async {
                    defer { group.leave() }
                    do {
                        let classes = try concurrencyCache.load(path: dependency.path, data: data) {
                            decodes.increment()
                            entered.signal()
                            release.wait()
                            return Array(try JVMClasspathIndex.load([dependency.path]).classes.values)
                        }
                        if classes.count != 1 { failures.increment() }
                    } catch { failures.increment() }
                }
            }
            #expect(entered.wait(timeout: .now() + 10) == .success)
            for _ in 0..<8 { release.signal() }
            #expect(group.wait(timeout: .now() + 10) == .success)
            #expect(decodes.count == 1)
            #expect(failures.count == 0)

            // A failed decode must wake waiters and never publish partial data.
            enum DecodeFailure: Error { case deliberate }
            let retryCache = JVMClasspathArchiveCache()
            let attempts = JVMArchiveCacheCounter()
            let rejected = JVMArchiveCacheCounter()
            let failedEntered = DispatchSemaphore(value: 0)
            let failRelease = DispatchSemaphore(value: 0)
            let retryGroup = DispatchGroup()
            retryGroup.enter()
            queue.async {
                defer { retryGroup.leave() }
                do {
                    _ = try retryCache.load(path: "retry", data: data) {
                        attempts.increment()
                        failedEntered.signal()
                        failRelease.wait()
                        throw DecodeFailure.deliberate
                    }
                    failures.increment()
                } catch { rejected.increment() }
            }
            #expect(failedEntered.wait(timeout: .now() + 10) == .success)
            retryGroup.enter()
            queue.async {
                defer { retryGroup.leave() }
                let result = retryCache.load(path: "retry", data: data) {
                    attempts.increment()
                    return []
                }
                if !result.isEmpty { failures.increment() }
            }
            failRelease.signal()
            #expect(retryGroup.wait(timeout: .now() + 10) == .success)
            #expect(rejected.count == 1)
            #expect(attempts.count == 2)
            #expect(failures.count == 0)
            _ = retryCache.load(path: "retry", data: data) { attempts.increment(); return [] }
            #expect(attempts.count == 2)

            // Different bytes at the same path are independent in flight.
            let versions = JVMClasspathArchiveCache()
            let versionsEntered = DispatchSemaphore(value: 0)
            let versionsRelease = DispatchSemaphore(value: 0)
            let versionsGroup = DispatchGroup()
            for version in [Data([1]), Data([2])] {
                versionsGroup.enter()
                queue.async {
                    defer { versionsGroup.leave() }
                    _ = versions.load(path: "version", data: version) {
                        versionsEntered.signal()
                        versionsRelease.wait()
                        return []
                    }
                }
            }
            #expect(versionsEntered.wait(timeout: .now() + 10) == .success)
            #expect(versionsEntered.wait(timeout: .now() + 10) == .success)
            versionsRelease.signal()
            versionsRelease.signal()
            #expect(versionsGroup.wait(timeout: .now() + 10) == .success)

            // Keep the existing bounded LRU behavior.
            let lru = JVMClasspathArchiveCache()
            let loads = JVMArchiveCacheCounter()
            for n in 0..<9 {
                _ = lru.load(path: "entry-\(n)", data: Data([UInt8(n)])) { loads.increment(); return [] }
            }
            #expect(loads.count == 9)
            _ = lru.load(path: "entry-8", data: Data([8])) { loads.increment(); return [] }
            #expect(loads.count == 9)
            _ = lru.load(path: "entry-0", data: Data([0])) { loads.increment(); return [] }
            #expect(loads.count == 10)

            let actualClass = try #require(JVMClasspathIndex.load([dependency.path], archiveCache: cache).classes["dep/Library"])
            let oversizedClasses = Array(repeating: actualClass, count: 32_769)
            let oversized = JVMClasspathArchiveCache()
            let oversizedDecodes = JVMArchiveCacheCounter()
            for _ in 0..<2 {
                let result = oversized.load(path: "oversized", data: Data([0])) {
                    oversizedDecodes.increment()
                    return oversizedClasses
                }
                #expect(result.count == oversizedClasses.count)
            }
            #expect(oversizedDecodes.count == 2)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedExtensionsPreserveOperatorAndInfixModifiers() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            import kotlin.reflect.KProperty

            class State<T>(val value: T)
            class Plain
            fun state(): State<String> = State("ready")
            operator fun <T> State<T>.getValue(receiver: Any?, property: KProperty<*>): T = value
            fun Plain.getValue(receiver: Any?, property: KProperty<*>): String = "plain"
            infix fun <T> State<T>.append(suffix: String): String = value.toString() + suffix
            fun <T> State<T>.appendPlain(suffix: String): String = value.toString() + suffix
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let appSource = """
            import fixture.*
            fun main() {
                val state = state()
                val value by state
                println(value.length)
                println(state append "!")
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", appSource)], classpath: classpath, expected: "5\nready!\n")

            let rejected = """
            import fixture.*
            fun reject() {
                val value by Plain()
                println(state() appendPlain "!")
            }
            """
            let (_, rejectExit, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(rejectExit == 1)
            #expect(errors.filter { $0.severity == .error }.map(\.code).sorted() == ["KSWIFTK-SEMA-0103", "KSWIFTK-SEMA-0307"])
        }
    }
}
#endif
