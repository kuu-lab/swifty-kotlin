#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

extension JVMBackendTests {
    /// Smallest classfile `JVMClassReader` accepts: ACC_PUBLIC|ACC_SUPER,
    /// superclass java/lang/Object, empty constant-pool members.
    private static func minimalClass(named name: String) -> Data {
        let utf8 = Array(name.utf8)
        let object = Array("java/lang/Object".utf8)
        var bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 45, 0, 5]
        bytes += [1, UInt8(utf8.count >> 8), UInt8(utf8.count & 0xFF)] + utf8
        bytes += [7, 0, 1]
        bytes += [1, UInt8(object.count >> 8), UInt8(object.count & 0xFF)] + object
        bytes += [7, 0, 3]
        bytes += [0, 0x21, 0, 2, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0]
        return Data(bytes)
    }

    @Test
    func parallelClasspathIndexesEverySortedClass() throws {
        try withWorkspace { root in
            // 385 entries split into seven 64-entry batches, so workers each
            // drain more than one batch and results must be reassembled in
            // entry order.
            let entries = (0 ..< 384).map { ("dep/A\($0).class", Self.minimalClass(named: "dep/A\($0)")) }
            let archive = try JVMJarArchive.emit(className: "dep/Z", classFile: Self.minimalClass(named: "dep/Z"), classes: entries)
            let dependency = root.appendingPathComponent("classes.jar")
            try archive.write(to: dependency)
            let shadow = try JVMJarArchive.emit(
                className: "dep/B0",
                classFile: Self.minimalClass(named: "dep/B0"),
                classes: [("dep/A0.class", Self.minimalClass(named: "dep/A0")), ("dep/B1.class", Self.minimalClass(named: "dep/B1"))]
            )
            let shadowPath = root.appendingPathComponent("shadow.jar")
            try shadow.write(to: shadowPath)

            for jobs in [1, 4] {
                let index = try JVMClasspathIndex.load([dependency.path, shadowPath.path], archiveJobs: jobs)
                #expect(index.classes.count == 387)
                #expect(index.classes["dep/A0"] != nil)
                #expect(index.classes["dep/A383"] != nil)
                #expect(index.classes["dep/Z"] != nil)
                #expect(index.classes["dep/B0"] != nil)
                #expect(index.classes["dep/B1"] != nil)
            }
        }
    }

    @Test
    func nominalProjectionKeepsNestedAndSuspendReceiverExposureDistinct() throws {
        try withWorkspace { root in
            let provider = """
                package fixture
                class Outer {
                    fun plain(): String = "outer"
                    suspend fun String?.member(): String = this ?: "member"
                    class Nested {
                        fun plain(): String = "nested"
                        suspend fun String?.nestedMember(): String = this ?: "nestedMember"
                    }
                }
                fun facade(): String = "facade"
                suspend fun String?.top(): String = this ?: "top"
                """
            let source = """
                import fixture.Outer
                import fixture.facade
                fun main() {
                    println(Outer().plain())
                    println(Outer.Nested().plain())
                    println(facade())
                }
                """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("provider.jar")
            let built = try jvmTool("kotlinc", ["Provider.kt", "-d", dependency.path], root: root)
            try #require(built.exitCode == 0, "\(built.stderr)")
            let runtime = try m11Runtime().components(separatedBy: ":")
            let classpath = [dependency.path] + runtime
            let path = root.appendingPathComponent("Consumer.kt").path
            let context = CompilationContext(options: CompilerOptions(moduleName: "Projection", inputs: [path],
                outputPath: root.appendingPathComponent("unused").path, emit: .jvmClass, target: .hostDefault(),
                jvmClasspath: classpath), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
            try JVMPreparationPhase().run(context)
            let imports = try #require(context.jvmImports)
            for (owner, name) in [("fixture/Outer", "member"), ("fixture/Outer$Nested", "nestedMember"), ("fixture/ProviderKt", "top")] {
                let method = try #require(imports.classes[owner]?.methods.first { $0.name == name })
                #expect(method.kotlinSuspendFunction?.receiverIsNullable == true)
            }
            func stub(_ name: String) throws -> String {
                let file = try #require(context.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/fixture/" + name + ".kt"))
                return String(decoding: context.sourceManager.contents(of: file), as: UTF8.self)
            }
            let nominal = try stub("Outer")
            #expect(nominal.components(separatedBy: "fun `plain`").count == 3)
            #expect(!nominal.contains("`member`") && !nominal.contains("`nestedMember`"))
            let facade = try stub("ProviderKt")
            #expect(facade.contains("fun `facade`") && facade.contains("?.`top`"))
            for mode: EmitMode in [.jvmClass, .jvmJar] {
                let name = mode == .jvmClass ? "classes" : "consumer.jar"
                let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Consumer.kt", source)],
                    name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let run = try java(["-Xverify:all", "-cp", ([app.path] + classpath).joined(separator: ":"), "ConsumerKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == "outer\nnested\nfacade\n")
            }
        }
    }

    @Test
    func parallelClasspathReportsFirstSortedClassError() throws {
        try withWorkspace { root in
            let malformed = Data([0xCA, 0xFE, 0xBA, 0xBE])
            let entries = (0 ..< 128).reversed().map { ("dep/A\($0).class", malformed) }
            let archive = try JVMJarArchive.emit(className: "dep/Z", classFile: malformed, classes: entries)
            let dependency = root.appendingPathComponent("malformed.jar")
            try archive.write(to: dependency)

            for jobs in [1, 4] {
                do {
                    _ = try JVMClasspathIndex.load([dependency.path], archiveJobs: jobs)
                    Issue.record("Expected malformed classfile to fail with \(jobs) workers")
                } catch let error as JVMFrontendError {
                    #expect(error.message.hasPrefix("Cannot read JVM class dep/A0.class at offset"))
                }
            }
        }
    }
    @Test
    func orderedPhysicalAcquisitionPreservesMixedTierWinnersAndProjection() throws {
        try withWorkspace { root in
            func compile(_ label: String, rows: [(String, Int)]) throws -> URL {
                let directory = root.appendingPathComponent(label, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let sources = try rows.map { name, value in
                    let path = directory.appendingPathComponent(name + ".java")
                    try """
                        package dep;
                        public final class \(name) {
                            public static final int VALUE = \(value);
                            public static int marker\(value)() { return VALUE; }
                            static int packageOnly() { return VALUE; }
                        }
                        """.write(to: path, atomically: true, encoding: .utf8)
                    return path.path
                }
                let result = try jvmTool("javac", ["--release", "8", "-d", directory.path] + sources, root: directory)
                try #require(result.exitCode == 0, "\(result.stderr)")
                return directory
            }
            func row(_ directory: URL, _ name: String) throws -> (String, Data) {
                let path = "dep/" + name + ".class"
                return (path, try Data(contentsOf: directory.appendingPathComponent(path)))
            }
            func archive(_ label: String, _ directory: URL, _ names: [String]) throws -> URL {
                let path = root.appendingPathComponent(label + ".jar")
                let shared = try row(directory, "Shared")
                let entries = try names.map { try row(directory, $0) }
                try JVMJarArchive.emit(className: "dep/Shared", classFile: shared.1, classes: entries).write(to: path)
                return path
            }
            let platform = try compile("platform", rows: [("Shared", 10), ("PlatformOnly", 11)])
            let directory = try compile("directory", rows: [("Shared", 20), ("DirectoryOnly", 21)])
            let first = try compile("first", rows: [("Shared", 30), ("ArchiveWinner", 31), ("FirstOnly", 32)])
            let second = try compile("second", rows: [("Shared", 40), ("ArchiveWinner", 41), ("SecondOnly", 42)])
            let fallback = try compile("fallback", rows: [("Shared", 50), ("FallbackWinner", 51), ("EagerOnly", 52)])
            let lazyFallback = try compile("lazyFallback", rows: [("FallbackWinner", 61), ("LazyOnly", 62)])
            let firstArchive = try archive("first", first, ["ArchiveWinner", "FirstOnly"])
            let secondArchive = try archive("second", second, ["ArchiveWinner", "SecondOnly"])
            let platformRows = try [row(platform, "Shared"), row(platform, "PlatformOnly"), row(directory, "Shared")]
            let platformFiles = platformRows.map { JVMJDKClasspath.ClassFile(path: $0.0, contents: $0.1) }
            let eagerRows = try ["Shared", "FallbackWinner", "EagerOnly"].map { try row(fallback, $0) }
            let lazyRows = try ["FallbackWinner", "LazyOnly"].map { try row(lazyFallback, $0) }
            let paths = [directory.path, firstArchive.path, secondArchive.path]
            let expected = ["Shared": 10, "PlatformOnly": 11, "DirectoryOnly": 21, "ArchiveWinner": 31,
                            "FirstOnly": 32, "SecondOnly": 42, "FallbackWinner": 51, "EagerOnly": 52, "LazyOnly": 62]
            let explicitLazy = Set(["Shared", "PlatformOnly", "ArchiveWinner", "FirstOnly", "LazyOnly"].map { "dep/" + $0 })
            let cache = JVMClasspathArchiveCache()
            func expectIdentity(_ index: JVMClasspathIndex, name: String, value: Int, packageVisible: Bool = false) throws {
                let raw = try #require(index.hierarchyClassInfo("dep/" + name))
                let projected = try #require(index.classes["dep/" + name])
                for info in [raw, projected] {
                    let field = try #require(info.fields.first { $0.name == "VALUE" })
                    guard case let .int(actual)? = field.constantValue else {
                        Issue.record("Expected actual ConstantValue"); return
                    }
                    #expect(actual == Int32(value))
                    #expect(info.methods.contains { $0.name == "marker\(value)" && $0.descriptor == "()I" })
                }
                #expect(raw.methods.contains { $0.name == "packageOnly" && $0.isPackagePrivate })
                #expect(projected.methods.contains { $0.name == "packageOnly" } == packageVisible)
            }
            for (jobs, reuseCache) in [(1, false), (1, true), (4, true), (4, false)] {
                let index = try JVMClasspathIndex.load(paths, lazilyInjecting: [firstArchive.path],
                    platformClassFiles: platformFiles, fallbackClassFiles: eagerRows, lazyFallbackClassFiles: lazyRows,
                    automaticLazyClasspathMemberLimit: Int.max, archiveJobs: jobs, archiveCache: reuseCache ? cache : nil)
                #expect(Set(index.classes.keys) == Set(expected.keys.map { "dep/" + $0 }))
                #expect(Set(index.hierarchyClassInfos(matching: { _ in true }).map(\.name)) == Set(index.classes.keys))
                #expect(index.lazyClassNames == explicitLazy)
                #expect(index.fallbackClassFiles.map { $0.0 } == [eagerRows[1].0, eagerRows[2].0, lazyRows[1].0])
                #expect(index.fallbackClassFiles.map { $0.1 } == [eagerRows[1].1, eagerRows[2].1, lazyRows[1].1])
                for (name, value) in expected { try expectIdentity(index, name: name, value: value) }
            }
            for (ordered, winner) in [([firstArchive.path, secondArchive.path], 31), ([secondArchive.path, firstArchive.path], 41)] {
                let index = try JVMClasspathIndex.load(ordered, archiveCache: cache)
                try expectIdentity(index, name: "ArchiveWinner", value: winner)
            }
            let auto = try JVMClasspathIndex.load(paths, lazilyInjecting: [firstArchive.path],
                platformClassFiles: platformFiles, fallbackClassFiles: eagerRows, lazyFallbackClassFiles: lazyRows,
                sourcePackages: ["dep"], automaticLazyClasspathMemberLimit: 1, archiveJobs: 4, archiveCache: cache)
            #expect(auto.lazyClassNames == Set(auto.classes.keys).subtracting(["dep/FallbackWinner", "dep/EagerOnly"]))
            for (name, value) in expected { try expectIdentity(auto, name: name, value: value, packageVisible: true) }
        }
    }

}
#endif
