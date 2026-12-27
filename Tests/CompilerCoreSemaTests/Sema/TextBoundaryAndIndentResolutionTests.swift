import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache

@Suite
struct StringIndentResolutionTests {
    @Test
    func trimMarginChecksArgumentTypeLabelAndTypeArity() throws {
        let path = "indent-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        fun nullableArgument(s: String, prefix: String?): String = s.trimMargin(prefix)
        fun wrongLabel(s: String): String = s.trimMargin(unknown = "!")
        fun unsupportedTypeArgument(s: String): String = s.trimMargin<Int>()
        """.utf8))
        _ = manager.addFile(path: "__bundled_kotlin/text/StringIndent.kt", contents: Data("""
        package kotlin.text
        fun String.trimMargin(marginPrefix: String = "|"): String = this
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringIndentResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002"])
    }
}

@Suite(.serialized)
struct TextBoundaryOverloadTests {
    @Test
    func artifactPaddingTrimmingAndCommonAffixesUseExactOverloads() throws {
        let source = """
        package golden.sema

        private class CustomCharSequence(private val value: String) : CharSequence {
            override val length: Int
                get() = value.length

            override fun get(index: Int): Char = value[index]

            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
                value.substring(startIndex, endIndex)
        }

        fun charSequenceCommonPrefix(value: CharSequence, other: CharSequence): String =
            value.commonPrefixWith(other)

        fun charSequenceCommonPrefixIgnoreCase(value: CharSequence, other: CharSequence): String =
            value.commonPrefixWith(other, true)

        fun charSequenceCommonSuffix(value: CharSequence, other: CharSequence): String =
            value.commonSuffixWith(other)

        fun charSequenceCommonSuffixIgnoreCase(value: CharSequence, other: CharSequence): String =
            value.commonSuffixWith(other, true)

        fun stringBuilderCommonPrefix(): String {
            val value: CharSequence = StringBuilder("prefix-日本語")
            return value.commonPrefixWith(StringBuilder("prefix-日本"))
        }

        fun customCharSequenceCommonSuffix(): String {
            val value: CharSequence = CustomCharSequence("customValue")
            return value.commonSuffixWith(CustomCharSequence("otherVALUE"), true)
        }

        fun charSequencePadStart(source: CharSequence, length: Int, padChar: Char): CharSequence =
            source.padStart(length, padChar)

        fun charSequencePadStartDefault(source: CharSequence, length: Int): CharSequence =
            source.padStart(length)

        fun charSequencePadEnd(source: CharSequence, length: Int, padChar: Char): CharSequence =
            source.padEnd(length, padChar)

        fun charSequencePadEndDefault(source: CharSequence, length: Int): CharSequence =
            source.padEnd(length)

        fun stringPadStart(source: String, length: Int, padChar: Char): String =
            source.padStart(length, padChar)

        fun stringPadEnd(source: String, length: Int, padChar: Char): String =
            source.padEnd(length, padChar)

        fun trims(source: CharSequence, predicate: (Char) -> Boolean) {
            val a: CharSequence = source.trim()
            val b: CharSequence = source.trim('x')
            val c: CharSequence = source.trim(predicate)
            val d: CharSequence = source.trimStart()
            val e: CharSequence = source.trimStart('x')
            val f: CharSequence = source.trimStart(predicate)
            val g: CharSequence = source.trimEnd()
            val h: CharSequence = source.trimEnd('x')
            val i: CharSequence = source.trimEnd(predicate)
        }
        """
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let charSequence = try #require(ctx.symbol("kotlin.CharSequence"))
        let sequence = sema.types.make(.classType(ClassType(classSymbol: charSequence, args: [], nullability: .nonNull)))
        let string = sema.types.stringType
        let int = sema.types.intType
        let char = sema.types.charType
        let bool = sema.types.booleanType

        struct Shape {
            let receiver: TypeID
            let result: TypeID
            let labels: [String]
            let parameters: [TypeID]
            let defaults: [Bool]
            let varargs: [Bool]
        }

        func verify(_ name: String, _ shapes: [Shape]) throws {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == shapes.count)
            for (call, expected) in zip(calls, shapes) {
                let target = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let declaration = try #require(sema.symbols.symbol(target))
                let signature = try #require(sema.symbols.functionSignature(for: target))
                #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "text", name])
                #expect(signature.receiverType == expected.receiver)
                #expect(signature.returnType == expected.result)
                #expect(sema.bindings.exprType(for: call) == expected.result)
                #expect(signature.parameterTypes == expected.parameters)
                #expect(signature.valueParameterHasDefaultValues == expected.defaults)
                #expect(signature.valueParameterIsVararg == expected.varargs)
                #expect(signature.valueParameterSymbols.compactMap { parameter in
                    sema.symbols.symbol(parameter).map { ctx.interner.resolve($0.name) }
                } == expected.labels)
            }
        }

        let affix = Shape(receiver: sequence, result: string, labels: ["other", "ignoreCase"],
                          parameters: [sequence, bool], defaults: [false, true], varargs: [false, false])
        try verify("commonPrefixWith", Array(repeating: affix, count: 3))
        try verify("commonSuffixWith", Array(repeating: affix, count: 3))

        let padding = [sequence, sequence, string].map { receiver in
            Shape(receiver: receiver, result: receiver, labels: ["length", "padChar"],
                  parameters: [int, char], defaults: [false, true], varargs: [false, false])
        }
        try verify("padStart", padding)
        try verify("padEnd", padding)

        let predicate = sema.types.make(.functionType(FunctionType(params: [char], returnType: bool)))
        let trimming = [
            Shape(receiver: sequence, result: sequence, labels: [], parameters: [], defaults: [], varargs: []),
            Shape(receiver: sequence, result: sequence, labels: ["chars"],
                  parameters: [char], defaults: [false], varargs: [true]),
            Shape(receiver: sequence, result: sequence, labels: ["predicate"],
                  parameters: [predicate], defaults: [false], varargs: [false]),
        ]
        for name in ["trim", "trimStart", "trimEnd"] {
            try verify(name, trimming)
        }
    }
}
