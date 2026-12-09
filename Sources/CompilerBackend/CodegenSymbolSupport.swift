import Foundation

import CompilerCore

struct CodegenStackTraceFunctionMetadata {
    let className: String
    let methodName: String
    let initialFileName: String
    let initialLine: Int
}

enum CodegenSymbolSupport {
    static func fileFacadeNames(from ast: ASTModule?) -> [Int32: String] {
        guard let ast else {
            return [:]
        }
        return ast.files.reduce(into: [:]) { partial, file in
            guard let name = fileFacadeName(for: file) else {
                return
            }
            partial[file.fileID.rawValue] = name
        }
    }

    static func fileFacadeName(for file: ASTFile) -> String? {
        let arguments = file.annotations.compactMap { annotation -> String? in
            guard annotation.useSiteTarget == "file",
                  KnownCompilerAnnotation.jvmName.matches(annotation.name)
            else { return nil }
            return annotation.arguments.first
        }
        return selectNativeJvmNameWithLean(arguments: arguments)
    }

    static func cFunctionSymbol(
        for function: KIRFunction,
        interner: StringInterner,
        moduleName: String = "main",
        symbols: SymbolTable? = nil,
        fileFacadeNamesByFileID: [Int32: String] = [:]
    ) -> String {
        let facade = function.sourceRange.flatMap { fileFacadeNamesByFileID[$0.start.file.rawValue] }
        let fqName = symbols?.symbol(function.symbol)?.fqName.map(interner.resolve) ?? []
        return renderNativeCFunctionSymbolWithLean(
            id: function.symbol.rawValue,
            declaredName: interner.resolve(function.name),
            jvmName: jvmFunctionName(for: function, symbols: symbols),
            facade: facade,
            namespace: [moduleName] + fqName
        )
    }

    static func stackTraceMetadata(
        for function: KIRFunction,
        interner: StringInterner,
        symbols: SymbolTable?,
        sourceManager: SourceManager?,
        fileFacadeNamesByFileID: [Int32: String]
    ) -> CodegenStackTraceFunctionMetadata {
        let symbol = symbols?.symbol(function.symbol)
        let methodName: String
        if symbol?.kind == .constructor {
            methodName = "<init>"
        } else {
            methodName = jvmFunctionName(for: function, symbols: symbols)
                ?? symbol.map { interner.resolve($0.name) }
                ?? interner.resolve(function.name)
        }

        var packageName: String?
        var ownerName: String?
        if let symbols, let symbol {
            var parent = symbols.parentSymbolIfKnown(for: symbol.id)
            while let parentID = parent, let parentSymbol = symbols.symbol(parentID) {
                switch parentSymbol.kind {
                case .class, .interface, .enumClass, .object:
                    if !symbol.flags.contains(.extensionMemberAlias) {
                        ownerName = parentSymbol.fqName.map(interner.resolve).joined(separator: ".")
                    }
                case .package:
                    packageName = parentSymbol.fqName.map(interner.resolve).joined(separator: ".")
                default:
                    break
                }
                if ownerName != nil || packageName != nil {
                    break
                }
                parent = symbols.parentSymbolIfKnown(for: parentID)
            }
            if packageName == nil,
               ownerName == nil,
               !symbol.flags.contains(.localFunction),
               !symbol.flags.contains(.extensionMemberAlias),
               symbol.fqName.count > 1
            {
                packageName = symbol.fqName.dropLast().map(interner.resolve).joined(separator: ".")
            }
        }

        let sourceFileID = function.sourceRange?.start.file.rawValue
        let filePath = sourceFileID.flatMap { rawValue in
            sourceManager?.path(of: FileID(rawValue: rawValue))
        }
        let fileName = filePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Unknown Source"

        let className: String
        if let ownerName, !ownerName.isEmpty {
            className = ownerName
        } else {
            let facadeName: String
            if let sourceFileID, let explicitFacade = fileFacadeNamesByFileID[sourceFileID], !explicitFacade.isEmpty {
                facadeName = explicitFacade
            } else if fileName != "Unknown Source" {
                facadeName = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent + "Kt"
            } else {
                facadeName = "UnknownKt"
            }
            className = [packageName, facadeName]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: ".")
        }

        let initialLocation = function.sourceRange.flatMap { range in
            sourceManager?.lineColumn(of: range.start)
        }
        return CodegenStackTraceFunctionMetadata(
            className: className.isEmpty ? "main.UnknownKt" : className,
            methodName: methodName,
            initialFileName: fileName,
            initialLine: initialLocation?.line ?? 0
        )
    }

    private static func jvmFunctionName(
        for function: KIRFunction,
        symbols: SymbolTable?
    ) -> String? {
        guard let symbols else { return nil }
        let arguments = symbols.annotations(for: function.symbol).compactMap { annotation -> String? in
            guard KnownCompilerAnnotation.jvmName.matches(annotation.annotationFQName) else { return nil }
            return annotation.arguments.first
        }
        return selectNativeJvmNameWithLean(arguments: arguments)
    }
}
