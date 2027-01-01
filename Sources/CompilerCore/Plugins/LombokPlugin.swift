import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// The incremental key and Sema must consume the exact same ordered input
// snapshot. Never fingerprint one open of a mutable file and evaluate another.
struct LombokConfigSnapshot: Equatable, Sendable {
    let paths: [String]
    let contents: [String?]
    let fingerprintParts: [String]

    static func capture(paths: [String], maximumBytes: Int = 8 * 1024 * 1024) -> LombokConfigSnapshot? {
        guard maximumBytes >= 0 else { return nil }
        var contents: [String?] = []
        var parts = ["lombok-config-snapshot-v1"]
        var totalBytes = 0
        for (index, path) in paths.enumerated() {
            let content = LombokPlugin.readLombokConfig(path)
            let pathHash = FileFingerprint.sha256Hex(Data(path.utf8))
            let prefix = "lombok-config:\(index):\(pathHash):"
            if let content {
                let bytes = Data(content.utf8)
                guard bytes.count <= maximumBytes - totalBytes else { return nil }
                totalBytes += bytes.count
                parts.append(prefix + "accepted:" + FileFingerprint.sha256Hex(bytes))
            } else {
                // Missing, invalid and rejected files are all ignored by
                // Lombok evaluation; an accepted empty file is distinct.
                parts.append(prefix + "ignored")
            }
            contents.append(content)
        }
        return LombokConfigSnapshot(paths: paths, contents: contents, fingerprintParts: parts)
    }
}

struct LombokPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.lombok"

    private static let getterFQ = "lombok.Getter"
    private static let setterFQ = "lombok.Setter"
    private static let withFQ = "lombok.With"
    private static let dataFQ = "lombok.Data"
    private static let valueFQ = "lombok.Value"
    private static let noArgsCtorFQ = "lombok.NoArgsConstructor"
    private static let allArgsCtorFQ = "lombok.AllArgsConstructor"
    private static let requiredArgsCtorFQ = "lombok.RequiredArgsConstructor"
    private static let toStringFQ = "lombok.ToString"
    private static let toStringIncludeFQ = "lombok.ToString.Include"
    private static let toStringExcludeFQ = "lombok.ToString.Exclude"
    private static let equalsAndHashCodeFQ = "lombok.EqualsAndHashCode"
    private static let equalsAndHashCodeIncludeFQ = "lombok.EqualsAndHashCode.Include"
    private static let equalsAndHashCodeExcludeFQ = "lombok.EqualsAndHashCode.Exclude"
    private static let builderFQ = "lombok.Builder"
    private static let accessorsFQ = "lombok.experimental.Accessors"
    private static let accessorsAltFQ = "lombok.Accessors"
    private static let nonNullFQ = "lombok.NonNull"
    private static let logAnnotations: Set<String> = [
        "lombok.extern.java.Log",
        "lombok.extern.slf4j.Slf4j",
        "lombok.extern.log4j.Log4j",
        "lombok.extern.log4j.Log4j2",
        "lombok.extern.apachecommons.CommonsLog",
        "lombok.extern.flogger.Flogger",
        "lombok.extern.jbosslog.JBossLog",
        "lombok.extern.slf4j.XSlf4j",
    ]

    func applyPostInheritanceSemaTransform(_ context: CompilerPluginSemaContext) {
        let configPaths = context.pluginConfig.optionValues(for: id, key: "config")
        Self.applyLombok(configPaths: configPaths, context: context)
    }

    static func applyLombok(
        configPaths: [String],
        context: CompilerPluginSemaContext
    ) {
        let config = loadLombokConfig(paths: configPaths, snapshot: context.lombokConfigSnapshot)
        let symbols = context.symbols

        for symbol in symbols.allSymbols() {
            guard symbol.kind == .class,
                  !symbol.flags.contains(.importedLibrary),
                  !symbol.flags.contains(.synthetic),
                  !symbol.flags.contains(.precomputedStdlibSynthetic),
                  context.sema.lombokClasses[symbol.id] == nil
            else { continue }

            let classAnnotations = symbols.annotations(for: symbol.id)
            let properties = collectInstanceProperties(of: symbol.id, symbols: symbols)
            let hasClassLombok = classAnnotations.contains { isLombokAnnotation($0.annotationFQName) }
            let hasPropLombok = properties.contains { propID in
                symbols.annotations(for: propID).contains { isLombokAnnotation($0.annotationFQName) }
            }
            guard hasClassLombok || hasPropLombok else { continue }

            processClass(
                symbol,
                classAnnotations: classAnnotations,
                properties: properties,
                config: config,
                context: context
            )
        }
    }

    private static func processClass(
        _ classSymbol: SemanticSymbol,
        classAnnotations: [MetadataAnnotationRecord],
        properties: [SymbolID],
        config: LombokConfigFile,
        context: CompilerPluginSemaContext
    ) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let classID = classSymbol.id
        var info = LombokClassInfo()

        let selfType = context.nominalSelfType(for: classID)
        let typeParamSymbols = selfType.parameters
        let classType = types.make(.classType(selfType.nominal))

        let dataAnn = findAnnotation(classAnnotations, fqName: dataFQ)
        let valueAnn = findAnnotation(classAnnotations, fqName: valueFQ)
        let hasData = dataAnn != nil
        let hasValue = valueAnn != nil
        let dataStaticCtor = dataAnn.flatMap { stringArgument($0, name: "staticConstructor") }
        let valueStaticCtor = valueAnn.flatMap { stringArgument($0, name: "staticConstructor") }

        let classAccessors = parseAccessors(
            from: classAnnotations,
            defaults: AccessorSettings(
                fluent: config.accessorsFluent,
                chain: config.accessorsChain,
                prefixes: config.accessorsPrefix
            )
        )

        let classGetterAnn = findAnnotation(classAnnotations, fqName: getterFQ)
        let classSetterAnn = findAnnotation(classAnnotations, fqName: setterFQ)
        let classWithAnn = findAnnotation(classAnnotations, fqName: withFQ)

        func addMethod(
            _ name: String,
            _ kind: LombokSynthesizedMethodKind,
            parameterTypes: [TypeID] = [],
            parameterNames: [String] = [],
            returnType: TypeID,
            visibility: Visibility = .public,
            additionalFlags: SymbolFlags = []
        ) {
            guard let method = defineMemberMethodIfAbsent(
                ownerSymbol: classID, ownerFQName: classSymbol.fqName, name: name,
                parameterTypes: parameterTypes, parameterNames: parameterNames,
                returnType: returnType, receiverType: classType, typeParamSymbols: typeParamSymbols,
                visibility: visibility, additionalFlags: additionalFlags, context: context
            ) else { return }
            context.sema.lombokMethods[method] = kind
            info.methodSymbols.append(method)
        }

        for propID in properties {
            guard let propSym = symbols.symbol(propID) else { continue }
            let propAnns = symbols.annotations(for: propID)
            let propType = symbols.propertyType(for: propID) ?? types.anyType
            let propAccessors = parseAccessors(from: propAnns, defaults: classAccessors)
            let originalPropName = interner.resolve(propSym.name)
            let isBooleanProperty = isBooleanType(propType, types: types)
            let accessorNames = requireLeanResult(LeanParser.lombokAccessorNames(
                propertyName: originalPropName,
                prefixes: propAccessors.prefixes,
                isBoolean: isBooleanProperty,
                fluent: propAccessors.fluent,
                noIsPrefix: config.getterNoIsPrefix
            ))
            let getterLevel = (findAnnotation(propAnns, fqName: getterFQ) ?? classGetterAnn)
                .map { accessLevel(from: $0) }
                ?? (hasData || hasValue ? LombokAccessLevel.public : nil)
            if let visibility = getterLevel?.visibility {
                addMethod(
                    accessorNames.getter, .getter(ownerClass: classID, propertySymbol: propID),
                    returnType: propType, visibility: visibility
                )
            }

            let isMutable = propSym.flags.contains(.mutable)
            let setterLevel = (findAnnotation(propAnns, fqName: setterFQ) ?? (isMutable ? classSetterAnn : nil))
                .map { accessLevel(from: $0) }
                ?? (hasData && isMutable && !hasValue ? LombokAccessLevel.public : nil)
            if let visibility = setterLevel?.visibility {
                addMethod(
                    accessorNames.setter,
                    .setter(ownerClass: classID, propertySymbol: propID, returnsSelf: propAccessors.chain),
                    parameterTypes: [propType], parameterNames: [originalPropName],
                    returnType: propAccessors.chain ? classType : types.unitType, visibility: visibility
                )
            }

            let withLevel = (findAnnotation(propAnns, fqName: withFQ) ?? classWithAnn)
                .map { accessLevel(from: $0) }
            if let visibility = withLevel?.visibility {
                addMethod(
                    "with" + capitalizeFirst(accessorNames.base), .with(ownerClass: classID, propertySymbol: propID),
                    parameterTypes: [propType], parameterNames: [originalPropName],
                    returnType: classType, visibility: visibility
                )
            }
        }

        if let toStringAnn = findAnnotation(classAnnotations, fqName: toStringFQ) ?? (hasData || hasValue ? MetadataAnnotationRecord(annotationFQName: toStringFQ) : nil) {
            let onlyIncluded = boolArgument(toStringAnn, name: "onlyExplicitlyIncluded") ?? config.toStringOnlyExplicitlyIncluded
            let includeFieldNames = boolArgument(toStringAnn, name: "includeFieldNames") ?? config.toStringIncludeFieldNames
            let excludedNames = stringListArgument(toStringAnn, name: "exclude")
            let explicitOfNames = stringListArgument(toStringAnn, name: "of")
            let includedProps = filterPropertiesForGeneratedMethod(
                properties,
                includeAnnotationFQ: toStringIncludeFQ,
                excludeAnnotationFQ: toStringExcludeFQ,
                onlyExplicitlyIncluded: onlyIncluded,
                excludedNames: excludedNames,
                ofNames: explicitOfNames,
                symbols: symbols,
                interner: interner
            )
            addMethod(
                "toString",
                .toStringMethod(ownerClass: classID, properties: includedProps, includeFieldNames: includeFieldNames),
                returnType: types.stringType, additionalFlags: .overrideMember
            )
        }

        if let eqAnn = findAnnotation(classAnnotations, fqName: equalsAndHashCodeFQ) ?? (hasData || hasValue ? MetadataAnnotationRecord(annotationFQName: equalsAndHashCodeFQ) : nil) {
            let onlyIncluded = boolArgument(eqAnn, name: "onlyExplicitlyIncluded") ?? config.equalsOnlyExplicitlyIncluded
            let excludedNames = stringListArgument(eqAnn, name: "exclude")
            let explicitOfNames = stringListArgument(eqAnn, name: "of")
            let includedProps = filterPropertiesForGeneratedMethod(
                properties,
                includeAnnotationFQ: equalsAndHashCodeIncludeFQ,
                excludeAnnotationFQ: equalsAndHashCodeExcludeFQ,
                onlyExplicitlyIncluded: onlyIncluded,
                excludedNames: excludedNames,
                ofNames: explicitOfNames,
                symbols: symbols,
                interner: interner
            )
            addMethod(
                "equals", .equalsMethod(ownerClass: classID, properties: includedProps),
                parameterTypes: [types.nullableAnyType], parameterNames: ["other"],
                returnType: types.booleanType, additionalFlags: .overrideMember
            )
            addMethod(
                "hashCode", .hashCodeMethod(ownerClass: classID, properties: includedProps),
                returnType: types.intType, additionalFlags: .overrideMember
            )
        }

        func addConstructor(
            _ annotation: MetadataAnnotationRecord, properties: [SymbolID],
            defaultStaticName: String? = nil, runsInitializers: Bool = true
        ) {
            let staticName = stringArgument(annotation, name: "staticName") ?? defaultStaticName
            guard let visibility = accessLevel(from: annotation).visibility,
                  let constructor = synthesizeConstructorIfAbsent(
                      classSymbol: classSymbol, classType: classType, typeParamSymbols: typeParamSymbols,
                      propertyParameters: properties, visibility: staticName != nil ? .private : visibility,
                      runsInitializers: runsInitializers, context: context
                  )
            else { return }
            info.constructorSymbols.append(constructor)
            guard let staticName, !staticName.isEmpty else { return }
            let companion = ensureCompanionObject(for: classSymbol, info: &info, context: context)
            if let factory = synthesizeStaticFactory(
                name: staticName, companionID: companion, targetClassSymbol: classSymbol,
                targetConstructor: constructor, classType: classType, propertyParameters: properties,
                typeParamSymbols: typeParamSymbols, visibility: visibility, context: context
            ) {
                info.methodSymbols.append(factory)
            }
        }

        if let noArgsAnn = findAnnotation(classAnnotations, fqName: noArgsCtorFQ) {
            let force = boolArgument(noArgsAnn, name: "force") ?? false
            addConstructor(noArgsAnn, properties: [], runsInitializers: !force)
        }

        if let reqAnn = findAnnotation(classAnnotations, fqName: requiredArgsCtorFQ) ?? (hasData && !hasValue ? MetadataAnnotationRecord(annotationFQName: requiredArgsCtorFQ) : nil) {
            let requiredProps = properties.filter { propID in
                guard let propSym = symbols.symbol(propID) else { return false }
                let isVal = !propSym.flags.contains(.mutable)
                let hasNonNull = findAnnotation(symbols.annotations(for: propID), fqName: nonNullFQ) != nil
                return isVal || hasNonNull
            }
            addConstructor(reqAnn, properties: requiredProps, defaultStaticName: dataStaticCtor)
        }

        if let allAnn = findAnnotation(classAnnotations, fqName: allArgsCtorFQ) ?? (hasValue ? MetadataAnnotationRecord(annotationFQName: allArgsCtorFQ) : nil) {
            addConstructor(allAnn, properties: properties, defaultStaticName: valueStaticCtor)
        }

        if let builderAnn = findAnnotation(classAnnotations, fqName: builderFQ) {
            synthesizeBuilder(
                for: classSymbol,
                classType: classType,
                typeParamSymbols: typeParamSymbols,
                properties: properties,
                builderAnn: builderAnn,
                config: config,
                info: &info,
                context: context
            )
        }

        if classAnnotations.contains(where: { logAnnotations.contains($0.annotationFQName) }) {
            let logName = interner.intern(config.logFieldName)
            let ownerForLog: SymbolID = config.logFieldIsStatic
                ? ensureCompanionObject(for: classSymbol, info: &info, context: context)
                : classID
            if let ownerSym = symbols.symbol(ownerForLog) {
                let logFQ = ownerSym.fqName + [logName]
                let exists = symbols.lookupAll(fqName: logFQ).contains {
                    symbols.symbol($0)?.kind == .property && symbols.parentSymbol(for: $0) == ownerForLog
                }
                if !exists {
                    let logProp = symbols.defineSynthetic(
                        .property, logName, fqName: logFQ, parent: ownerForLog,
                        visibility: .private, additionalFlags: .static
                    )
                    symbols.setPropertyType(types.anyType, for: logProp)
                    info.logPropertySymbol = logProp
                }
            }
        }

        context.sema.lombokClasses[classID] = info
    }

    private static func synthesizeBuilder(
        for classSymbol: SemanticSymbol,
        classType: TypeID,
        typeParamSymbols: [SymbolID],
        properties: [SymbolID],
        builderAnn: MetadataAnnotationRecord,
        config: LombokConfigFile,
        info: inout LombokClassInfo,
        context: CompilerPluginSemaContext
    ) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let classID = classSymbol.id
        let className = interner.resolve(classSymbol.name)

        let rawBuilderClassPattern = stringArgument(builderAnn, name: "builderClassName")
            ?? config.builderClassName
        let resolvedBuilderClassName = rawBuilderClassPattern.replacingOccurrences(of: "*", with: className)
        let builderClassName = resolvedBuilderClassName.isEmpty ? "\(className)Builder" : resolvedBuilderClassName
        let builderMethodName = stringArgument(builderAnn, name: "builderMethodName") ?? "builder"
        let buildMethodName = stringArgument(builderAnn, name: "buildMethodName") ?? "build"
        let setterPrefix = stringArgument(builderAnn, name: "setterPrefix") ?? ""

        let builderNameInterned = interner.intern(builderClassName)
        let builderFQ = classSymbol.fqName + [builderNameInterned]

        let builderClassID: SymbolID
        if let existing = symbols.lookup(fqName: builderFQ) {
            builderClassID = existing
        } else {
            let defined = symbols.defineSynthetic(
                .class, builderNameInterned, fqName: builderFQ, parent: classID
            )
            builderClassID = defined
        }

        let builderSelf = context.nominalSelfType(for: builderClassID)
        let builderTypeParamSymbols = builderSelf.parameters
        let builderType = types.make(.classType(builderSelf.nominal))

        let initName = interner.intern("<init>")
        let ctorFQ = builderFQ + [initName]
        let builderCtorID: SymbolID
        if let existingCtor = symbols.lookupAll(fqName: ctorFQ).first(where: {
            symbols.symbol($0)?.kind == .constructor
                && symbols.parentSymbol(for: $0) == builderClassID
                && symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
        }) {
            builderCtorID = existingCtor
        } else {
            let ctorSym = symbols.defineSynthetic(
                .constructor, builderNameInterned, fqName: ctorFQ, parent: builderClassID
            )
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: builderType,
                    parameterTypes: [],
                    returnType: builderType,
                    valueParameterSymbols: [],
                    typeParameterSymbols: builderTypeParamSymbols,
                    classTypeParameterCount: builderTypeParamSymbols.count
                ),
                for: ctorSym
            )
            context.sema.pluginGeneratedConstructors[ctorSym] = PluginGeneratedConstructorInfo(
                runsInitializers: false
            )
            builderCtorID = ctorSym
        }

        var fieldPairs: [(builderProp: SymbolID, targetProp: SymbolID)] = []
        var setterMethods: [SymbolID] = []

        for targetPropID in properties {
            guard let targetPropSym = symbols.symbol(targetPropID) else { continue }
            let propNameStr = interner.resolve(targetPropSym.name)
            let propType = symbols.propertyType(for: targetPropID) ?? types.anyType

            let builderPropName = interner.intern(propNameStr)
            let builderPropFQ = builderFQ + [builderPropName]
            let builderPropID = symbols.defineSynthetic(
                .property, builderPropName, fqName: builderPropFQ, parent: builderClassID,
                visibility: .private, additionalFlags: .mutable
            )
            symbols.setPropertyType(propType, for: builderPropID)
            fieldPairs.append((builderProp: builderPropID, targetProp: targetPropID))

            let setterName = setterPrefix.isEmpty
                ? propNameStr
                : setterPrefix + capitalizeFirst(propNameStr)
            if let setterSym = defineMemberMethodIfAbsent(
                ownerSymbol: builderClassID,
                ownerFQName: builderFQ,
                name: setterName,
                parameterTypes: [propType],
                parameterNames: [propNameStr],
                returnType: builderType,
                receiverType: builderType,
                typeParamSymbols: builderTypeParamSymbols,
                visibility: .public,
                context: context
            ) {
                context.sema.lombokMethods[setterSym] = .builderSetter(
                    builderClass: builderClassID,
                    propertySymbol: builderPropID
                )
                setterMethods.append(setterSym)
            }
        }

        let buildSym: SymbolID
        if let synthesized = defineMemberMethodIfAbsent(
            ownerSymbol: builderClassID,
            ownerFQName: builderFQ,
            name: buildMethodName,
            parameterTypes: [],
            parameterNames: [],
            returnType: classType,
            receiverType: builderType,
            typeParamSymbols: builderTypeParamSymbols,
            visibility: .public,
            context: context
        ) {
            context.sema.lombokMethods[synthesized] = .builderBuildMethod(
                targetClass: classID,
                builderClass: builderClassID,
                fieldPairs: fieldPairs
            )
            buildSym = synthesized
        } else {
            let buildNameInterned = interner.intern(buildMethodName)
            buildSym = symbols.lookupAll(fqName: builderFQ + [buildNameInterned]).first ?? .invalid
        }

        let compID = ensureCompanionObject(for: classSymbol, info: &info, context: context)
        if let compSym = symbols.symbol(compID) {
            let compType = types.make(.classType(ClassType(
                classSymbol: compID,
                args: [],
                enclosingTypeArgs: [],
                nullability: .nonNull
            )))
            if let factorySym = defineMemberMethodIfAbsent(
                ownerSymbol: compID,
                ownerFQName: compSym.fqName,
                name: builderMethodName,
                parameterTypes: [],
                parameterNames: [],
                returnType: builderType,
                receiverType: compType,
                typeParamSymbols: typeParamSymbols,
                visibility: .public,
                context: context
            ) {
                context.sema.lombokMethods[factorySym] = .builderFactoryMethod(
                    builderClass: builderClassID,
                    builderConstructor: builderCtorID
                )
                info.methodSymbols.append(factorySym)
            }
        }

        let builderInfo = LombokBuilderClassInfo(
            builderClassSymbol: builderClassID,
            constructorSymbol: builderCtorID,
            setterMethods: setterMethods,
            buildMethod: buildSym
        )
        info.builderInfo = builderInfo
        context.sema.lombokBuilderClasses[classID] = builderInfo
    }

    private static func synthesizeConstructorIfAbsent(
        classSymbol: SemanticSymbol,
        classType: TypeID,
        typeParamSymbols: [SymbolID],
        propertyParameters: [SymbolID],
        visibility: Visibility,
        runsInitializers: Bool,
        context: CompilerPluginSemaContext
    ) -> SymbolID? {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let classID = classSymbol.id
        let initName = interner.intern("<init>")
        let ctorFQ = classSymbol.fqName + [initName]

        guard LeanParser.lombokMatchingCallable(
            in: symbols.lookupAll(fqName: ctorFQ),
            kind: .constructor,
            owner: classID,
            arity: propertyParameters.count,
            symbols: symbols
        ) == nil else { return nil }

        let superCtor = resolveSuperNoArgConstructor(for: classID, context: context)

        let ctorSymbol = symbols.defineSynthetic(
            .constructor, classSymbol.name, fqName: ctorFQ, parent: classID,
            visibility: visibility
        )

        var paramTypes: [TypeID] = []
        var valueParams: [SymbolID] = []
        for propID in propertyParameters {
            guard let propSym = symbols.symbol(propID) else { continue }
            let propType = symbols.propertyType(for: propID) ?? types.anyType
            let pSym = symbols.defineSynthetic(
                .valueParameter, propSym.name, fqName: ctorFQ + [propSym.name], parent: ctorSymbol,
                visibility: .private
            )
            paramTypes.append(propType)
            valueParams.append(pSym)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: classType,
                parameterTypes: paramTypes,
                returnType: classType,
                valueParameterSymbols: valueParams,
                valueParameterHasDefaultValues: Array(repeating: false, count: paramTypes.count),
                valueParameterIsVararg: Array(repeating: false, count: paramTypes.count),
                typeParameterSymbols: typeParamSymbols,
                classTypeParameterCount: typeParamSymbols.count
            ),
            for: ctorSymbol
        )

        if let superCtor {
            context.bindings.bindConstructorDelegationCall(
                ctorSymbol,
                binding: CallBinding(
                    chosenCallee: superCtor,
                    substitutedTypeArguments: [],
                    parameterMapping: [:]
                )
            )
        }

        context.sema.pluginGeneratedConstructors[ctorSymbol] = PluginGeneratedConstructorInfo(
            runsInitializers: runsInitializers,
            propertyParameters: propertyParameters
        )
        return ctorSymbol
    }

    private static func resolveSuperNoArgConstructor(
        for classID: SymbolID,
        context: CompilerPluginSemaContext
    ) -> SymbolID? {
        let symbols = context.symbols
        guard let superclass = LeanParser.lombokSuperclass(
            in: symbols.directSupertypes(for: classID),
            symbols: symbols
        ), let superclassInfo = symbols.symbol(superclass) else { return nil }
        let initName = context.interner.intern("<init>")
        return LeanParser.lombokMatchingCallable(
            in: symbols.lookupAll(fqName: superclassInfo.fqName + [initName]),
            kind: .constructor,
            owner: superclass,
            arity: 0,
            symbols: symbols
        )
    }

    private static func synthesizeStaticFactory(
        name: String,
        companionID: SymbolID,
        targetClassSymbol: SemanticSymbol,
        targetConstructor: SymbolID,
        classType: TypeID,
        propertyParameters: [SymbolID],
        typeParamSymbols: [SymbolID],
        visibility: Visibility,
        context: CompilerPluginSemaContext
    ) -> SymbolID? {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        guard let compSym = symbols.symbol(companionID) else { return nil }
        let compType = types.make(.classType(ClassType(
            classSymbol: companionID,
            args: [],
            enclosingTypeArgs: [],
            nullability: .nonNull
        )))
        var paramTypes: [TypeID] = []
        var paramNames: [String] = []
        for propID in propertyParameters {
            guard let propSym = symbols.symbol(propID) else { continue }
            paramTypes.append(symbols.propertyType(for: propID) ?? types.anyType)
            paramNames.append(interner.resolve(propSym.name))
        }
        guard let methodSym = defineMemberMethodIfAbsent(
            ownerSymbol: companionID,
            ownerFQName: compSym.fqName,
            name: name,
            parameterTypes: paramTypes,
            parameterNames: paramNames,
            returnType: classType,
            receiverType: compType,
            typeParamSymbols: typeParamSymbols,
            visibility: visibility,
            context: context
        ) else {
            return nil
        }
        context.sema.lombokMethods[methodSym] = .staticConstructorFactory(
            targetClass: targetClassSymbol.id,
            constructorSymbol: targetConstructor
        )
        return methodSym
    }

    private static func ensureCompanionObject(
        for classSymbol: SemanticSymbol,
        info: inout LombokClassInfo,
        context: CompilerPluginSemaContext
    ) -> SymbolID {
        let symbols = context.symbols
        let interner = context.interner
        let classID = classSymbol.id
        if let existing = symbols.companionObjectSymbol(for: classID) {
            info.companionSymbol = existing
            return existing
        }
        let compName = interner.intern("Companion")
        let compID = symbols.defineSynthetic(
            .object, compName, fqName: classSymbol.fqName + [compName], parent: classID
        )
        symbols.setCompanionObjectSymbol(compID, for: classID)
        info.companionSymbol = compID
        return compID
    }

    private static func collectInstanceProperties(
        of classID: SymbolID,
        symbols: SymbolTable
    ) -> [SymbolID] {
        symbols.declaredChildren(of: classID).filter { childID in
            guard let sym = symbols.symbol(childID) else { return false }
            return sym.kind == .property
                && !sym.flags.contains(.synthetic)
                && !sym.flags.contains(.static)
        }
    }

    private static func defineMemberMethodIfAbsent(
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        name: String,
        parameterTypes: [TypeID],
        parameterNames: [String],
        returnType: TypeID,
        receiverType: TypeID,
        typeParamSymbols: [SymbolID],
        visibility: Visibility,
        additionalFlags: SymbolFlags = [],
        context: CompilerPluginSemaContext
    ) -> SymbolID? {
        let symbols = context.symbols
        let interner = context.interner
        let methodName = interner.intern(name)
        let methodFQ = ownerFQName + [methodName]

        guard LeanParser.lombokMatchingCallable(
            in: symbols.lookupAll(fqName: methodFQ),
            kind: .function,
            owner: ownerSymbol,
            arity: parameterTypes.count,
            symbols: symbols
        ) == nil else { return nil }

        let methodSym = symbols.defineSynthetic(
            .function, methodName, fqName: methodFQ, parent: ownerSymbol,
            visibility: visibility, additionalFlags: additionalFlags
        )

        var valueParams: [SymbolID] = []
        for paramName in parameterNames {
            let pInterned = interner.intern(paramName)
            let pSym = symbols.defineSynthetic(
                .valueParameter, pInterned, fqName: methodFQ + [pInterned], parent: methodSym,
                visibility: .private
            )
            valueParams.append(pSym)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: parameterTypes,
                returnType: returnType,
                valueParameterSymbols: valueParams,
                valueParameterHasDefaultValues: Array(repeating: false, count: parameterTypes.count),
                valueParameterIsVararg: Array(repeating: false, count: parameterTypes.count),
                typeParameterSymbols: typeParamSymbols,
                classTypeParameterCount: typeParamSymbols.count
            ),
            for: methodSym
        )
        return methodSym
    }

    private enum LombokAccessLevel {
        case `public`
        case `protected`
        case package
        case `private`
        case none

        var visibility: Visibility? {
            switch self {
            case .public: return .public
            case .protected: return .protected
            case .package: return .internal
            case .private: return .private
            case .none: return nil
            }
        }
    }

    private struct AccessorSettings {
        var fluent: Bool
        var chain: Bool
        var prefixes: [String]
    }

    // Read through the same descriptor that was checked, and bound the
    // actual byte stream as well as the initial size (the file may grow).
    static func readLombokConfig(_ path: String) -> String? {
        let limit = 1024 * 1024
        guard !path.isEmpty, !path.utf8.contains(0) else { return nil }
        var info = stat()
        // Avoid opening known devices/FIFOs. The descriptor check below is
        // authoritative; NONBLOCK also prevents a substituted FIFO blocking.
        guard lstat(path, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG)
        else { return nil }
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { _ = close(fd) }
        guard fstat(fd, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_size >= 0, Int64(info.st_size) <= Int64(limit)
        else { return nil }

        var bytes = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let requested = min(buffer.count, limit - bytes.count + 1)
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, requested) }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { return String(data: bytes, encoding: .utf8) }
            guard count <= limit - bytes.count else { return nil }
            bytes.append(contentsOf: buffer.prefix(count))
        }
    }

    private static func loadLombokConfig(
        paths: [String], snapshot: LombokConfigSnapshot?
    ) -> LombokConfigFile {
        var loadedFiles: [[String]] = []
        if let snapshot, snapshot.paths == paths {
            loadedFiles = snapshot.contents.compactMap { $0?.components(separatedBy: .newlines) }
        } else {
            for rawPath in paths {
                guard let content = readLombokConfig(rawPath) else { continue }
                loadedFiles.append(content.components(separatedBy: .newlines))
            }
        }

        return requireLeanResult(LeanParser.lombokConfig(files: loadedFiles))
    }

    private static func isLombokAnnotation(_ fqName: String) -> Bool {
        fqName.hasPrefix("lombok.")
    }

    private static func findAnnotation(
        _ annotations: [MetadataAnnotationRecord],
        fqName: String
    ) -> MetadataAnnotationRecord? {
        annotations.first { $0.annotationFQName == fqName }
    }

    private static func accessLevel(from annotation: MetadataAnnotationRecord) -> LombokAccessLevel {
        for arg in annotation.arguments {
            let trimmed = arg.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("access") || trimmed.hasPrefix("value") || !trimmed.contains("=") {
                if trimmed.contains("NONE") { return .none }
                if trimmed.contains("PRIVATE") { return .private }
                if trimmed.contains("PROTECTED") { return .protected }
                if trimmed.contains("PACKAGE") { return .package }
                if trimmed.contains("PUBLIC") { return .public }
            }
        }
        return .public
    }

    private static func parseAccessors(
        from annotations: [MetadataAnnotationRecord],
        defaults: AccessorSettings
    ) -> AccessorSettings {
        guard let ann = findAnnotation(annotations, fqName: accessorsFQ)
            ?? findAnnotation(annotations, fqName: accessorsAltFQ)
        else { return defaults }
        var result = defaults
        if let fluent = boolArgument(ann, name: "fluent") {
            result.fluent = fluent
            if fluent && boolArgument(ann, name: "chain") == nil {
                result.chain = true
            }
        }
        if let chain = boolArgument(ann, name: "chain") {
            result.chain = chain
        }
        let prefixes = stringListArgument(ann, name: "prefix")
        if !prefixes.isEmpty {
            result.prefixes = prefixes
        }
        return result
    }

    private static func argumentValues(_ annotation: MetadataAnnotationRecord, name: String) -> [String] {
        annotation.arguments.compactMap { argument in
            guard let equals = argument.firstIndex(of: "="),
                  argument[..<equals].trimmingCharacters(in: .whitespacesAndNewlines) == name
            else { return nil }
            return argument[argument.index(after: equals)...].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func boolArgument(_ annotation: MetadataAnnotationRecord, name: String) -> Bool? {
        argumentValues(annotation, name: name).first.flatMap(parseBool)
    }

    private static func stringArgument(_ annotation: MetadataAnnotationRecord, name: String) -> String? {
        argumentValues(annotation, name: name).first.map(unquoteString)
    }

    private static func stringListArgument(_ annotation: MetadataAnnotationRecord, name: String) -> [String] {
        var values: [String] = []
        for raw in argumentValues(annotation, name: name) {
            let stripped = raw
                .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                .replacingOccurrences(of: "arrayOf(", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: ")"))
            for part in stripped.split(separator: ",") {
                let s = unquoteString(String(part).trimmingCharacters(in: .whitespacesAndNewlines))
                if !s.isEmpty { values.append(s) }
            }
        }
        return values
    }

    private static func parseBool(_ str: String) -> Bool? {
        switch str.lowercased() {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    private static func unquoteString(_ str: String) -> String {
        if str.count >= 2, str.hasPrefix("\""), str.hasSuffix("\"") {
            return String(str.dropFirst().dropLast())
        }
        return str
    }

    private static func filterPropertiesForGeneratedMethod(
        _ properties: [SymbolID],
        includeAnnotationFQ: String,
        excludeAnnotationFQ: String,
        onlyExplicitlyIncluded: Bool,
        excludedNames: [String],
        ofNames: [String],
        symbols: SymbolTable,
        interner: StringInterner
    ) -> [SymbolID] {
        var input: [UInt8] = []
        appendLombokSelectionU64(&input, UInt64(properties.count))
        for propID in properties {
            let propSym = symbols.symbol(propID)
            let name = propSym.map { interner.resolve($0.name) } ?? ""
            appendLombokSelectionFrame(&input, [UInt8](name.utf8))
            let annotations = symbols.annotations(for: propID)
            input.append(findAnnotation(annotations, fqName: includeAnnotationFQ) != nil ? 1 : 0)
            input.append(findAnnotation(annotations, fqName: excludeAnnotationFQ) != nil ? 1 : 0)
            input.append(propSym == nil ? 0 : 1)
        }
        appendLombokSelectionStringList(&input, ofNames)
        appendLombokSelectionStringList(&input, excludedNames)
        input.append(onlyExplicitlyIncluded ? 1 : 0)

        let indexes = requireLeanResult(LeanParser.lombokPropertySelection(bytes: input))
        var selected: [SymbolID] = []
        selected.reserveCapacity(indexes.count)
        var previous = -1
        for index in indexes {
            guard index > previous, index < properties.count else {
                preconditionFailure("Lean Lombok property selection returned invalid indexes")
            }
            selected.append(properties[index])
            previous = index
        }
        return selected
    }

    private static func appendLombokSelectionStringList(_ bytes: inout [UInt8], _ values: [String]) {
        appendLombokSelectionU64(&bytes, UInt64(values.count))
        for value in values {
            appendLombokSelectionFrame(&bytes, [UInt8](value.utf8))
        }
    }

    private static func appendLombokSelectionFrame(_ bytes: inout [UInt8], _ payload: [UInt8]) {
        appendLombokSelectionU64(&bytes, UInt64(payload.count))
        bytes.append(contentsOf: payload)
    }

    private static func appendLombokSelectionU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func isBooleanType(_ typeID: TypeID, types: TypeSystem) -> Bool {
        if typeID == types.booleanType { return true }
        if case .primitive(.boolean, _) = types.kind(of: typeID) { return true }
        return false
    }

    private static func capitalizeFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + String(s.dropFirst())
    }
}
