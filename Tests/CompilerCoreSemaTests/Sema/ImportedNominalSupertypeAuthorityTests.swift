#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedNominalSupertypeAuthorityTests {
    @Test
    func freshProjectLibraryRetainsGenericSupertypeArgumentsInBothStores() throws {
        let producer = """
        package hierarchy
        interface Transform<in T, out R> {
            fun apply(value: T): R
        }
        interface Converter<T> : Transform<T, T?>
        interface FunctionConverter<T> : (T) -> T?
        interface Unused<T> : Transform<T, T?>
        """
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("Producer.kt")
        let artifact = directory.appendingPathComponent("Hierarchy.kklib")
        try producer.write(to: input, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "Hierarchy",
            inputs: [input.path],
            outputPath: artifact.path,
            emit: .library,
            target: defaultTargetTriple(),
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        let result = CompilerDriver().runForTesting(options: options)
        try #require(result.exitCode == 0, "\(result.diagnostics)")
        let consumer = directory.appendingPathComponent("Consumer.kt")
        try """
        import hierarchy.Converter
        import hierarchy.FunctionConverter
        import hierarchy.Transform
        fun convert(value: Converter<Int>): Transform<Int, Int?> = value
        fun invoke(value: FunctionConverter<Int>): Int? = value(1)
        """.write(to: consumer, atomically: true, encoding: .utf8)
        let context = makeCompilationContext(
            inputs: [consumer.path], searchPaths: [artifact.path], includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.errorDiagnostics)")
        let sema = try #require(context.sema)

        func lookup(_ path: [String]) throws -> SymbolID {
            try #require(sema.symbols.lookupNominal(fqName: path.map(context.interner.intern)))
        }
        let unused = try #require(sema.symbols.lookup(fqName: ["hierarchy", "Unused"].map(context.interner.intern)))
        #expect(sema.symbols.isUnmaterializedImportedShell(unused))
        for (childName, parentPath, projected) in [
            ("Converter", ["hierarchy", "Transform"], false),
            ("FunctionConverter", ["kotlin", "Function", "Function1"], true),
        ] {
            let child = try lookup(["hierarchy", childName])
            let parent = try lookup(parentPath)
            let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: child).first)
            let inputType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            let resultType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
            let expected: [TypeArg] = projected
                ? [.in(inputType), .out(resultType)] : [.invariant(inputType), .invariant(resultType)]
            #expect(sema.symbols.directSupertypes(for: child).contains(parent))
            #expect(sema.types.directNominalSupertypes(for: child).contains(parent))
            #expect(sema.types.nominalSupertypeTypeArgs(for: child, supertype: parent) == expected)
            #expect(sema.symbols.supertypeTypeArgs(for: child, supertype: parent) == expected)
        }
        #expect(sema.symbols.isUnmaterializedImportedShell(unused))
    }
}
#endif
