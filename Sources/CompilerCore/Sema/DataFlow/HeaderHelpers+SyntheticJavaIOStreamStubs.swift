import RuntimeABI

/// One declaration inventory for OutputStream virtual slots, bootstrap/source
/// ownership, and the KIR bridge gate. Buffered members are not virtual slots.
enum OutputStreamMemberContract {
    enum MemberType {
        case int, unit, string, bytes, list, output
    }

    typealias Row = (name: String, link: String, parameters: [(String, MemberType)],
                     result: MemberType, isOpen: Bool, isOverride: Bool, isFinal: Bool)

    static func virtual(_ slot: RuntimeOutputStreamVTableSlot) -> Row {
        let link = slot.rootBridgeLinkName
        switch slot {
        case .description:
            return ("toString", link, [], .string, true, true, false)
        case .writeByte:
            return ("write", link, [("value", .int)], .unit, true, false, false)
        case .writeList:
            return ("write", link, [("buffer", .list)], .unit, true, false, false)
        case .writeByteArray:
            return ("write", link, [("buffer", .bytes)], .unit, true, false, false)
        case .writeRange:
            return ("write", link, [("buffer", .bytes), ("offset", .int), ("length", .int)], .unit, true, false, false)
        case .flush:
            return ("flush", link, [], .unit, true, false, false)
        case .close:
            return ("close", link, [], .unit, true, true, false)
        }
    }
}

/// One declaration inventory for InputStream virtual slots, bootstrap/source
/// ownership, and the KIR bridge gate. Description and buffering are final.
enum InputStreamMemberContract {
    enum MemberType {
        case int, unit, boolean, string, bytes, list, buffered
    }

    typealias Row = (name: String, link: String, parameters: [(String, MemberType)],
                     result: MemberType, isOpen: Bool, isOverride: Bool, isFinal: Bool)

    static func virtual(_ slot: RuntimeInputStreamVTableSlot) -> Row {
        let link = slot.bridgeLinkName
        switch slot {
        case .read:
            return ("read", link, [], .int, true, false, false)
        case .available:
            return ("available", link, [], .int, true, false, false)
        case .skip:
            return ("skip", link, [("count", .int)], .int, true, false, false)
        case .readList:
            return ("read", link, [("buffer", .list)], .int, true, false, false)
        case .readByteArray:
            return ("read", link, [("buffer", .bytes)], .int, true, false, false)
        case .readRange:
            return ("read", link, [("buffer", .bytes), ("offset", .int), ("length", .int)], .int, true, false, false)
        case .readAllBytes:
            return ("readBytes", link, [], .bytes, true, false, false)
        case .mark:
            return ("mark", link, [("readLimit", .int)], .unit, true, false, false)
        case .reset:
            return ("reset", link, [], .unit, true, false, false)
        case .markSupported:
            return ("markSupported", link, [], .boolean, true, false, false)
        case .close:
            return ("close", link, [], .unit, true, true, false)
        }
    }
}

extension DataFlowSemaPhase {

    func registerSyntheticSystemMember(
        ownerSymbol: SymbolID,
        ownerType: TypeID,
        name: String,
        externalLinkName: String,
        returnType: TypeID,
        parameters: [(name: String, type: TypeID)],
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        guard let ownerInfo = symbols.symbol(ownerSymbol) else {
            return
        }
        registerSyntheticFunctionStub(
            named: name,
            ownerFQName: ownerInfo.fqName,
            parentSymbol: ownerSymbol,
            receiverType: ownerType,
            parameters: syntheticFunctionParameters(parameters),
            returnType: returnType,
            externalLinkName: externalLinkName,
            matchReturnType: true,
            symbols: symbols,
            interner: interner
        )
    }

    func registerSyntheticTopLevelFunction(
        named name: String,
        packageFQName: [InternedString],
        parameters: [(name: String, type: TypeID)],
        returnType: TypeID,
        externalLinkName: String,
        annotations: [MetadataAnnotationRecord] = [],
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let functionFQName = packageFQName + [interner.intern(name)]
        if symbols.deferWorkUntilImportedMemberMaterializes(at: functionFQName, work: { [self] in
            registerSyntheticTopLevelFunction(
                named: name,
                packageFQName: packageFQName,
                parameters: parameters,
                returnType: returnType,
                externalLinkName: externalLinkName,
                annotations: annotations,
                symbols: symbols,
                interner: interner
            )
        }) {
            return
        }
        _ = registerSyntheticFunctionStub(
            named: name,
            ownerFQName: packageFQName,
            parentSymbol: symbols.lookup(fqName: packageFQName),
            parameters: syntheticFunctionParameters(parameters),
            returnType: returnType,
            externalLinkName: externalLinkName,
            annotations: annotations,
            matchReturnType: true,
            symbols: symbols,
            interner: interner
        )
    }

    func registerSyntheticJavaIOStreamStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        isJVMTarget: Bool,
        isWasmTarget: Bool,
        bundledIndex: BundledDeclarationIndex,
        jvmImports: (any JVMSemaClasspathAttachment)?
    ) {
        let javaIOPkg = ensurePackage(path: ["java", "io"], symbols: symbols, interner: interner)
        let javaIOCloseableSymbol = ensureJavaIOCloseableCompatibilityAnchor(
            symbols: symbols,
            interner: interner
        )
        let autoCloseable = ["java", "lang", "AutoCloseable"].map(interner.intern)
        if !bundledIndex.containsNominal(fqName: autoCloseable) {
            _ = ensureJavaLangAutoCloseableCompatibilityAnchor(
                symbols: symbols,
                interner: interner
            )
        }
        let javaIOPkgSymbol = symbols.lookup(fqName: javaIOPkg)

        func declareClass(
            named name: String, in packageFQName: [InternedString], parent: SymbolID?
        ) -> (SymbolID, TypeID) {
            let symbol = ensureClassSymbol(
                named: name, in: packageFQName, symbols: symbols, interner: interner
            )
            if let parent {
                symbols.setParentSymbol(parent, for: symbol)
            }
            let type = nominalType(symbol, types: types)
            symbols.setPropertyType(type, for: symbol)
            return (symbol, type)
        }

        let (fileSymbol, fileType) = declareClass(
            named: "File", in: javaIOPkg, parent: javaIOPkgSymbol
        )
        let hasSourceBackedFileContract = symbols.symbol(fileSymbol).map { symbol in
            symbol.declSite != nil || !symbol.flags.contains(.synthetic)
        } ?? false

        let listSymbol = resolveListSymbol(symbols: symbols, interner: interner)
        if listSymbol == nil {
            assertionFailure("kotlin.collections.List symbol not found; java.io stream stubs will use Any as fallback")
        }

        let listOfStringType: TypeID = if let listSym = listSymbol {
            types.make(.classType(ClassType(
                classSymbol: listSym,
                args: [.out(types.stringType)],
                nullability: .nonNull
            )))
        } else {
            types.anyType
        }

        let stringToUnitType = types.make(.functionType(FunctionType(
            params: [types.stringType],
            returnType: types.unitType,
            isSuspend: false,
            nullability: .nonNull
        )))

        if !hasSourceBackedFileContract {
            _ = ensureSyntheticCompanionSymbol(
                ownerSymbol: fileSymbol,
                symbols: symbols,
                interner: interner
            )

            // Preserve the Runtime File contract for stdlib-free/bootstrap users.
            registerFileMemberProperty(
                named: "path",
                externalLinkName: "__kk_file_path",
                ownerSymbol: fileSymbol,
                returnType: types.stringType,
                symbols: symbols,
                interner: interner
            )

            // File must stay constructible even though its own member facade
            // (readText/exists/bufferedReader/etc., STDLIB-320/321) was removed:
            // `kotlin.io.FileSystemException` and friends (KSP-619) take `File`
            // parameters, and `Files.kt`'s `resolveSibling`/`normalize` (KSP-483)
            // build new `File` values from a path. Without a constructor, none
            // of that source-backed surface could ever be exercised.
            registerSyntheticConstructor(
                ownerSymbol: fileSymbol,
                ownerType: fileType,
                parameters: [("path", types.stringType)],
                externalLinkName: "__kk_file_new",
                symbols: symbols,
                interner: interner
            )
            registerSyntheticConstructor(
                ownerSymbol: fileSymbol,
                ownerType: fileType,
                parameters: [("parent", types.stringType), ("child", types.stringType)],
                externalLinkName: "__kk_file_new_parent_child",
                symbols: symbols,
                interner: interner
            )
        }

        let nullableStringType = types.makeNullable(types.stringType)
        let intType = types.intType

        let listOfIntType: TypeID = if let listSym = listSymbol {
            types.make(.classType(ClassType(
                classSymbol: listSym,
                args: [.out(intType)],
                nullability: .nonNull
            )))
        } else {
            types.anyType
        }
        let byteArrayFQName: [InternedString] = [interner.intern("kotlin"), interner.intern("ByteArray")]
        // `readAllBytes`/`readBytes` bridges return real ByteArray storage
        // (`RuntimeArrayBox`); declaring the Kotlin ByteArray type keeps
        // `.size`/indexed access dispatching to array, not list, semantics.
        let byteArrayReturnType: TypeID = if let byteArraySymbol = symbols.lookup(fqName: byteArrayFQName) {
            types.make(.classType(ClassType(
                classSymbol: byteArraySymbol, args: [], nullability: .nonNull
            )))
        } else {
            listOfIntType
        }

        let readerSymbol = ensureClassSymbol(
            named: "Reader",
            in: javaIOPkg,
            symbols: symbols,
            interner: interner
        )
        // Physical JVM Reader declarations own their overloads, flags and
        // hierarchy; retain the bootstrap only when that owner is absent.
        let importedReaderOwner = isJVMTarget
            && symbols.sourceFileID(for: readerSymbol).map { jvmImports?.declarationFiles.contains($0) == true } == true
        if !importedReaderOwner {
            symbols.insertFlags([.abstractType, .openType], for: readerSymbol)
        }
        let bufferedReaderSymbol = ensureClassSymbol(
            named: "BufferedReader",
            in: javaIOPkg,
            symbols: symbols,
            interner: interner
        )
        if let javaIOPkgSymbol {
            symbols.setParentSymbol(javaIOPkgSymbol, for: readerSymbol)
            symbols.setParentSymbol(javaIOPkgSymbol, for: bufferedReaderSymbol)
        }
        let readerType = types.make(.classType(ClassType(
            classSymbol: readerSymbol, args: [], nullability: .nonNull
        )))
        let bufferedReaderType = types.make(.classType(ClassType(
            classSymbol: bufferedReaderSymbol, args: [], nullability: .nonNull
        )))
        symbols.setPropertyType(readerType, for: readerSymbol)
        symbols.setPropertyType(bufferedReaderType, for: bufferedReaderSymbol)

        let bufferedReaderMembers = fileMemberRows(of: bufferedReaderSymbol, type: bufferedReaderType, symbols: symbols, interner: interner)
        let bufferedReaderFQName = javaIOPkg + [interner.intern("BufferedReader")]
        let bundledIndex = BundledSyntheticStubRegistration.bundledIndex
        // The Kotlin declarations own these members when the stdlib is loaded.
        // Preserve the synthetic bootstrap for no-stdlib compilations.
        if !bundledIndex.contains(owner: bufferedReaderFQName, name: interner.intern("readLine"), arity: 0) {
            bufferedReaderMembers.fn("readLine", "__kk_buffered_reader_readLine", ret: nullableStringType)
        }
        // JVM compatibility keeps its existing synthetic member. Non-JVM
        // stdlib source owns the two additional BufferedReader conveniences.
        if isJVMTarget {
            bufferedReaderMembers.fn("readLines", "__kk_buffered_reader_readLines", ret: listOfStringType)
        }

        // In bundled-source mode the Kotlin override owns close's dispatch.
        // Keep the bootstrap row for compilations without that declaration.
        if !BundledSyntheticStubRegistration.bundledIndex.contains(
            owner: javaIOPkg + [interner.intern("BufferedReader")],
            name: interner.intern("close"),
            arity: 0
        ) {
            bufferedReaderMembers.fn("close", "__kk_buffered_reader_close", ret: types.unitType)
        }

        let readerCloseableSymbol = types.ioCloseableInterfaceSymbol ?? javaIOCloseableSymbol
        if !importedReaderOwner {
            symbols.setDirectSupertypes([readerCloseableSymbol], for: readerSymbol)
            types.setNominalDirectSupertypes([readerCloseableSymbol], for: readerSymbol)
        }
        symbols.setDirectSupertypes([readerSymbol, readerCloseableSymbol], for: bufferedReaderSymbol)
        types.setNominalDirectSupertypes([readerSymbol, readerCloseableSymbol], for: bufferedReaderSymbol)

        // `java.io.Reader` declares `read(CharArray, Int, Int)` abstract — the
        // char-source contract every concrete reader implements (JVM parity).
        // Keep it first in both source and fallback: every subclass override
        // lands in vtable slot 0 — `RuntimeIoStreamVTableSlot.readerReadChars`
        // on box handles and the slot `RuntimeKotlinReaderCharSource` uses to
        // pull chars from Kotlin-source Reader objects (StringReader, user
        // subclasses — KUU-4031).
        let charArrayFQName: [InternedString] = [interner.intern("kotlin"), interner.intern("CharArray")]
        let readerFQName = javaIOPkg + [interner.intern("Reader")]
        let sourceOwnsReader = bundledIndex.containsNominal(fqName: readerFQName)
            && bundledIndex.contains(owner: readerFQName, name: interner.intern("read"), arity: 3)
            && bundledIndex.contains(owner: readerFQName, name: interner.intern("read"), arity: 1)
        if !sourceOwnsReader, !importedReaderOwner, let charArraySymbol = symbols.lookup(fqName: charArrayFQName) {
            let charArrayType = types.make(.classType(ClassType(
                classSymbol: charArraySymbol, args: [], nullability: .nonNull
            )))
            let readerMembers = fileMemberRows(of: readerSymbol, type: readerType, symbols: symbols, interner: interner)
            readerMembers.fn(
                "read",
                "__kk_reader_read_range",
                [("buffer", charArrayType), ("offset", intType), ("length", intType)],
                ret: intType
            )
            let readRangeFQName: [InternedString] = (symbols.symbol(readerSymbol)?.fqName ?? [])
                + [interner.intern("read")]
            for candidate in symbols.lookupAll(fqName: readRangeFQName)
            where symbols.externalLinkName(for: candidate) == "__kk_reader_read_range" {
                symbols.insertFlags([.abstractType, .openType], for: candidate)
            }
            // `Reader.read(CharArray)` (KUU-4044) — JVM models it as a
            // concrete method that delegates to `read(cbuf, 0, cbuf.length)`.
            // The `__kk_reader_read` bridge forwards to
            // `__kk_reader_read_range`, so the virtual 3-arg implementation
            // (box fast path or Kotlin-reader vtable source) still supplies
            // the chars. Registered as a concrete member so calls on any
            // `Reader`/`BufferedReader`/`StringReader` receiver resolve the
            // inherited overload directly.
            readerMembers.fn(
                "read",
                "__kk_reader_read",
                [("buffer", charArrayType)],
                ret: intType
            )
        }

        if !bundledIndex.contains(owner: bufferedReaderFQName, name: interner.intern("read"), arity: 0) {
            bufferedReaderMembers.fn("read", "__kk_buffered_reader_read", ret: intType)
        }
        if !bundledIndex.contains(owner: bufferedReaderFQName, name: interner.intern("ready"), arity: 0) {
            bufferedReaderMembers.fn("ready", "__kk_buffered_reader_ready", ret: types.booleanType)
        }

        if isJVMTarget {
            let iteratorOfStringType = syntheticIteratorType(
                elementType: types.stringType,
                symbols: symbols,
                types: types,
                interner: interner
            )
            bufferedReaderMembers.fn("iterator", "__kk_buffered_reader_iterator", ret: iteratorOfStringType)
            let iteratorFQName: [InternedString] = (symbols.symbol(bufferedReaderSymbol)?.fqName ?? [])
                + [interner.intern("iterator")]
            let promoteIteratorToOperator = {
                for candidate in symbols.lookupAll(fqName: iteratorFQName) {
                    guard let info = symbols.symbol(candidate),
                          info.flags.contains(.synthetic),
                          let signature = symbols.functionSignature(for: candidate),
                          signature.receiverType == bufferedReaderType,
                          signature.parameterTypes.isEmpty
                    else { continue }
                    symbols.insertFlags(.operatorFunction, for: candidate)
                }
            }
            if !symbols.deferWorkUntilImportedMemberMaterializes(at: iteratorFQName, work: promoteIteratorToOperator) {
                promoteIteratorToOperator()
            }
        }

        // The public Reader extension takes precedence when its Kotlin declaration is present.
        // Keep the older BufferedReader ABI only for bootstrap without bundled stdlib.
        if !bundledIndex.contains(owner: javaIOPkg + [interner.intern("Reader")], name: interner.intern("useLines"), arity: 1) {
            // BufferedReader.useLines { lines: Sequence<String> -> T } (STDLIB-IO-FN-040)
            //
            // Kotlin declares `useLines` as an extension function on `kotlin.io.Reader`
            // (which `BufferedReader` extends). The lambda is invoked with the receiver's
            // remaining lines as a `Sequence<String>`, and the reader is closed before
            // the function returns. The runtime hands the block a lazy pull-source
            // sequence, matching Kotlin's real `(Sequence<String>) -> T` signature —
            // so a block that only scans a prefix never drains the whole reader.
            let sequenceSymbol = resolveSequenceSymbol(symbols: symbols, interner: interner)
            if sequenceSymbol == nil {
                assertionFailure("kotlin.sequences.Sequence symbol not found; BufferedReader.useLines will use Any as fallback")
            }
            let sequenceOfStringType: TypeID = if let seqSym = sequenceSymbol {
                types.make(.classType(ClassType(
                    classSymbol: seqSym,
                    args: [.out(types.stringType)],
                    nullability: .nonNull
                )))
            } else {
                types.anyType
            }
            let sequenceOfStringToAnyTypeBR = types.make(.functionType(FunctionType(
                params: [sequenceOfStringType],
                returnType: types.anyType,
                isSuspend: false,
                nullability: .nonNull
            )))
            bufferedReaderMembers.fn("useLines", "__kk_buffered_reader_useLines", [("block", sequenceOfStringToAnyTypeBR)], ret: types.anyType)
        }

        if !bundledIndex.contains(owner: bufferedReaderFQName, name: interner.intern("forEachLine"), arity: 1) {
            bufferedReaderMembers.fn("forEachLine", "__kk_buffered_reader_forEachLine", [("action", stringToUnitType)], ret: types.unitType)
        }

        let writerSymbol = ensureClassSymbol(
            named: "Writer",
            in: javaIOPkg,
            symbols: symbols,
            interner: interner
        )
        symbols.insertFlags([.abstractType], for: writerSymbol)
        let bufferedWriterSymbol = ensureClassSymbol(
            named: "BufferedWriter",
            in: javaIOPkg,
            symbols: symbols,
            interner: interner
        )
        if let javaIOPkgSymbol {
            symbols.setParentSymbol(javaIOPkgSymbol, for: writerSymbol)
            symbols.setParentSymbol(javaIOPkgSymbol, for: bufferedWriterSymbol)
        }
        let writerType = types.make(.classType(ClassType(
            classSymbol: writerSymbol, args: [], nullability: .nonNull
        )))
        let bufferedWriterType = types.make(.classType(ClassType(
            classSymbol: bufferedWriterSymbol, args: [], nullability: .nonNull
        )))
        symbols.setPropertyType(writerType, for: writerSymbol)
        symbols.setPropertyType(bufferedWriterType, for: bufferedWriterSymbol)

        let writerCloseableSymbol = types.ioCloseableInterfaceSymbol ?? javaIOCloseableSymbol
        symbols.setDirectSupertypes([writerCloseableSymbol], for: writerSymbol)
        types.setNominalDirectSupertypes([writerCloseableSymbol], for: writerSymbol)
        symbols.setDirectSupertypes([writerSymbol, writerCloseableSymbol], for: bufferedWriterSymbol)
        types.setNominalDirectSupertypes([writerSymbol, writerCloseableSymbol], for: bufferedWriterSymbol)
        symbols.insertFlags([.abstractType, .openType], for: writerSymbol)

        let writerMembers = fileMemberRows(of: writerSymbol, type: writerType, symbols: symbols, interner: interner)
        let bufferedWriterMembers = fileMemberRows(of: bufferedWriterSymbol, type: bufferedWriterType, symbols: symbols, interner: interner)
        let bufferedWriterFQName = javaIOPkg + [interner.intern("BufferedWriter")]
        for slot in RuntimeWriterVTableSlot.allCases {
            let name: String
            let parameters: [(String, TypeID)]
            switch slot {
            case .writeText:
                name = "write"
                parameters = [("text", types.stringType)]
            case .flush:
                name = "flush"
                parameters = []
            case .close:
                name = "close"
                parameters = []
            case .writeRange:
                guard let charArray = symbols.lookupNominal(fqName: charArrayFQName) else { continue }
                let buffer = types.make(.classType(ClassType(classSymbol: charArray)))
                name = "write"
                parameters = [("buffer", buffer), ("offset", intType), ("length", intType)]
            }
            writerMembers.fn(name, slot.bridgeLinkName, parameters, ret: types.unitType)
            if slot == .writeRange {
                symbols.insertFlags(.runtimeVTableContract, for: writerSymbol)
                symbols.insertFlags(.runtimeVTableContract, for: bufferedWriterSymbol)
                for member in symbols.children(of: writerSymbol)
                where symbols.externalLinkName(for: member) == slot.bridgeLinkName {
                    symbols.insertFlags(.abstractType, for: member)
                }
            }
            if !bundledIndex.contains(owner: bufferedWriterFQName, name: interner.intern(name), arity: parameters.count) {
                bufferedWriterMembers.fn(name, slot.bridgeLinkName, parameters, ret: types.unitType)
            }
        }
        if !bundledIndex.contains(owner: bufferedWriterFQName, name: interner.intern("newLine"), arity: 0) {
            bufferedWriterMembers.fn("newLine", "__kk_buffered_writer_new_line", ret: types.unitType)
        }
        for member in symbols.children(of: bufferedWriterSymbol) {
            guard let info = symbols.symbol(member), info.kind == .function else { continue }
            let name = interner.resolve(info.name)
            if name == "write" || name == "flush" || name == "close" {
                symbols.insertFlags([.openType, .overrideMember], for: member)
            }
        }

        let javaLangPkg = ensurePackage(
            path: ["java", "lang"],
            symbols: symbols,
            interner: interner
        )
        // Native owns ClassLoader in source and JVM imports the JDK class.
        // Wasm still needs the declarations for common Class/Thread analysis.
        let wasmClassLoader = isWasmTarget
            ? declareClass(named: "ClassLoader", in: javaLangPkg, parent: symbols.lookup(fqName: javaLangPkg))
            : nil
        let inputStreamSymbol = ensureClassSymbol(
            named: "InputStream",
            in: javaIOPkg,
            symbols: symbols,
            interner: interner
        )
        // A real classfile declaration was predeclared before bootstrap so the
        // ordinary JDK receiver owns its own members and hierarchy.
        let importedInputStreamOwner = isJVMTarget
            && symbols.sourceFileID(for: inputStreamSymbol).map { jvmImports?.declarationFiles.contains($0) == true } == true
        let byteArrayInputStreamSymbol = ensureClassSymbol(
            named: "ByteArrayInputStream",
            in: javaIOPkg,
            symbols: symbols,
            interner: interner
        )
        let outputStreamSymbol = ensureClassSymbol(
            named: "OutputStream",
            in: javaIOPkg,
            symbols: symbols,
            interner: interner
        )
        let importedOutputStreamOwner = isJVMTarget
            && symbols.sourceFileID(for: outputStreamSymbol).map { jvmImports?.declarationFiles.contains($0) == true } == true
        if let javaIOPkgSymbol {
            symbols.setParentSymbol(javaIOPkgSymbol, for: inputStreamSymbol)
            symbols.setParentSymbol(javaIOPkgSymbol, for: byteArrayInputStreamSymbol)
            symbols.setParentSymbol(javaIOPkgSymbol, for: outputStreamSymbol)
        }
        let inputStreamType = types.make(.classType(ClassType(
            classSymbol: inputStreamSymbol, args: [], nullability: .nonNull
        )))
        let byteArrayInputStreamType = types.make(.classType(ClassType(
            classSymbol: byteArrayInputStreamSymbol, args: [], nullability: .nonNull
        )))
        let outputStreamType = types.make(.classType(ClassType(
            classSymbol: outputStreamSymbol, args: [], nullability: .nonNull
        )))
        symbols.setPropertyType(inputStreamType, for: inputStreamSymbol)
        symbols.setPropertyType(byteArrayInputStreamType, for: byteArrayInputStreamSymbol)
        symbols.setPropertyType(outputStreamType, for: outputStreamSymbol)

        if !importedInputStreamOwner {
            symbols.insertFlags([.abstractType, .openType], for: inputStreamSymbol)
        }
        if !importedOutputStreamOwner {
            symbols.insertFlags([.abstractType, .openType], for: outputStreamSymbol)
        }

        let streamCloseableSymbol = types.ioCloseableInterfaceSymbol ?? javaIOCloseableSymbol
        if !importedInputStreamOwner {
            symbols.setDirectSupertypes([streamCloseableSymbol], for: inputStreamSymbol)
            types.setNominalDirectSupertypes([streamCloseableSymbol], for: inputStreamSymbol)
        }
        if !importedOutputStreamOwner {
            symbols.setDirectSupertypes([streamCloseableSymbol], for: outputStreamSymbol)
            types.setNominalDirectSupertypes([streamCloseableSymbol], for: outputStreamSymbol)
        }
        symbols.setDirectSupertypes([inputStreamSymbol], for: byteArrayInputStreamSymbol)
        types.setNominalDirectSupertypes([inputStreamSymbol], for: byteArrayInputStreamSymbol)
        let nullableInputStreamType = types.makeNullable(inputStreamType)

        if let arraySymbol = symbols.lookup(fqName: ["kotlin", "ByteArray"].map(interner.intern)) {
            let owner = ensureClassSymbol(named: "ByteArrayOutputStream", in: javaIOPkg,
                symbols: symbols, interner: interner)
            if let javaIOPkgSymbol { symbols.setParentSymbol(javaIOPkgSymbol, for: owner) }
            let ownerType = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
            let arrayType = types.make(.classType(ClassType(classSymbol: arraySymbol, args: [], nullability: .nonNull)))
            symbols.setPropertyType(ownerType, for: owner)
            let importedOwner = isJVMTarget
                && symbols.sourceFileID(for: owner).map { jvmImports?.declarationFiles.contains($0) == true } == true
            if !importedOwner {
                symbols.setDirectSupertypes([outputStreamSymbol], for: owner)
                types.setNominalDirectSupertypes([outputStreamSymbol], for: owner)
            }
            // Keep the source-free bootstrap rows, but not duplicate members
            // of the nominal Native stdlib declaration.
            if !importedOwner, !BundledSyntheticStubRegistration.bundledIndex.containsNominal(
                fqName: javaIOPkg + [interner.intern("ByteArrayOutputStream")]
            ) {
                registerSyntheticConstructor(ownerSymbol: owner, ownerType: ownerType, parameters: [],
                    externalLinkName: "__kk_bytearray_output_stream_new_default", symbols: symbols, interner: interner)
                registerSyntheticConstructor(ownerSymbol: owner, ownerType: ownerType, parameters: [("size", intType)],
                    externalLinkName: "__kk_bytearray_output_stream_new", symbols: symbols, interner: interner)
                for (name, link, result) in [
                    ("toByteArray", "__kk_bytearray_output_stream_to_byte_array", arrayType),
                    ("reset", "__kk_bytearray_output_stream_reset", types.unitType),
                    ("size", "__kk_bytearray_output_stream_size", intType),
                ] {
                    registerFileMemberFunction(named: name, externalLinkName: link,
                        ownerSymbol: owner, ownerType: ownerType, parameters: [], returnType: result,
                        symbols: symbols, interner: interner)
                }
            }
            let descriptionLink = "__kk_bytearray_output_stream_to_string"
            let bundledIndex = BundledSyntheticStubRegistration.bundledIndex
            let descriptionOwner = javaIOPkg + [interner.intern("ByteArrayOutputStream")]
            let sourceOwnsDescription = bundledIndex.containsNominal(fqName: descriptionOwner)
                && bundledIndex.containsSourceLinkedConcreteMember(.init(
                    ownerFQName: descriptionOwner, name: interner.intern("toString"),
                    isOverride: true, isFinal: true, result: .init(["kotlin", "String"].map(interner.intern)),
                    link: descriptionLink
                ))
            // Preserve the legacy source-free member and its original layout.
            if !importedOwner, !sourceOwnsDescription {
                registerFileMemberFunction(
                    named: "toString", externalLinkName: descriptionLink,
                    ownerSymbol: owner, ownerType: ownerType, parameters: [], returnType: types.stringType,
                    symbols: symbols, interner: interner
                )
            }
        }

        let kotlinIOPkg = ensureSyntheticPackageHierarchy(
            fqName: [interner.intern("kotlin"), interner.intern("io")],
            symbols: symbols
        )
        // Charset-bearing wrappers are Kotlin source. Their private runtime
        // bridges take an Int codec tag, not the source Charset object.
        if isJVMTarget {
            registerSyntheticStringExtensionFunction(
                named: "byteInputStream",
                externalLinkName: "__kk_string_byteInputStream_flat",
                receiverType: types.stringType,
                parameters: [],
                returnType: byteArrayInputStreamType,
                packageFQName: kotlinIOPkg,
                symbols: symbols,
                interner: interner
            )
        }

        let outputStreamFQName = javaIOPkg + [interner.intern("OutputStream")]
        typealias OutputMemberType = OutputStreamMemberContract.MemberType
        typealias OutputMember = OutputStreamMemberContract.Row
        func outputMember(_ name: String, _ link: String, _ parameters: [(String, OutputMemberType)] = [],
                          result: OutputMemberType = .unit, open: Bool = true,
                          override: Bool = false, final: Bool = false) -> OutputMember {
            (name, link, parameters, result, open, override, final)
        }
        // One ordered inventory supplies both exact source ownership and
        // bootstrap registration. Preserve the original description position,
        // before the InputStream rows, and the remaining OutputStream phases.
        let outputDescription = OutputStreamMemberContract.virtual(.description)
        let initialOutputRows = [
            OutputStreamMemberContract.virtual(.writeByte),
            OutputStreamMemberContract.virtual(.writeList),
        ]
        let arrayOutputRows = [
            OutputStreamMemberContract.virtual(.writeByteArray),
            OutputStreamMemberContract.virtual(.writeRange),
        ]
        let lifecycleOutputRows = [
            OutputStreamMemberContract.virtual(.flush),
            OutputStreamMemberContract.virtual(.close),
        ]
        let bufferedOutputRows = [
            outputMember("buffered", "__kk_output_stream_buffered", result: .output, open: false),
            outputMember("buffered", "__kk_output_stream_buffered_sized", [("bufferSize", .int)], result: .output, open: false),
        ]
        let outputBootstrapRows = initialOutputRows + arrayOutputRows + lifecycleOutputRows + bufferedOutputRows
        let outputContract = [outputDescription] + outputBootstrapRows
        let sourceOwnsOutputStream: Bool = {
            // Do not intern source-shape names in the bare bootstrap path.
            guard bundledIndex.containsNominal(fqName: outputStreamFQName) else { return false }
            func shape(_ path: [String]) -> BundledLinkedNominalType {
                BundledLinkedNominalType(path.map(interner.intern))
            }
            let output = BundledLinkedNominalType(outputStreamFQName)
            let int = shape(["kotlin", "Int"])
            let unit = shape(["kotlin", "Unit"])
            let string = shape(["kotlin", "String"])
            let bytes = BundledLinkedNominalType(byteArrayFQName)
            let list = BundledLinkedNominalType(["kotlin", "collections", "List"].map(interner.intern),
                arguments: [int], argumentProjections: [.out])
            func sourceType(_ type: OutputMemberType) -> BundledLinkedNominalType {
                switch type {
                case .int: int
                case .unit: unit
                case .string: string
                case .bytes: bytes
                case .list: list
                case .output: output
                }
            }
            let signatures = outputContract.map { row in
                BundledLinkedConcreteMemberSignature(ownerFQName: outputStreamFQName, name: interner.intern(row.name),
                    parameters: row.parameters.map { .init(name: interner.intern($0.0), type: sourceType($0.1)) },
                    isOpen: row.isOpen, isOverride: row.isOverride, isFinal: row.isFinal,
                    result: sourceType(row.result), link: row.link)
            }
            return signatures.allSatisfy(bundledIndex.containsSourceLinkedConcreteMember)
        }()
        func registerOutputFallback(_ rows: [OutputMember], byteArrayParameterType: TypeID? = nil) {
            guard !sourceOwnsOutputStream else { return }
            func semanticType(_ type: OutputMemberType) -> TypeID {
                switch type {
                case .int: return intType
                case .unit: return types.unitType
                case .string: return types.stringType
                case .bytes:
                    guard let byteArrayParameterType else {
                        preconditionFailure("OutputStream ByteArray shell is not available")
                    }
                    return byteArrayParameterType
                case .list: return listOfIntType
                case .output: return outputStreamType
                }
            }
            for row in rows {
                registerFileMemberFunction(named: row.name, externalLinkName: row.link,
                    ownerSymbol: outputStreamSymbol, ownerType: outputStreamType,
                    parameters: row.parameters.map { ($0.0, semanticType($0.1)) },
                    returnType: semanticType(row.result), symbols: symbols, interner: interner)
            }
        }
        let inputStreamOwner = javaIOPkg + [interner.intern("InputStream")]
        typealias InputMemberType = InputStreamMemberContract.MemberType
        typealias InputMember = InputStreamMemberContract.Row
        func inputMember(_ name: String, _ link: String, _ parameters: [(String, InputMemberType)] = [],
                         result: InputMemberType, open: Bool = true, override: Bool = false,
                         final: Bool = false) -> InputMember {
            (name, link, parameters, result, open, override, final)
        }
        // One ordered inventory for source authority and the legacy registration.
        // Keep its phases around ByteArrayInputStream's constructor and the
        // BufferedInputStream shell; symbol IDs and inherited slots are ordered.
        let description = inputMember("toString", "__kk_io_stream_to_string", result: .string, open: false, override: true, final: true)
        let initialRows = [
            InputStreamMemberContract.virtual(.read),
            InputStreamMemberContract.virtual(.available),
            InputStreamMemberContract.virtual(.skip),
            InputStreamMemberContract.virtual(.readList),
        ]
        let arrayRows = [
            InputStreamMemberContract.virtual(.readByteArray),
            InputStreamMemberContract.virtual(.readRange),
        ]
        let readBytes = InputStreamMemberContract.virtual(.readAllBytes)
        let lifecycleRows = [
            InputStreamMemberContract.virtual(.mark),
            InputStreamMemberContract.virtual(.reset),
            InputStreamMemberContract.virtual(.markSupported),
            InputStreamMemberContract.virtual(.close),
        ]
        let bufferedRows = [
            inputMember("buffered", "__kk_input_stream_buffered_default", result: .buffered, open: false, final: true),
            inputMember("buffered", "__kk_input_stream_buffered", [("bufferSize", .int)], result: .buffered, open: false, final: true),
        ]
        let inputContract = [description] + initialRows + arrayRows + [readBytes] + lifecycleRows + bufferedRows
        let inputIndex = BundledSyntheticStubRegistration.bundledIndex
        let sourceOwnsInputStream: Bool = {
            guard inputIndex.containsNominal(fqName: inputStreamOwner) else { return false }
            func shape(_ path: [String]) -> BundledLinkedNominalType {
                BundledLinkedNominalType(path.map(interner.intern))
            }
            let int = shape(["kotlin", "Int"])
            let unit = shape(["kotlin", "Unit"])
            let boolean = shape(["kotlin", "Boolean"])
            let string = shape(["kotlin", "String"])
            let bytes = shape(["kotlin", "ByteArray"])
            let list = BundledLinkedNominalType(["kotlin", "collections", "List"].map(interner.intern),
                arguments: [int], argumentProjections: [.out])
            let buffered = shape(["java", "io", "BufferedInputStream"])
            func sourceType(_ type: InputMemberType) -> BundledLinkedNominalType {
                switch type {
                case .int: int
                case .unit: unit
                case .boolean: boolean
                case .string: string
                case .bytes: bytes
                case .list: list
                case .buffered: buffered
                }
            }
            let signatures = inputContract.map { row in
                BundledLinkedConcreteMemberSignature(ownerFQName: inputStreamOwner, name: interner.intern(row.name),
                    parameters: row.parameters.map { .init(name: interner.intern($0.0), type: sourceType($0.1)) },
                    isOpen: row.isOpen, isOverride: row.isOverride, isFinal: row.isFinal,
                    result: sourceType(row.result), link: row.link)
            }
            return signatures.allSatisfy(inputIndex.containsSourceLinkedConcreteMember)
        }()
        func registerInputFallback(_ rows: [InputMember], byteArrayParameterType: TypeID? = nil,
                                   bufferedType: TypeID? = nil) {
            guard !sourceOwnsInputStream, !importedInputStreamOwner else { return }
            func semanticType(_ type: InputMemberType) -> TypeID {
                switch type {
                case .int: return intType
                case .unit: return types.unitType
                case .boolean: return types.booleanType
                case .string: return types.stringType
                case .bytes: return byteArrayParameterType ?? byteArrayReturnType
                case .list: return listOfIntType
                case .buffered:
                    guard let bufferedType else { preconditionFailure("BufferedInputStream shell is not yet declared") }
                    return bufferedType
                }
            }
            for row in rows {
                registerFileMemberFunction(named: row.name, externalLinkName: row.link,
                    ownerSymbol: inputStreamSymbol, ownerType: inputStreamType,
                    parameters: row.parameters.map { ($0.0, semanticType($0.1)) },
                    returnType: semanticType(row.result), symbols: symbols, interner: interner)
            }
        }
        registerInputFallback([description])
        if !importedOutputStreamOwner { registerOutputFallback([outputDescription]) }
        registerInputFallback(initialRows)

        if let byteArraySymbol = symbols.lookup(fqName: byteArrayFQName) {
            let byteArrayType = types.make(.classType(ClassType(
                classSymbol: byteArraySymbol, args: [], nullability: .nonNull)))
            registerInputFallback(arrayRows, byteArrayParameterType: byteArrayType)
            // Native owns this constructor in its library. Wasm still needs its
            // implemented ABI until source callable metadata is supported.
            if isWasmTarget {
                registerSyntheticConstructor(
                    ownerSymbol: byteArrayInputStreamSymbol, ownerType: byteArrayInputStreamType,
                    parameters: [("buffer", byteArrayType)], externalLinkName: "__kk_bytearrayinputstream_new",
                    symbols: symbols, interner: interner)
            }
        }

        if !isJVMTarget { registerInputFallback([readBytes]) }
        registerInputFallback(lifecycleRows)
        let virtualInputRows = inputContract.filter { $0.isOpen }
        if !sourceOwnsInputStream, !importedInputStreamOwner {
            let inputStreamVirtualBridgeNames = Set(virtualInputRows.map { $0.link })
            for member in symbols.children(of: inputStreamSymbol) {
                guard symbols.symbol(member)?.kind == .function,
                      let linkName = symbols.externalLinkName(for: member),
                      inputStreamVirtualBridgeNames.contains(linkName)
                else { continue }
                symbols.insertFlags(.openType, for: member)
            }
        }

        let (bufferedInputStreamSymbol, bufferedInputStreamType) = declareClass(
            named: "BufferedInputStream", in: javaIOPkg, parent: javaIOPkgSymbol
        )

        let importedBufferedInputStreamOwner = isJVMTarget
            && symbols.sourceFileID(for: bufferedInputStreamSymbol).map { jvmImports?.declarationFiles.contains($0) == true } == true
        if !importedBufferedInputStreamOwner {
            symbols.setDirectSupertypes([inputStreamSymbol], for: bufferedInputStreamSymbol)
            types.setNominalDirectSupertypes([inputStreamSymbol], for: bufferedInputStreamSymbol)
        }

        let bufferedInputStreamMembers = fileMemberRows(of: bufferedInputStreamSymbol, type: bufferedInputStreamType, symbols: symbols, interner: interner)
        if !isJVMTarget {
            bufferedInputStreamMembers.fn("readBytes", "__kk_input_stream_readAllBytes", ret: byteArrayReturnType)
        }

        registerInputFallback(bufferedRows, bufferedType: bufferedInputStreamType)

        registerKotlinIOExtensionFunction(
            named: "copyTo",
            packageFQName: kotlinIOPkg,
            receiverType: inputStreamType,
            parameters: [
                ("out", outputStreamType),
                ("bufferSize", types.intType),
            ],
            returnType: types.longType,
            externalLinkName: "__kk_input_stream_copyTo",
            valueParameterHasDefaultValues: [false, true],
            symbols: symbols,
            interner: interner
        )

        if !sourceOwnsOutputStream {
            // The actual classfile owns the three JDK write descriptors and
            // lifecycle methods. The synthetic-only List row must wait until
            // ordinary classfile headers have been collected.
            if !importedOutputStreamOwner {
                registerOutputFallback(initialOutputRows)
                if let byteArraySymbol = symbols.lookup(fqName: byteArrayFQName) {
                    let byteArrayType = types.make(.classType(ClassType(
                        classSymbol: byteArraySymbol, args: [], nullability: .nonNull
                    )))
                    registerOutputFallback(arrayOutputRows, byteArrayParameterType: byteArrayType)
                }
                registerOutputFallback(lifecycleOutputRows)
            }

            // The ordinary authored description is open, but the legacy bootstrap
            // retains its old final/direct ABI until its target contract is proven.
            let outputStreamVirtualBridgeNames = Set(outputBootstrapRows.filter { $0.isOpen }.map { $0.link })
            for member in symbols.children(of: outputStreamSymbol) {
                guard symbols.symbol(member)?.kind == .function,
                      let linkName = symbols.externalLinkName(for: member),
                      outputStreamVirtualBridgeNames.contains(linkName)
                else { continue }
                symbols.insertFlags(.openType, for: member)
            }
            registerOutputFallback(bufferedOutputRows)
        }

        if let (classLoaderSymbol, classLoaderType) = wasmClassLoader {
            if !bundledIndex.containsNominal(fqName: javaLangPkg + [interner.intern("ClassLoader")]) {
                let classLoaderMembers = fileMemberRows(of: classLoaderSymbol, type: classLoaderType, symbols: symbols, interner: interner)
                classLoaderMembers.fn("getResource", "__kk_classloader_getResource", [("name", types.stringType)], ret: nullableStringType)
                classLoaderMembers.fn("getResourceAsStream", "__kk_classloader_getResourceAsStream", [("name", types.stringType)], ret: nullableInputStreamType)
            }

            if !bundledIndex.contains(owner: javaLangPkg, name: interner.intern("getSystemClassLoader"), arity: 0) {
                registerTopLevelResourceFunction(
                    packageFQName: javaLangPkg,
                    name: "getSystemClassLoader",
                    parameters: [],
                    returnType: classLoaderType,
                    externalLinkName: "__kk_classloader_getSystemClassLoader",
                    symbols: symbols,
                    interner: interner
                )
            }
        }

        // The legacy Charset shell is only needed to type the legacy
        // bufferedWriter extension. Do not create it when the existing
        // source/artifact ownership gate already suppresses that extension.
        let skipLegacyBufferedWriter = BundledSyntheticStubRegistration.types.map {
            BundledSyntheticStubRegistration.shouldSkipRegistration(
                declaredOwnerFQName: kotlinIOPkg, receiverType: outputStreamType,
                name: interner.intern("bufferedWriter"), arity: 1,
                symbols: symbols, types: $0, interner: interner
            )
        } ?? false
        if !skipLegacyBufferedWriter {
            let kotlinTextPkgFQName = ensurePackage(
                path: ["kotlin", "text"],
                symbols: symbols,
                interner: interner
            )
            let kotlinTextPkgSymbol = symbols.lookup(fqName: kotlinTextPkgFQName)
            let (_, outputStreamCharsetType) = declareClass(
                named: "Charset", in: kotlinTextPkgFQName, parent: kotlinTextPkgSymbol
            )

            registerKotlinIOExtensionFunction(
                named: "bufferedWriter",
                packageFQName: kotlinIOPkg,
                receiverType: outputStreamType,
                parameters: [("charset", outputStreamCharsetType)],
                returnType: bufferedWriterType,
                externalLinkName: "__kk_output_stream_bufferedWriter",
                valueParameterHasDefaultValues: [true],
                symbols: symbols,
                interner: interner
            )
        }

        if isJVMTarget {
            registerReaderReadTextFallback(
                symbols: symbols, types: types, interner: interner, bundledIndex: bundledIndex
            )
        }

        registerKotlinIOExtensionFunction(
            named: "copyTo",
            packageFQName: kotlinIOPkg,
            receiverType: readerType,
            parameters: [
                ("out", writerType),
                ("bufferSize", intType),
            ],
            returnType: types.longType,
            externalLinkName: "__kk_reader_copyTo",
            valueParameterHasDefaultValues: [false, false],
            symbols: symbols,
            interner: interner
        )

        registerKotlinIOExtensionFunction(
            named: "copyTo",
            packageFQName: kotlinIOPkg,
            receiverType: readerType,
            parameters: [("out", writerType)],
            returnType: types.longType,
            externalLinkName: "__kk_reader_copyTo_default",
            symbols: symbols,
            interner: interner
        )

        if isJVMTarget, let byteArraySymbol = symbols.lookup(fqName: byteArrayFQName) {
            let byteArrayType = types.make(.classType(ClassType(
                classSymbol: byteArraySymbol, args: [], nullability: .nonNull
            )))
            registerByteArrayInputStreamFallbacks(
                symbols: symbols, types: types, interner: interner, bundledIndex: bundledIndex
            )
            registerSyntheticStringExtensionFunction(
                named: "inputStream",
                externalLinkName: "__kk_bytearray_inputStream_range",
                receiverType: byteArrayType,
                parameters: [
                    ("offset", types.intType, false, false),
                    ("length", types.intType, false, false),
                ],
                returnType: byteArrayInputStreamType,
                packageFQName: kotlinIOPkg,
                symbols: symbols,
                interner: interner
            )
        }


        for (owner, names) in [
            (writerSymbol, Set(["write", "flush", "close"])),
            (inputStreamSymbol, Set(virtualInputRows.map { $0.name })),
            (outputStreamSymbol, Set(["write", "flush", "close"])),
        ] {
            if owner == inputStreamSymbol, importedInputStreamOwner { continue }
            if owner == outputStreamSymbol, importedOutputStreamOwner { continue }
            for member in symbols.children(of: owner) {
                guard let info = symbols.symbol(member), info.kind == .function,
                      names.contains(interner.resolve(info.name)) else { continue }
                symbols.insertFlags(.openType, for: member)
            }
        }

    }

    /// The existing synthetic List<Int> overload is not a JVM classfile
    /// method. Register it after ordinary headers so same-arity placeholder
    /// reuse cannot claim it for the real write(Int) method.
    func registerImportedJVMOutputStreamListFallback(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        jvmImports: (any JVMSemaClasspathAttachment)?
    ) {
        let fqName = ["java", "io", "OutputStream"].map(interner.intern)
        guard let owner = symbols.lookupNominal(fqName: fqName),
              let file = symbols.sourceFileID(for: owner),
              jvmImports?.declarationFiles.contains(file) == true else { return }
        let ownerType = types.make(.classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        )))
        let listType: TypeID = if let list = resolveListSymbol(symbols: symbols, interner: interner) {
            types.make(.classType(ClassType(
                classSymbol: list, args: [.out(types.intType)], nullability: .nonNull
            )))
        } else { types.anyType }
        let row = OutputStreamMemberContract.virtual(.writeList)
        registerFileMemberFunction(named: row.name, externalLinkName: row.link,
            ownerSymbol: owner, ownerType: ownerType, parameters: [(row.parameters[0].0, listType)],
            returnType: types.unitType, symbols: symbols, interner: interner)
        for member in symbols.children(of: owner) {
            guard symbols.symbol(member)?.flags.contains(.synthetic) == true,
                  symbols.externalLinkName(for: member) == row.link,
                  symbols.functionSignature(for: member)?.parameterTypes == [listType]
            else { continue }
            symbols.insertFlags(.openType, for: member)
        }
    }

    func registerMissingStringByteInputStreamFallback(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager
    ) {
        let streamName = ["java", "io", "ByteArrayInputStream"].map(interner.intern)
        guard let stream = symbols.lookupAll(fqName: streamName).first(where: {
            symbols.symbol($0)?.kind == .class
        }) else { return }
        let result = types.make(.classType(ClassType(classSymbol: stream, args: [], nullability: .nonNull)))
        registerLinkedConcreteExtensionFallback(
            BundledLinkedConcreteExtensionSignature(
                packageFQName: ["kotlin", "io"].map(interner.intern),
                name: interner.intern("byteInputStream"),
                receiver: BundledLinkedNominalType(["kotlin", "String"].map(interner.intern)),
                result: BundledLinkedNominalType(streamName),
                link: "__kk_string_byteInputStream_flat"
            ),
            receiverType: types.stringType, resultType: result,
            bundledIndex: bundledIndex, symbols: symbols, interner: interner, sourceManager: sourceManager
        )
    }

    func registerMissingWriterBufferedFallbacks(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager
    ) {
        let javaIO = ["java", "io"].map(interner.intern)
        let writerName = javaIO + [interner.intern("Writer")]
        let bufferedName = javaIO + [interner.intern("BufferedWriter")]
        guard let writer = symbols.lookupNominal(fqName: writerName),
              let buffered = symbols.lookupNominal(fqName: bufferedName) else { return }
        let receiver = types.make(.classType(ClassType(classSymbol: writer, args: [], nullability: .nonNull)))
        let result = types.make(.classType(ClassType(classSymbol: buffered, args: [], nullability: .nonNull)))
        let package = ["kotlin", "io"].map(interner.intern)
        let name = interner.intern("buffered")
        let size = BundledLinkedExtensionParameter(
            name: interner.intern("bufferSize"),
            type: BundledLinkedNominalType(["kotlin", "Int"].map(interner.intern))
        )
        for (parameters, parameterTypes, link): ([BundledLinkedExtensionParameter], [TypeID], String) in [
            ([], [], "__kk_writer_buffered_default"),
            ([size], [types.intType], "__kk_writer_buffered"),
        ] {
            registerLinkedConcreteExtensionFallback(
                BundledLinkedConcreteExtensionSignature(
                    packageFQName: package, name: name,
                    receiver: BundledLinkedNominalType(writerName), parameters: parameters,
                    result: BundledLinkedNominalType(bufferedName), link: link
                ),
                receiverType: receiver, parameterTypes: parameterTypes, resultType: result,
                bundledIndex: bundledIndex, symbols: symbols, interner: interner,
                sourceManager: sourceManager
            )
        }
    }

    func resolveListSymbol(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID? {
        let listFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("List"),
        ]
        return symbols.lookupNominal(fqName: listFQName)
    }

    func registerReaderReadTextFallback(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager? = nil
    ) {
        let readerName = ["java", "io", "Reader"].map(interner.intern)
        guard let reader = symbols.lookupAll(fqName: readerName).first(where: {
            symbols.symbol($0)?.kind == .class
        }) else { return }
        let receiver = types.make(.classType(ClassType(classSymbol: reader, args: [], nullability: .nonNull)))
        let package = ["kotlin", "io"].map(interner.intern)
        let link = "__kk_reader_readText"
        guard let sourceManager else {
            // JVM has an ordinary JVM implementation, not this Native ABI.
            // Keep its existing early bootstrap admission unchanged.
            registerKotlinIOExtensionFunction(
                named: "readText", packageFQName: package, receiverType: receiver,
                parameters: [], returnType: types.stringType, externalLinkName: link,
                symbols: symbols, interner: interner
            )
            return
        }
        registerLinkedConcreteExtensionFallback(
            BundledLinkedConcreteExtensionSignature(
                packageFQName: package, name: interner.intern("readText"),
                receiver: BundledLinkedNominalType(readerName),
                result: BundledLinkedNominalType(["kotlin", "String"].map(interner.intern)),
                link: link
            ),
            receiverType: receiver, resultType: types.stringType,
            bundledIndex: bundledIndex, symbols: symbols, interner: interner,
            sourceManager: sourceManager
        )
    }

    func resolveSequenceSymbol(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID? {
        let sequenceFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("sequences"),
            interner.intern("Sequence"),
        ]
        return symbols.lookupNominal(fqName: sequenceFQName)
    }


    func registerJVMFileMembers(symbols: SymbolTable, types: TypeSystem, interner: StringInterner) {
        let fileName = ["java", "io", "File"].map(interner.intern)
        guard let owner = symbols.lookupNominal(fqName: fileName), let fileType = symbols.propertyType(for: owner) else { return }
        registerSyntheticConstructor(
            ownerSymbol: owner, ownerType: fileType,
            parameters: [("parent", types.makeNullable(fileType)), ("child", types.stringType)],
            externalLinkName: "java/io/File.<init>", symbols: symbols, interner: interner
        )
        registerFileMemberProperty(
            named: "path", externalLinkName: "java/io/File.getPath",
            ownerSymbol: owner, returnType: types.stringType, symbols: symbols, interner: interner
        )
        registerFileMemberProperty(
            named: "absolutePath", externalLinkName: "java/io/File.getAbsolutePath",
            ownerSymbol: owner, returnType: types.stringType, symbols: symbols, interner: interner
        )
        registerFileMemberFunction(
            named: "mkdirs", externalLinkName: "java/io/File.mkdirs",
            ownerSymbol: owner, ownerType: fileType, parameters: [], returnType: types.booleanType,
            symbols: symbols, interner: interner
        )
    }

    func registerByteArrayInputStreamFallbacks(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager? = nil
    ) {
        let arrayName = ["kotlin", "ByteArray"].map(interner.intern)
        let streamName = ["java", "io", "ByteArrayInputStream"].map(interner.intern)
        guard let array = symbols.lookupAll(fqName: arrayName).first(where: {
            symbols.symbol($0)?.kind == .class
        }), let stream = symbols.lookupAll(fqName: streamName).first(where: {
            symbols.symbol($0)?.kind == .class
        }) else { return }
        let receiver = types.make(.classType(ClassType(classSymbol: array, args: [], nullability: .nonNull)))
        let result = types.make(.classType(ClassType(classSymbol: stream, args: [], nullability: .nonNull)))
        let package = ["kotlin", "io"].map(interner.intern)
        let defaultLink = "__kk_bytearray_inputStream"
        guard let sourceManager else {
            // Keep JVM's existing early registrations unchanged.
            registerSyntheticStringExtensionFunction(
                named: "inputStream", externalLinkName: defaultLink, receiverType: receiver,
                parameters: [], returnType: result, packageFQName: package,
                symbols: symbols, interner: interner
            )
            return
        }
        func register(
            _ parameters: [BundledLinkedExtensionParameter], _ parameterTypes: [TypeID], _ link: String
        ) {
            registerLinkedConcreteExtensionFallback(
                BundledLinkedConcreteExtensionSignature(
                    packageFQName: package, name: interner.intern("inputStream"),
                    receiver: BundledLinkedNominalType(arrayName), parameters: parameters,
                    result: BundledLinkedNominalType(streamName), link: link
                ),
                receiverType: receiver, parameterTypes: parameterTypes, resultType: result,
                bundledIndex: bundledIndex, symbols: symbols, interner: interner,
                sourceManager: sourceManager
            )
        }
        register([], [], defaultLink)
        let int = BundledLinkedNominalType(["kotlin", "Int"].map(interner.intern))
        register([
            BundledLinkedExtensionParameter(name: interner.intern("offset"), type: int),
            BundledLinkedExtensionParameter(name: interner.intern("length"), type: int),
        ], [types.intType, types.intType], "__kk_bytearray_inputStream_range")
    }

    private func registerKotlinIOExtensionFunction(
        named name: String,
        packageFQName: [InternedString],
        receiverType: TypeID,
        parameters: [(name: String, type: TypeID)],
        returnType: TypeID,
        externalLinkName: String,
        valueParameterHasDefaultValues: [Bool]? = nil,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let functionName = interner.intern(name)
        if let types = BundledSyntheticStubRegistration.types,
           BundledSyntheticStubRegistration.shouldSkipRegistration(
               declaredOwnerFQName: packageFQName, receiverType: receiverType,
               name: functionName, arity: parameters.count, symbols: symbols,
               types: types, interner: interner
           ) {
            return
        }
        let functionFQName = packageFQName + [functionName]
        let parameterTypes = parameters.map(\.type)
        let defaults = valueParameterHasDefaultValues
            ?? Array(repeating: false, count: parameters.count)
        let varargs = Array(repeating: false, count: parameters.count)

        if symbols.deferWorkUntilImportedMemberMaterializes(at: functionFQName, work: { [self] in
            registerKotlinIOExtensionFunction(
                named: name,
                packageFQName: packageFQName,
                receiverType: receiverType,
                parameters: parameters,
                returnType: returnType,
                externalLinkName: externalLinkName,
                valueParameterHasDefaultValues: valueParameterHasDefaultValues,
                symbols: symbols,
                interner: interner
            )
        }) {
            return
        }
        if let existing = symbols.lookupAll(fqName: functionFQName).first(where: { symbolID in
            guard let existingSignature = symbols.functionSignature(for: symbolID) else {
                return false
            }
            return existingSignature.receiverType == receiverType
                && existingSignature.parameterTypes == parameterTypes
        }) {
            symbols.setExternalLinkName(externalLinkName, for: existing)
            if let existingSignature = symbols.functionSignature(for: existing) {
                let shouldUpdateSignature =
                    existingSignature.returnType != returnType
                    || existingSignature.valueParameterHasDefaultValues != defaults
                    || existingSignature.valueParameterIsVararg != varargs
                guard shouldUpdateSignature else {
                    return
                }
                symbols.setFunctionSignature(
                    FunctionSignature(
                        receiverType: existingSignature.receiverType,
                        parameterTypes: existingSignature.parameterTypes,
                        returnType: returnType,
                        isSuspend: existingSignature.isSuspend,
                        valueParameterSymbols: existingSignature.valueParameterSymbols,
                        valueParameterHasDefaultValues: defaults,
                        valueParameterIsVararg: varargs,
                        hasStableParameterNames: existingSignature.hasStableParameterNames
                    ),
                    for: existing
                )
            }
            return
        }

        let functionSymbol = symbols.define(
            kind: .function,
            name: functionName,
            fqName: functionFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        if let packageSymbol = symbols.lookup(fqName: packageFQName) {
            symbols.setParentSymbol(packageSymbol, for: functionSymbol)
        }
        symbols.setExternalLinkName(externalLinkName, for: functionSymbol)

        var valueParameterSymbols: [SymbolID] = []
        for parameter in parameters {
            let parameterName = interner.intern(parameter.name)
            let parameterSymbol = symbols.define(
                kind: .valueParameter,
                name: parameterName,
                fqName: functionFQName + [parameterName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(functionSymbol, for: parameterSymbol)
            valueParameterSymbols.append(parameterSymbol)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: parameterTypes,
                returnType: returnType,
                isSuspend: false,
                valueParameterSymbols: valueParameterSymbols,
                valueParameterHasDefaultValues: defaults,
                valueParameterIsVararg: varargs
            ),
            for: functionSymbol
        )
    }

    func fileMemberRows(of ownerSymbol: SymbolID, type ownerType: TypeID, symbols: SymbolTable, interner: StringInterner) -> SyntheticMemberRows {
        SyntheticMemberRows { name, externalLinkName, parameters, returnType in
            self.registerFileMemberFunction(
                named: name, externalLinkName: externalLinkName, ownerSymbol: ownerSymbol, ownerType: ownerType,
                parameters: parameters, returnType: returnType, symbols: symbols, interner: interner
            )
        }
    }

    func registerFileMemberFunction(
        named name: String,
        externalLinkName: String,
        ownerSymbol: SymbolID,
        ownerType: TypeID,
        parameters: [(name: String, type: TypeID)],
        returnType: TypeID,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        guard let ownerInfo = symbols.symbol(ownerSymbol) else {
            return
        }
        let functionName = interner.intern(name)
        let functionFQName = ownerInfo.fqName + [functionName]
        if symbols.deferWorkUntilImportedMemberMaterializes(at: functionFQName, work: { [self] in
            registerFileMemberFunction(
                named: name,
                externalLinkName: externalLinkName,
                ownerSymbol: ownerSymbol,
                ownerType: ownerType,
                parameters: parameters,
                returnType: returnType,
                symbols: symbols,
                interner: interner
            )
        }) {
            return
        }
        if let existing = symbols.lookupAll(fqName: functionFQName).first(where: { symbolID in
            guard let existingSignature = symbols.functionSignature(for: symbolID) else {
                return false
            }
            return existingSignature.receiverType == ownerType
                && existingSignature.parameterTypes == parameters.map(\.type)
        }) {
            guard let existingInfo = symbols.symbol(existing),
                  existingInfo.flags.contains(.synthetic) || existingInfo.declSite == nil else {
                return
            }
            symbols.setExternalLinkName(externalLinkName, for: existing)
            if let existingSignature = symbols.functionSignature(for: existing),
               existingSignature.returnType != returnType {
                symbols.setFunctionSignature(
                    FunctionSignature(
                        receiverType: existingSignature.receiverType,
                        parameterTypes: existingSignature.parameterTypes,
                        returnType: returnType,
                        isSuspend: existingSignature.isSuspend,
                        valueParameterSymbols: existingSignature.valueParameterSymbols,
                        valueParameterHasDefaultValues: existingSignature.valueParameterHasDefaultValues,
                        valueParameterIsVararg: existingSignature.valueParameterIsVararg,
                        hasStableParameterNames: existingSignature.hasStableParameterNames
                    ),
                    for: existing
                )
            }
            return
        }

        let functionSymbol = symbols.define(
            kind: .function,
            name: functionName,
            fqName: functionFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(ownerSymbol, for: functionSymbol)
        symbols.setExternalLinkName(externalLinkName, for: functionSymbol)

        var parameterTypes: [TypeID] = []
        var parameterSymbols: [SymbolID] = []

        for parameter in parameters {
            let parameterName = interner.intern(parameter.name)
            let parameterSymbol = symbols.define(
                kind: .valueParameter,
                name: parameterName,
                fqName: functionFQName + [parameterName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(functionSymbol, for: parameterSymbol)
            parameterTypes.append(parameter.type)
            parameterSymbols.append(parameterSymbol)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: ownerType,
                parameterTypes: parameterTypes,
                returnType: returnType,
                isSuspend: false,
                valueParameterSymbols: parameterSymbols,
                valueParameterHasDefaultValues: Array(repeating: false, count: parameterSymbols.count),
                valueParameterIsVararg: Array(repeating: false, count: parameterSymbols.count)
            ),
            for: functionSymbol
        )
    }

    func ensureJavaIOCloseableCompatibilityAnchor(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID {
        let javaIOPkg = ensurePackage(path: ["java", "io"], symbols: symbols, interner: interner)
        let closeableName = interner.intern("Closeable")
        return ensureJavaInterfaceAnchor(
            fqName: javaIOPkg + [closeableName], packageFQName: javaIOPkg,
            defineName: { closeableName }, symbols: symbols
        )
    }

    func ensureJavaLangAutoCloseableCompatibilityAnchor(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID {
        let javaLangPkg = ensurePackage(
            path: ["java", "lang"],
            symbols: symbols,
            interner: interner
        )
        let closeableFQName = javaLangPkg + [interner.intern("AutoCloseable")]
        return ensureJavaInterfaceAnchor(
            fqName: closeableFQName, packageFQName: javaLangPkg,
            defineName: { interner.intern("AutoCloseable") }, symbols: symbols
        )
    }

    private func ensureJavaInterfaceAnchor(
        fqName: [InternedString],
        packageFQName: [InternedString],
        defineName: () -> InternedString,
        symbols: SymbolTable
    ) -> SymbolID {
        if let existing = symbols.lookupAll(fqName: fqName).first(where: {
            symbols.symbol($0)?.kind == .interface
        }) {
            return existing
        }
        let symbol = symbols.define(
            kind: .interface,
            name: defineName(),
            fqName: fqName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        if let packageSymbol = symbols.lookup(fqName: packageFQName) {
            symbols.setParentSymbol(packageSymbol, for: symbol)
        }
        return symbol
    }

    private func registerTopLevelResourceFunction(
        packageFQName: [InternedString],
        name: String,
        parameters: [(name: String, type: TypeID)],
        returnType: TypeID,
        externalLinkName: String,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let functionName = interner.intern(name)
        let functionFQName = packageFQName + [functionName]
        guard symbols.lookupAll(fqName: functionFQName).isEmpty else {
            return
        }

        let functionSymbol = symbols.define(
            kind: .function,
            name: functionName,
            fqName: functionFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        if let pkgSymbol = symbols.lookup(fqName: packageFQName) {
            symbols.setParentSymbol(pkgSymbol, for: functionSymbol)
        }
        symbols.setExternalLinkName(externalLinkName, for: functionSymbol)

        var parameterSymbols: [SymbolID] = []
        for parameter in parameters {
            let parameterName = interner.intern(parameter.name)
            let parameterSymbol = symbols.define(
                kind: .valueParameter,
                name: parameterName,
                fqName: functionFQName + [parameterName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(functionSymbol, for: parameterSymbol)
            parameterSymbols.append(parameterSymbol)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: parameters.map(\.type),
                returnType: returnType,
                valueParameterSymbols: parameterSymbols,
                valueParameterHasDefaultValues: Array(repeating: false, count: parameterSymbols.count),
                valueParameterIsVararg: Array(repeating: false, count: parameterSymbols.count)
            ),
            for: functionSymbol
        )
    }

    private func registerFileMemberProperty(
        named name: String,
        externalLinkName: String,
        ownerSymbol: SymbolID,
        returnType: TypeID,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        guard let ownerInfo = symbols.symbol(ownerSymbol) else {
            return
        }
        let propertyName = interner.intern(name)
        let propertyFQName = ownerInfo.fqName + [propertyName]
        if let existing = symbols.lookupAll(fqName: propertyFQName).first(where: { symbolID in
            symbols.symbol(symbolID)?.kind == .property
        }) {
            guard let existingInfo = symbols.symbol(existing),
                  existingInfo.flags.contains(.synthetic) || existingInfo.declSite == nil else {
                return
            }
            symbols.setExternalLinkName(externalLinkName, for: existing)
            symbols.setPropertyType(returnType, for: existing)
            return
        }

        let propertySymbol = symbols.define(
            kind: .property,
            name: propertyName,
            fqName: propertyFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(ownerSymbol, for: propertySymbol)
        symbols.setExternalLinkName(externalLinkName, for: propertySymbol)
        symbols.setPropertyType(returnType, for: propertySymbol)
    }


}
