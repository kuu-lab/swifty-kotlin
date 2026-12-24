import Foundation

private let syntheticCharMemberSpecs: [SyntheticFunctionStubSpec] = [
    SyntheticFunctionStubSpec(
        name: "toInt",
        externalLinkName: "kk_char_toInt",
        receiverType: .char,
        returnType: .int
    ),
    SyntheticFunctionStubSpec(
        name: "toDouble",
        externalLinkName: "kk_char_toDouble",
        receiverType: .char,
        returnType: .double
    ),
    SyntheticFunctionStubSpec(
        name: "toIntOrNull",
        externalLinkName: "kk_char_toIntOrNull",
        receiverType: .char,
        returnType: .nullable(.int)
    ),
    SyntheticFunctionStubSpec(
        name: "toDoubleOrNull",
        externalLinkName: "kk_char_toDoubleOrNull",
        receiverType: .char,
        returnType: .nullable(.double)
    ),
    SyntheticFunctionStubSpec(
        name: "isISOControl",
        externalLinkName: "kk_char_isISOControl",
        receiverType: .char,
        returnType: .boolean
    ),
    SyntheticFunctionStubSpec(
        name: "isTitleCase",
        externalLinkName: "kk_char_isTitleCase",
        receiverType: .char,
        returnType: .boolean
    ),
    SyntheticFunctionStubSpec(
        name: "isJavaIdentifierPart",
        externalLinkName: "kk_char_isJavaIdentifierPart",
        receiverType: .char,
        returnType: .boolean
    ),
    SyntheticFunctionStubSpec(
        name: "isJavaIdentifierStart",
        externalLinkName: "kk_char_isJavaIdentifierStart",
        receiverType: .char,
        returnType: .boolean
    ),
    SyntheticFunctionStubSpec(
        name: "code",
        externalLinkName: "kk_char_code",
        receiverType: .char,
        returnType: .int
    ),
    SyntheticFunctionStubSpec(
        name: "category",
        externalLinkName: "kk_char_category",
        receiverType: .char,
        returnType: .namedClass(["kotlin", "text", "CharCategory"])
    ),
    SyntheticFunctionStubSpec(
        name: "directionality",
        externalLinkName: "kk_char_directionality",
        receiverType: .char,
        returnType: .namedClass(["kotlin", "text", "CharDirectionality"])
    ),
]

private let syntheticCharCategoryEntries = [
    "UNASSIGNED",
    "UPPERCASE_LETTER",
    "LOWERCASE_LETTER",
    "TITLECASE_LETTER",
    "MODIFIER_LETTER",
    "OTHER_LETTER",
    "NON_SPACING_MARK",
    "ENCLOSING_MARK",
    "COMBINING_SPACING_MARK",
    "DECIMAL_DIGIT_NUMBER",
    "LETTER_NUMBER",
    "OTHER_NUMBER",
    "SPACE_SEPARATOR",
    "LINE_SEPARATOR",
    "PARAGRAPH_SEPARATOR",
    "CONTROL",
    "FORMAT",
    "PRIVATE_USE",
    "SURROGATE",
    "DASH_PUNCTUATION",
    "START_PUNCTUATION",
    "END_PUNCTUATION",
    "CONNECTOR_PUNCTUATION",
    "OTHER_PUNCTUATION",
    "MATH_SYMBOL",
    "CURRENCY_SYMBOL",
    "MODIFIER_SYMBOL",
    "OTHER_SYMBOL",
    "INITIAL_QUOTE_PUNCTUATION",
    "FINAL_QUOTE_PUNCTUATION",
]

extension DataFlowSemaPhase {
    func registerSyntheticCharStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kotlinTextPkg = ensureKotlinTextPackageForCharStubs(symbols: symbols, interner: interner)
        let charCategoryFQName = kotlinTextPkg + [interner.intern("CharCategory")]
        let bundledIndex = BundledSyntheticStubRegistration.bundledIndex
        let hasBundledCharCategory = bundledIndex.containsNominal(fqName: charCategoryFQName)
        let charCategorySymbol = ensureSyntheticCharCategoryEnumClass(
            in: kotlinTextPkg,
            symbols: symbols,
            interner: interner,
            includeEntries: !hasBundledCharCategory
        )
        if !hasBundledCharCategory {
            _ = ensureStringCompanionSymbol(
                ownerSymbol: charCategorySymbol,
                symbols: symbols,
                interner: interner
            )
        }
        let charCategoryType = types.make(.classType(ClassType(
            classSymbol: charCategorySymbol,
            args: [],
            nullability: .nonNull
        )))
        if !hasBundledCharCategory {
            setSyntheticCharCategoryEntryTypes(
                enumSymbol: charCategorySymbol,
                enumType: charCategoryType,
                symbols: symbols,
                interner: interner
            )
        }
        let charDirectionalityType = ensureSyntheticCharDirectionalityEnum(
            in: kotlinTextPkg,
            symbols: symbols,
            types: types,
            interner: interner
        )
        _ = (charCategoryType, charDirectionalityType)
        let kotlinTextContext = SyntheticStubRegistrationContext(
            ownerFQName: kotlinTextPkg,
            parentSymbol: symbols.lookup(fqName: kotlinTextPkg)
        )
        registerSyntheticFunctionStubs(
            syntheticCharMemberSpecs,
            context: kotlinTextContext,
            symbols: symbols,
            types: types,
            interner: interner
        )
        let javaUtilPkg = ensurePackage(
            path: ["java", "util"],
            symbols: symbols,
            interner: interner
        )
        let javaUtilPkgSymbol = symbols.lookup(fqName: javaUtilPkg)
        let localeSymbol = ensureClassSymbol(
            named: "Locale",
            in: javaUtilPkg,
            symbols: symbols,
            interner: interner
        )
        if let javaUtilPkgSymbol {
            symbols.setParentSymbol(javaUtilPkgSymbol, for: localeSymbol)
        }
        let localeType = types.make(.classType(ClassType(
            classSymbol: localeSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(localeType, for: localeSymbol)

        registerSyntheticFunctionStubs(
            [
                SyntheticFunctionStubSpec(
                    name: "compareTo",
                    externalLinkName: "kk_char_compareTo",
                    receiverType: .char,
                    parameters: [
                        SyntheticStubParameterSpec(name: "other", type: .char),
                    ],
                    returnType: .int
                ),
            ],
            context: kotlinTextContext,
            symbols: symbols,
            types: types,
            interner: interner
        )
        registerNativeCharCompanionHelpers(symbols: symbols, types: types, interner: interner)
    }

    private func ensureKotlinTextPackageForCharStubs(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> [InternedString] {
        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]
        let kotlinPackageSymbol: SymbolID = if let existing = symbols.lookup(fqName: kotlinPkg) {
            existing
        } else {
            symbols.define(
                kind: .package,
                name: interner.intern("kotlin"),
                fqName: kotlinPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let kotlinTextPkg = kotlinPkg + [interner.intern("text")]
        if let existing = symbols.lookup(fqName: kotlinTextPkg) {
            if symbols.parentSymbol(for: existing) == nil {
                symbols.setParentSymbol(kotlinPackageSymbol, for: existing)
            }
        } else {
            let kotlinTextSymbol = symbols.define(
                kind: .package,
                name: interner.intern("text"),
                fqName: kotlinTextPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(kotlinPackageSymbol, for: kotlinTextSymbol)
        }
        return kotlinTextPkg
    }

    private func ensureSyntheticCharCategoryEnumClass(
        in packageFQName: [InternedString],
        symbols: SymbolTable,
        interner: StringInterner,
        includeEntries: Bool
    ) -> SymbolID {
        let enumName = interner.intern("CharCategory")
        let enumFQName = packageFQName + [enumName]
        let enumSymbol: SymbolID
        if let existing = symbols.lookup(fqName: enumFQName) {
            enumSymbol = existing
            if let packageSymbol = symbols.lookup(fqName: packageFQName), packageSymbol != .invalid {
                symbols.setParentSymbol(packageSymbol, for: existing)
            }
        } else {
            let symbol = symbols.define(
                kind: .enumClass,
                name: enumName,
                fqName: enumFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            if let packageSymbol = symbols.lookup(fqName: packageFQName), packageSymbol != .invalid {
                symbols.setParentSymbol(packageSymbol, for: symbol)
            }
            enumSymbol = symbol
        }

        guard includeEntries else {
            return enumSymbol
        }

        for entry in syntheticCharCategoryEntries {
            let entryName = interner.intern(entry)
            let entryFQName = enumFQName + [entryName]
            let entrySymbol: SymbolID
            if let existing = symbols.lookup(fqName: entryFQName) {
                entrySymbol = existing
            } else {
                entrySymbol = symbols.define(
                    kind: .field,
                    name: entryName,
                    fqName: entryFQName,
                    declSite: nil,
                    visibility: .public,
                    flags: [.synthetic]
                )
            }
            symbols.setParentSymbol(enumSymbol, for: entrySymbol)
        }

        return enumSymbol
    }

    private func setSyntheticCharCategoryEntryTypes(
        enumSymbol: SymbolID,
        enumType: TypeID,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        guard let enumInfo = symbols.symbol(enumSymbol) else { return }
        let enumFQName = enumInfo.fqName
        for (ordinal, entry) in syntheticCharCategoryEntries.enumerated() {
            let entryName = interner.intern(entry)
            let entryFQName = enumFQName + [entryName]
            let entrySymbol: SymbolID
            if let existing = symbols.lookup(fqName: entryFQName) {
                entrySymbol = existing
            } else {
                entrySymbol = symbols.define(
                    kind: .field,
                    name: entryName,
                    fqName: entryFQName,
                    declSite: nil,
                    visibility: .public,
                    flags: [.synthetic]
                )
                symbols.setParentSymbol(enumSymbol, for: entrySymbol)
            }
            // KUU-2673: unconditional patches keep master's write-before-apply
            // ordering (pre-materialization); the guarded property-type write
            // must see the decoded record (post-materialization). Each defer
            // falls back to inline execution when the shell is not pending.
            let writeConstFlags = {
                symbols.insertFlags([.constValue], for: entrySymbol)
                symbols.setConstValueExprKind(.intLiteral(Int64(ordinal)), for: entrySymbol)
            }
            let writeEntryType = {
                if symbols.propertyType(for: entrySymbol) == nil {
                    symbols.setPropertyType(enumType, for: entrySymbol)
                }
            }
            if !symbols.deferUntilImportedShellMaterializes(entrySymbol, work: writeConstFlags) {
                writeConstFlags()
            }
            if !symbols.deferUntilAfterImportedShellMaterializes(entrySymbol, work: writeEntryType) {
                writeEntryType()
            }
        }
    }

    private func ensureSyntheticCharDirectionalityEnum(
        in packageFQName: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        let enumName = interner.intern("CharDirectionality")
        let enumFQName = packageFQName + [enumName]
        let enumSymbol: SymbolID
        if let existing = symbols.lookup(fqName: enumFQName) {
            enumSymbol = existing
        } else {
            enumSymbol = symbols.define(
                kind: .enumClass,
                name: enumName,
                fqName: enumFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        if let packageSymbol = symbols.lookup(fqName: packageFQName) {
            symbols.setParentSymbol(packageSymbol, for: enumSymbol)
        }

        let enumType = types.make(.classType(ClassType(
            classSymbol: enumSymbol,
            args: [],
            nullability: .nonNull
        )))

        if BundledSyntheticStubRegistration.bundledIndex.containsNominal(fqName: enumFQName) {
            return enumType
        }

        let entries = [
            "UNDEFINED",
            "LEFT_TO_RIGHT",
            "RIGHT_TO_LEFT",
            "RIGHT_TO_LEFT_ARABIC",
            "EUROPEAN_NUMBER",
            "EUROPEAN_NUMBER_SEPARATOR",
            "EUROPEAN_NUMBER_TERMINATOR",
            "ARABIC_NUMBER",
            "COMMON_NUMBER_SEPARATOR",
            "NONSPACING_MARK",
            "BOUNDARY_NEUTRAL",
            "PARAGRAPH_SEPARATOR",
            "SEGMENT_SEPARATOR",
            "WHITESPACE",
            "OTHER_NEUTRALS",
            "LEFT_TO_RIGHT_EMBEDDING",
            "LEFT_TO_RIGHT_OVERRIDE",
            "RIGHT_TO_LEFT_EMBEDDING",
            "RIGHT_TO_LEFT_OVERRIDE",
            "POP_DIRECTIONAL_FORMAT",
        ]
        for (ordinal, entry) in entries.enumerated() {
            let entryName = interner.intern(entry)
            let entryFQName = enumFQName + [entryName]
            let entrySymbol: SymbolID
            if let existing = symbols.lookup(fqName: entryFQName) {
                entrySymbol = existing
            } else {
                entrySymbol = symbols.define(
                    kind: .field,
                    name: entryName,
                    fqName: entryFQName,
                    declSite: nil,
                    visibility: .public,
                    flags: [.synthetic]
                )
            }
            symbols.setParentSymbol(enumSymbol, for: entrySymbol)
            symbols.setPropertyType(enumType, for: entrySymbol)
            symbols.insertFlags([.constValue], for: entrySymbol)
            symbols.setConstValueExprKind(.intLiteral(Int64(ordinal)), for: entrySymbol)
        }
        return enumType
    }

    private func registerNativeCharCompanionHelpers(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kotlinPkg = [interner.intern("kotlin")]
        let charSymbol = ensureClassSymbol(
            named: "Char",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        types.charClassSymbol = charSymbol
        if let kotlinSymbol = symbols.lookup(fqName: kotlinPkg) {
            symbols.setParentSymbol(kotlinSymbol, for: charSymbol)
        }

        _ = ensureStringCompanionSymbol(
            ownerSymbol: charSymbol,
            symbols: symbols,
            interner: interner
        )
    }


}
