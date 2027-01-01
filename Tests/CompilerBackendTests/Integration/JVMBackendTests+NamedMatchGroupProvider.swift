#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func namedMatchGroupsUseDeclaredJvmInterface(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package groupconsumer
                import kotlin.text.get
                fun viaBase(groups: MatchGroupCollection, name: String): MatchGroup? = groups[name]
                fun viaNamed(groups: MatchNamedGroupCollection, name: String): MatchGroup? = groups[name]
                class Local { operator fun get(name: String): String = "local:" + name }
                fun localName(value: Local): String = value["test"]
                """
            let oracle = """
                import groupconsumer.*
                import kotlin.text.get
                class Plain : AbstractCollection<MatchGroup?>(), MatchGroupCollection {
                    override val size: Int get() = 1
                    override fun iterator(): Iterator<MatchGroup?> = listOf(MatchGroup("p", 0..0)).iterator()
                    override fun get(index: Int): MatchGroup? = if (index == 0) MatchGroup("p", 0..0) else null
                }
                class Named : AbstractCollection<MatchGroup?>(), MatchNamedGroupCollection {
                    override val size: Int get() = 1
                    val stored = MatchGroup("custom", 3..8)
                    override fun iterator(): Iterator<MatchGroup?> = listOf(stored).iterator()
                    override fun get(index: Int): MatchGroup? = if (index == 0) stored else null
                    override fun get(name: String): MatchGroup? = if (name == "value") stored else null
                }
                fun main() {
                    val groups = Regex("(?<letters>[a-z]+)(?<digits>[0-9]+)?").matchEntire("abc")!!.groups
                    println(viaBase(groups, "letters")?.value)
                    println(viaBase(groups, "letters")?.range)
                    println(viaBase(groups, "digits") == null)
                    println(groups[0]?.value)
                    try { viaBase(groups, "missing"); println("unexpected") }
                    catch (e: IllegalArgumentException) { println("missing") }
                    val plain: MatchGroupCollection = Plain()
                    println(plain[0]?.value)
                    try { viaBase(plain, "letters"); println("unexpected") }
                    catch (e: UnsupportedOperationException) { println(e.message) }
                    val named = Named()
                    val ordinary: MatchGroupCollection = named
                    println(viaNamed(named, "value") === named.stored)
                    println(viaBase(ordinary, "value") === named.stored)
                    println(viaBase(ordinary, "other") == null)
                    println(ordinary[0] === named.stored)
                    println(groups is MatchNamedGroupCollection)
                    println(viaNamed(groups as MatchNamedGroupCollection, "letters")?.value)
                    println(localName(Local()))
                }
                """
            let expected = "abc\n0..2\ntrue\nabc\nmissing\np\nRetrieving groups by name is not supported on this platform.\ntrue\ntrue\ntrue\ntrue\ntrue\nabc\nlocal:test\n"
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-cp", runtime.joined(separator: ":"), "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let app = root.appendingPathComponent("oracle.jar")
            let appBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", app.path], root: root)
            try #require(appBuild.exitCode == 0, "\(appBuild.stderr)")
            for classpath in [runtime, [ownStdlib.path]] {
                let cp = ([reference.path, app.path] + classpath).joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
            }
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "groups-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "groupconsumer.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("InterfaceMethod kotlin/text/MatchNamedGroupCollection.get:(Ljava/lang/String;)Lkotlin/text/MatchGroup;"))
                #expect(listing.stdout.contains("Method kotlin/text/jdk8/RegexExtensionsJDK8Kt.get:(Lkotlin/text/MatchGroupCollection;Ljava/lang/String;)Lkotlin/text/MatchGroup;"))
            }
        }
    }
}
#endif
