@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension BundledDeclarationIndexTests {
    @Test(arguments: ["joinTo", "joinToString"])
    func joinTransformAliasesRequireAnExactSourceSignature(name: String) throws {
        let context = try joinTransformContext("fun anchor() {}")
        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let types = sema.types
        let source = try #require(context.symbol("kotlin.collections." + name))
        let signature = try #require(symbols.functionSignature(for: source))
        let receiver = try #require(signature.receiverType)
        let owner = try #require(resolveClassTypeSymbol(receiver, sema: sema)?.symbol)
        let member = context.interner.intern(name)
        let link = "linked_" + name
        symbols.setExternalLinkName(link, for: source)
        let alias = symbols.define(
            kind: .function, name: member, fqName: owner.fqName + [member],
            declSite: nil, visibility: .public, flags: [.synthetic, .extensionMemberAlias]
        )
        symbols.setParentSymbol(owner.id, for: alias)
        let mapper = context.interner.intern("mapper")
        let renamed = symbols.define(
            kind: .valueParameter, name: mapper, fqName: owner.fqName + [member, mapper],
            declSite: nil, visibility: .private
        )
        let arity = name == "joinTo" ? 3 : 2
        try #require(signature.parameterTypes.count == arity)
        try #require(signature.valueParameterSymbols.count == arity)
        try #require(signature.valueParameterHasDefaultValues.count == arity)
        try #require(signature.valueParameterIsVararg.count == arity)
        try #require(!signature.typeParameterUpperBoundsList.isEmpty)
        let transform = arity - 1
        let separator = transform - 1
        for shape in ["exact", "receiver", "result", "callback", "label", "default", "vararg", "bound", "link"] {
            var parameters = signature.parameterTypes
            var names = signature.valueParameterSymbols
            var defaults = signature.valueParameterHasDefaultValues
            var varargs = signature.valueParameterIsVararg
            var bounds = signature.typeParameterUpperBoundsList
            if shape == "callback" { parameters[transform] = types.makeNullable(parameters[transform]) }
            if shape == "label" { names[transform] = renamed }
            if shape == "default" { defaults[separator] = false }
            if shape == "vararg" { varargs[separator] = true }
            if shape == "bound" { bounds[0] = [types.stringType] }
            let candidate = FunctionSignature(
                receiverType: shape == "receiver" ? types.makeNullable(receiver) : receiver,
                parameterTypes: parameters,
                returnType: shape == "result" ? types.intType : signature.returnType,
                canThrow: signature.canThrow,
                valueParameterSymbols: names,
                valueParameterUnsafeVarianceTypeParameterSymbols: signature.valueParameterUnsafeVarianceTypeParameterSymbols,
                valueParameterHasDefaultValues: defaults,
                valueParameterIsVararg: varargs,
                valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn,
                typeParameterSymbols: signature.typeParameterSymbols,
                typeParameterUpperBoundsList: bounds
            )
            #expect((candidate == signature) == (shape == "exact" || shape == "link"), "\(shape)")
            symbols.setFunctionSignature(candidate, for: alias)
            symbols.setExternalLinkName(shape == "link" ? "other" : link, for: alias)
            let diagnostics = DiagnosticEngine()
            sema.bundledIndex.warnSyntheticOverlaps(
                symbols: symbols, types: types, diagnostics: diagnostics,
                interner: context.interner, sourceManager: context.sourceManager
            )
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
            #expect(warnings.count == (shape == "exact" ? 0 : 1), "\(shape): \(warnings)")
        }
    }

    @Test
    func joinTransformsBindNamedArgumentsAndRespectLexicalVarargs() throws {
        let context = try joinTransformContext("""
        fun <A : Buffer> into(xs: Iterable<Int>, out: A, f: (Int) -> String): A =
            xs.joinTo(out, transform = f)
        fun named(xs: Iterable<Int>, f: (Int) -> String): String =
            xs.joinToString(transform = f, separator = "|")
        fun local(xs: Iterable<Int>): Int {
            fun Iterable<Int>.joinToString(vararg flags: Int, transform: (Int) -> Int): Int = transform(flags.size)
            return xs.joinToString(1, 2, transform = { it })
        }
        """)
        let sema = try #require(context.sema)
        let join = try #require(context.symbol("kotlin.collections.joinTo"))
        let string = try #require(context.symbol("kotlin.collections.joinToString"))
        let calls = sema.bindings.callBindings.values
        #expect(calls.filter { $0.chosenCallee == join }.map(\.parameterMapping) == [[0: 0, 1: 2]])
        #expect(calls.filter { $0.chosenCallee == string }.map(\.parameterMapping) == [[0: 1, 1: 0]])
        let local = calls.filter { sema.symbols.symbol($0.chosenCallee)?.flags.contains(.localFunction) == true }
        #expect(local.map(\.parameterMapping) == [[0: 0, 1: 0, 2: 1]])
    }

    @Test
    func joinTransformsRejectInvalidArgumentsAndBufferBounds() throws {
        _ = try semaContext(from: [joinTransformDeclarations, """
        fun wrong(xs: Iterable<Int>, f: (String) -> String) = xs.joinToString(transform = f)
        fun label(xs: Iterable<Int>) = xs.joinToString(mapper = { "x" })
        fun extra(xs: Iterable<Int>) = xs.joinToString("", { "x" }, 1)
        fun bound(xs: Iterable<Int>) = xs.joinTo(1, transform = { "x" })
        fun missing(xs: Iterable<Int>) = xs.joinTo(transform = { "x" })
        """], expecting: [
            .error("KSWIFTK-TYPE-0001", containing: "String"),
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload", count: 2),
            .error("KSWIFTK-SEMA-BOUND", containing: "upper bound"),
            .error("KSWIFTK-SEMA-0480", containing: "buffer"),
        ], includeStdlib: false)
    }

    private var joinTransformDeclarations: String {
        """
        package kotlin.collections
        interface Buffer
        fun <T : Any, A : Buffer> Iterable<T>.joinTo(
            buffer: A, separator: String = ", ", transform: (T) -> String
        ): A = buffer
        fun <T : Any> Iterable<T>.joinToString(
            separator: String = ", ", transform: (T) -> String
        ): String = separator
        """
    }

    private func joinTransformContext(_ source: String) throws -> CompilationContext {
        let context = makeContextFromSource(source)
        _ = context.sourceManager.addFile(path: "Joins.kt", contents: Data(joinTransformDeclarations.utf8), origin: .bundledStdlib)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-0102").isEmpty)
        return context
    }
}
