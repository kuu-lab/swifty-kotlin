@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FileForEachBlockCallbackTests {
    @Test func rejectsAListCallbackInsteadOfInventingAMember() throws {
        _ = try semaContext(from: """
        import java.io.File

        fun invalid(file: File) {
            file.forEachBlock { block: List<Int>, valid: Int ->
                println(valid + block.size)
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0025", containing: "ByteArray")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

@Suite
struct FileForEachLineResolutionTests {
    @Test func resolvesSafeCallsAndAliasedSourceExtension() throws {
        let ctx = try semaContext(from: [
        """
        package sample.io
        class File {
            fun forEachLine(label: String): Int = 7
        }
        """,
        """
        import java.io.File
        import sample.io.File as OtherFile
        import kotlin.io.forEachLine as visitLines
        import kotlin.io.forEachLine

        fun visit(file: File?, action: (String) -> Unit): Unit? =
            file?.forEachLine(action = action)

        fun visitAlias(file: File, action: (String) -> Unit) =
            file.visitLines(action)

        fun lexical(file: OtherFile): Int = file.forEachLine(label = "lexical")
        """,
        ], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var canonicalCount = 0
        var lexicalCount = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let member: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, callRange), let .safeMemberCall(_, name, _, _, callRange):
                (member, range) = (name, callRange)
            default:
                continue
            }
            guard ["forEachLine", "visitLines"].contains(ctx.interner.resolve(member)),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            if chosen.fqName == ["sample", "io", "File", "forEachLine"].map(ctx.interner.intern) {
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                lexicalCount += 1
            } else {
                #expect(chosen.fqName == ["kotlin", "io", "forEachLine"].map(ctx.interner.intern))
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                canonicalCount += 1
            }
        }
        #expect(canonicalCount == 2)
        #expect(lexicalCount == 1)
    }

    @Test func rejectsUnknownActionLabel() throws {
        _ = try semaContext(from: """
        import java.io.File

        fun invalid(file: File, action: (String) -> Unit) {
            file.forEachLine(notAction = action)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0002")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

@Suite
struct FileUseLinesSequenceTests {
    @Test func infersSequenceInputAndPreservesGenericResultAndNullability() throws {
        let ctx = try semaContext(from: """
        import java.io.File

        fun collect(file: File): List<String> = file.useLines { it.toList() }
        fun count(file: File): Int = file.useLines { lines: Sequence<String> -> lines.count() }
        fun first(file: File?): String? = file?.useLines(charset = Charsets.UTF_8) { it.first() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let callee: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, callRange), let .safeMemberCall(_, name, _, _, callRange):
                (callee, range) = (name, callRange)
            default:
                continue
            }
            guard ctx.interner.resolve(callee) == "useLines",
                  !ctx.sourceManager.path(of: range.start.file).contains("__bundled_")
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve) == ["kotlin", "io", "useLines"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let block = try #require(signature.parameterTypes.last)
            guard case let .functionType(callback) = sema.types.kind(of: block),
                  let element = callback.params.first,
                  case let .classType(sequence) = sema.types.kind(of: element)
            else {
                Issue.record("Expected a Sequence callback on the declared File.useLines overload")
                continue
            }
            let sequenceSymbol = try #require(sema.symbols.symbol(sequence.classSymbol))
            #expect(sequenceSymbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
            count += 1
        }
        #expect(count == 3)
    }
}

@Suite
struct ReaderUseLinesResolutionTests {
    @Test func readerAndBufferedReaderUseThePublicSequenceExtension() throws {
        let ctx = try semaContext(from: """
        import java.io.Reader
        import java.io.BufferedReader

        fun count(reader: Reader): Int = reader.useLines { lines: Sequence<String> -> lines.count() }
        fun first(reader: BufferedReader?): String? = reader?.useLines { it.first() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, callRange), let .safeMemberCall(_, callee, _, _, callRange):
                (name, range) = (callee, callRange)
            default:
                continue
            }
            guard ctx.interner.resolve(name) == "useLines",
                  !ctx.sourceManager.path(of: range.start.file).contains("__bundled_")
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "io", "useLines"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the declared Reader receiver")
                continue
            }
            let ownerSymbol = try #require(sema.symbols.symbol(owner.classSymbol))
            #expect(ownerSymbol.fqName.map(ctx.interner.resolve) == ["java", "io", "Reader"])
            count += 1
        }
        #expect(count == 2)
    }
}
