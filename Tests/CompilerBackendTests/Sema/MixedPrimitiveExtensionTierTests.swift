@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MixedPrimitiveExtensionTierTests {
    @Test(arguments: ["bare", "source", "artifact"])
    func inapplicableNominalMemberDoesNotPromoteImportedExtension(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("CharStringPlus.kklib")
        let source = "kotlin/text/CharStringPlus.kt"
        if mode == "artifact" {
            let authored = try #require(BundledStdlib.collectBundledStdlibSources().first {
                $0.path == "__bundled_\(source)"
            })
            let producer = makeCompilationContext(inputs: [], moduleName: "CharStringPlus",
                emit: .library, outputPath: library.path, stdlibOnly: true)
            _ = producer.sourceManager.addFile(path: authored.path, contents: authored.contents, origin: .bundledStdlib)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
        }
        let files = mode == "source" ? [source] : []
        let artifact = mode == "artifact" ? library.path : nil
        let ctx = try semaContext(from: """
        fun direct(c: Char, s: String): Int {
            operator fun Char.plus(other: String): Int = other.length
            return c.plus(s)
        }
        fun safe(c: Char?, s: String): Int? {
            operator fun Char.plus(other: String): Int = other.length
            return c?.plus(other = s)
        }
        fun same(c: Char, s: String): String {
            operator fun Char.plus(other: String): String = "local"
            return c.plus(s)
        }
        fun sameSafe(c: Char?, s: String): String? {
            operator fun Char.plus(other: String): String = "local"
            return c?.plus(s)
        }
        fun nominal(c: Char, n: Int): Char {
            operator fun Char.plus(other: Int): Char = 'x'
            return c.plus(n)
        }
        fun bottom(c: Char, n: Nothing): Char {
            operator fun Char.plus(other: String): String = other
            return c.plus(n)
        }
        """, bundledStdlibFiles: files, stdlibLibraryPath: artifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var local = 0
        var nominal = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            switch expr {
            case let .memberCall(_, n, _, _, _), let .safeMemberCall(_, n, _, _, _):
                name = n
            default:
                continue
            }
            guard ctx.interner.resolve(name) == "plus",
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
            let chosen = try #require(sema.bindings.callBindings[id]?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            if symbol.flags.contains(.localFunction) {
                local += 1
            } else {
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Char", "plus"])
                nominal += 1
            }
        }
        #expect(local == 4)
        #expect(nominal == 2)

        _ = try semaContext(from: "fun ambiguous(i: Int, n: Nothing) = i.plus(n)",
                            expecting: [.error("KSWIFTK-SEMA-0003")],
                            bundledStdlibFiles: files, stdlibLibraryPath: artifact)
    }
}
