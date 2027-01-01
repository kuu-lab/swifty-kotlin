import Foundation

struct JVMTextLibraryMethod {
    var method: JVMForeignMethod
    var declarations: [ValueParamDecl]
    var extensionReceiver: JVMValueType? = nil
    var adaptation: String? = nil

    // The existing Regex extension call maps its first value argument to
    // the physical Regex member receiver. Keep one physical shape for both
    // direct and reference emission.
    var regexExtensionMember: JVMForeignMethod {
        let parameters = [JVMTextOperation.sequence] + method.parameters.dropFirst(2)
        let name = method.name == "contains" ? "containsMatchIn" : method.name
        return JVMForeignMethod(owner: "kotlin/text/Regex", name: name,
            descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + method.result.descriptor,
            parameters: parameters, result: method.result, isStatic: false,
            isInterface: false, isAbstract: false)
    }
}

enum JVMRangeGetterABI {
    static func portableResult(owner: String, property: String) -> JVMValueType? {
        guard ["start", "endInclusive", "endExclusive"].contains(property) else { return nil }
        let boxedType: String
        switch owner {
        case "kotlin/ranges/IntRange": boxedType = "java/lang/Integer"
        case "kotlin/ranges/LongRange": boxedType = "java/lang/Long"
        case "kotlin/ranges/CharRange": boxedType = "java/lang/Character"
        default: return nil
        }
        return .reference(boxedType, nullable: false)
    }
}

extension JVMProgramBuilder {
    func catalogNominalMatches(_ id: DeclID, fileID: FileID, names: [[String]]) -> Bool {
        guard context.jvmStdlibDeclarationFiles.contains(fileID),
              let symbol = sema.bindings.declSymbol(for: id),
              let declaration = sema.symbols.symbol(symbol)
        else { return false }
        return names.contains(declaration.fqName.map(context.interner.resolve))
    }

    /// A source-only foreign companion must have an exact physical field
    /// declared by the catalog entry. A loaded physical owner is authoritative
    /// even if its field is unavailable or incompatible.
    func catalogCompanionField(for ownerSymbol: SymbolID) throws -> JVMField? {
        let symbols = sema.symbols
        guard !context.options.stdlibOnly,
              let owner = symbols.symbol(ownerSymbol), owner.kind == .class,
              let file = owner.declSite?.start.file,
              context.jvmStdlibDeclarationFiles.contains(file),
              let field = context.jvmTextLibraryBindings[file]?.companionSingletonField,
              let companionSymbol = symbols.companionObjectSymbol(for: ownerSymbol),
              let companion = symbols.symbol(companionSymbol), companion.kind == .object,
              symbols.parentSymbol(for: companionSymbol) == ownerSymbol,
              let catalogFile = ast.files.first(where: { $0.fileID == file }),
              catalogFile.topLevelDecls.contains(where: { id in
                  guard sema.bindings.declSymbol(for: id) == ownerSymbol,
                        case let .classDecl(declaration) = ast.arena.decl(id),
                        let companionID = declaration.companionObject,
                        case let .objectDecl(companionDeclaration) = ast.arena.decl(companionID)
                  else { return false }
                  // A named/default companion may have been predeclared
                  // without a semantic declSite. The actual authored AST
                  // declaration must still bind to that exact symbol.
                  return companionDeclaration.range.start.file == file
                      && sema.bindings.declSymbol(for: companionID) == companionSymbol
              }),
              context.interner.resolve(companion.name) == field.name,
              try className(ownerSymbol) == field.owner,
              try className(companionSymbol) == field.companion,
              context.jvmImports?.classes[field.owner] == nil,
              context.jvmImports?.hierarchyClassInfo(field.owner) == nil
        else { return nil }
        return JVMField(owner: field.owner, name: field.name,
                        type: .reference(field.companion, nullable: false), access: 0x19)
    }

    /// Match a declared mutable catalog property to its actual mapped Java
    /// accessor pair. The catalog declaration authorizes the logical property;
    /// a loaded classfile, never a synthesized setter, supplies its JVM ABI.
    func catalogMappedMutableProperty(for symbol: SymbolID) -> JVMProperty? {
        let symbols = sema.symbols
        guard !context.options.stdlibOnly,
              let property = symbols.symbol(symbol), property.kind == .property,
              property.flags.contains(.mutable), property.visibility == .public,
              (symbols.propertySetterVisibility(for: symbol) ?? .public) == .public,
              let parent = symbols.parentSymbol(for: symbol),
              let nominal = symbols.symbol(parent), nominal.kind == .class,
              let file = property.declSite?.start.file, nominal.declSite?.start.file == file,
              context.jvmStdlibDeclarationFiles.contains(file),
              let catalogFile = ast.files.first(where: { $0.fileID == file }),
              catalogFile.topLevelDecls.contains(where: { id in
                  guard sema.bindings.declSymbol(for: id) == parent,
                        case let .classDecl(declaration) = ast.arena.decl(id)
                  else { return false }
                  return declaration.memberProperties.contains { member in
                      guard sema.bindings.declSymbol(for: member) == symbol,
                            case let .propertyDecl(source) = ast.arena.decl(member)
                      else { return false }
                      return source.range.start.file == file && source.isVar
                          && source.receiverType == nil && source.contextReceivers.isEmpty
                          && source.typeParams.isEmpty && source.delegateExpression == nil
                          && source.getter != nil && source.setter != nil
                  }
              }),
              let sourceOwner = try? className(parent),
              let physicalOwner = JVMClasspathIndex.builtinName(sourceOwner),
              physicalOwner != sourceOwner,
              let imports = context.jvmImports, imports.hasClassFile(physicalOwner),
              let info = imports.hierarchyClassInfo(physicalOwner), info.name == physicalOwner,
              let semanticType = symbols.propertyType(for: symbol),
              let propertyType = try? type(semanticType)
        else { return nil }
        let name = context.interner.resolve(property.name)
        guard let (getter, setter) = Self.catalogMappedMutableAccessors(
            in: info, name: name, type: propertyType
        ) else { return nil }
        return JVMProperty(name: name, type: propertyType, getter: getter,
                           setter: setter, field: nil, modifiers: [.public])
    }

    static func catalogMappedMutableAccessors(
        in info: JVMClassInfo, name: String, type: JVMValueType
    ) -> (JVMForeignMethod, JVMForeignMethod)? {
        guard info.flags & 1 != 0, !info.hasKotlinMetadata, !info.isInterface else { return nil }
        func ordinary(_ method: JVMForeignMethod) -> Bool {
            method.owner == info.name && !method.isStatic && !method.isInterface
                && !method.isAbstract && !method.isProtected && !method.isPackagePrivate
                && !method.isSynthetic && !method.isSuspend && !method.isVarargs
                && !method.isSpecial && !method.takesReceiverAsArgument && !method.isAccessorlessField
        }
        let getters = info.methods.filter {
            ordinary($0) && JVMClasspathIndex.javaGetterPropertyName($0.name) == name
                && $0.parameters.isEmpty && $0.result.descriptor == type.descriptor
                && $0.descriptor == "()" + type.descriptor
        }
        guard getters.count == 1, let getter = getters.first else { return nil }
        let setterName = "set" + getter.name.dropFirst(3)
        let setters = info.methods.filter {
            ordinary($0) && $0.name == setterName && $0.parameters.count == 1
                && $0.parameters[0].descriptor == type.descriptor && $0.result == .unit
                && $0.descriptor == "(" + type.descriptor + ")V"
        }
        guard setters.count == 1, let setter = setters.first else { return nil }
        return (getter, setter)
    }

    /// Duration's value-class identity must be read before conversion to the
    /// legacy JVM long carrier. The same logical encoding names companion
    /// results, properties, the operator catalog, and direct plus calls.
    private func durationMangleElement(_ semantic: TypeID) -> String? {
        guard case let .classType(value) = sema.types.kind(of: semantic),
              let name = sema.symbols.symbol(value.classSymbol)?.fqName,
              name == KnownCompilerNames(interner: context.interner).kotlinTimeDurationFQName else { return nil }
        return "L" + name.map(context.interner.resolve).joined(separator: ".")
            + (value.nullability == .nonNull ? "" : "?") + ";"
    }

    private func durationReturnMangledName(_ name: String, semantic: TypeID) -> String? {
        durationMangleElement(semantic).map { name + "-" + JVMNameHash.suffix(":" + $0) }
    }

    // The public bundled Duration plus/minus/compareTo contracts use parameter-only
    // mangling (plus/minus intentionally omit the value-class return element).
    func durationParameterMangledName(_ name: String, symbol: SymbolID) -> String? {
        guard let signature = sema.symbols.functionSignature(for: symbol) else { return nil }
        let elements = signature.parameterTypes.map { durationMangleElement($0) ?? "_" }
        guard elements.contains(where: { $0 != "_" }) else { return nil }
        return name + "-" + JVMNameHash.suffix(elements.joined())
    }

    func prepareTextLibrary() throws {
        func externalJvmName(for symbol: SymbolID) -> String? {
            guard let raw = sema.symbols.annotations(for: symbol)
                .first(where: { $0.annotationFQName == KnownCompilerAnnotation.jvmName.qualifiedName })?.arguments.first,
                let literal = raw.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines),
                let data = ("[" + literal + "]").data(using: .utf8),
                let names = try? JSONSerialization.jsonObject(with: data) as? [String],
                let name = names.first
            else { return nil }
            return name
        }

        func method(_ symbol: SymbolID, owner: String, name: String, declarations: [ValueParamDecl], interface: Bool = false, extensionReceiver: JVMValueType? = nil, adaptation: String? = nil, staticMember: Bool = false, physicalResult: JVMValueType? = nil) throws {
            guard let signature = sema.symbols.functionSignature(for: symbol) else { return }
            let explicitName = staticMember ? externalJvmName(for: symbol) : nil
            let resolvedName = explicitName ?? name
            let signatureParameters = try signature.parameterTypes.map(type)
            let signatureResult = resolvedName == "<init>" ? JVMValueType.reference(owner, nullable: false) : try type(signature.returnType)
            func durationPhysical(_ type: JVMValueType) -> JVMValueType {
                type.referenceName == "kotlin/time/Duration" && !type.isNullable ? .long : type
            }
            let mapsDurationValues = owner == "kotlin/time/Duration"
                || owner == "kotlin/time/Duration$Companion"
                || owner == "kotlin/time/DurationKt"
                || owner == "kotlin/time/MeasureTimeKt"
            let parameters = mapsDurationValues ? signatureParameters.map(durationPhysical) : signatureParameters
            let result: JVMValueType
            if let physicalResult {
                result = physicalResult
            } else if owner == "kotlin/collections/CharIterator", resolvedName == "next" {
                result = .reference("java/lang/Character", nullable: false)
            } else {
                result = mapsDurationValues ? durationPhysical(signatureResult) : signatureResult
            }
            var explicitParameters = parameters
            for (index, declaration) in declarations.enumerated() where declaration.isVararg {
                let parameter = parameters[index]
                guard parameter.referenceName?.hasPrefix("[") != true else { continue }
                let component: JVMValueType
                if case .primitive(_, .nonNull) = sema.types.kind(of: signature.parameterTypes[index]),
                   JVMClasspathIndex.primitiveArrays.values.contains(parameter) {
                    component = try varargComponentType(signature.parameterTypes[index])
                } else {
                    component = parameter.boxedCarrier
                }
                explicitParameters[index] = .reference("[" + component.descriptor, nullable: false)
            }
            let params = (extensionReceiver.map { [$0] } ?? []) + explicitParameters
            let jvmName: String
            if case .unsignedArray? = extensionReceiver,
               ["kotlin/collections/ArraysKt", "kotlin/collections/UArraysKt", "kotlin/collections/unsigned/UArraysKt"].contains(owner) {
                let hashArguments = params.map(valueClassMangleElement).joined()
                jvmName = explicitName ?? name + "-" + JVMNameHash.suffix(hashArguments)
            } else if owner == "kotlin/time/Duration$Companion",
                      let mangled = durationReturnMangledName(resolvedName, semantic: signature.returnType) {
                // Companion declarations have ordinary parameters; only the
                // logical value-class return type contributes to the suffix.
                jvmName = mangled
            } else if params.contains(where: { $0.unsignedName != nil }) {
                jvmName = resolvedName + "$unsigned$" + JVMNameHash.suffix(params.map { ($0.unsignedName ?? "_") + ($0.isNullable ? "?" : "") }.joined())
            } else {
                jvmName = resolvedName
            }
            var foreign = JVMForeignMethod(owner: owner, name: jvmName, descriptor: "(" + params.map(\.descriptor).joined() + ")" + (resolvedName == "<init>" ? "V" : result.descriptor), parameters: params, result: result, isStatic: staticMember || extensionReceiver != nil, isInterface: interface, isAbstract: false)
            foreign.isSuspend = signature.isSuspend
            textLibraryMethods[symbol] = JVMTextLibraryMethod(method: foreign, declarations: declarations, extensionReceiver: extensionReceiver, adaptation: adaptation)
        }
        func valueClassMangleElement(_ type: JVMValueType) -> String {
            guard let name = type.unsignedName else { return "_" }
            return "L" + name.replacingOccurrences(of: "/", with: ".") + (type.isNullable ? "?" : "") + ";"
        }
        func members(_ ids: [DeclID], _ properties: [DeclID], owner: String, interface: Bool) throws {
            for id in ids {
                guard case let .funDecl(f) = ast.arena.decl(id), let symbol = sema.bindings.declSymbol(for: id) else { continue }
                let name = context.interner.resolve(f.name)
                if owner == "java/util/Map", name == "set" { continue }
                let aliases = ["get": "charAt", "set": "setCharAt", "deleteAt": "deleteCharAt", "deleteRange": "delete", "setRange": "replace"]
                let methodName: String
                if owner == "kotlin/collections/CharIterator", name == "next" {
                    methodName = "nextChar"
                } else if owner == "java/util/List", name == "removeAt" {
                    methodName = "remove"
                } else if owner == "java/lang/StringBuilder" {
                    methodName = aliases[name] ?? name
                } else {
                    methodName = name
                }
                let adaptation = owner == "kotlin/collections/CharIterator" && name == "next"
                    ? "charIteratorNext"
                    : owner == "java/lang/StringBuilder" ? name : nil
                try method(symbol, owner: owner, name: methodName, declarations: f.valueParams, interface: interface, adaptation: adaptation)
            }
            for id in properties {
                guard case let .propertyDecl(p) = ast.arena.decl(id), let symbol = sema.bindings.declSymbol(for: id), let semantic = sema.symbols.propertyType(for: symbol) else { continue }
                let name = context.interner.resolve(p.name), type = try type(semantic)
                if p.modifiers.contains(.const),
                   let companion = context.jvmTextLibraryBindings[p.range.start.file]?.companionSingletonField,
                   owner == companion.companion {
                    if let physical = context.jvmImports?.hierarchyClassInfo(companion.owner),
                       !physical.fields.contains(where: {
                           $0.name == name && $0.descriptor == type.descriptor && !$0.inherited
                               && $0.isPublic && $0.isStatic && $0.isFinal
                       }) { continue }
                    textLibraryFields[symbol] = JVMField(owner: companion.owner, name: name, type: type, access: 0x19)
                    continue
                }
                if owner == "kotlin/time/Duration$Companion", ["ZERO", "INFINITE"].contains(name) {
                    guard let getter = durationReturnMangledName("get" + name, semantic: semantic) else { continue }
                    textLibraryProperties[symbol] = JVMForeignMethod(owner: owner, name: getter, descriptor: "()J", parameters: [], result: .long, isStatic: false, isInterface: interface, isAbstract: false)
                    continue
                }
                if owner == "kotlin/time/Duration",
                   name == "absoluteValue" || name.hasPrefix("inWhole") {
                    let getterBase = "get" + name.prefix(1).uppercased() + name.dropFirst()
                    let getter: String
                    if name == "absoluteValue" {
                        guard let mangled = durationReturnMangledName(getterBase, semantic: semantic) else { continue }
                        getter = mangled
                    } else {
                        getter = getterBase + "-impl"
                    }
                    let result: JVMValueType = name == "absoluteValue" ? .long : type
                    textLibraryProperties[symbol] = JVMForeignMethod(
                        owner: owner,
                        name: getter,
                        descriptor: "(J)" + result.descriptor,
                        parameters: [.long],
                        result: result,
                        isStatic: true,
                        isInterface: false,
                        isAbstract: false
                    )
                    continue
                }
                let jvmName: String
                switch (owner.hasPrefix("java/util/"), name) {
                case (true, "size"): jvmName = "size"
                case (true, "keys"): jvmName = "keySet"
                case (true, "values"): jvmName = "values"
                default:
                    jvmName = ["java/lang/StringBuilder", "kotlin/text/MatchGroupCollection", "java/util/Collection"].contains(owner) && ["length", "size"].contains(name) ? name : "get" + name.prefix(1).uppercased() + name.dropFirst()
                }
                let result: JVMValueType = JVMRangeGetterABI.portableResult(owner: owner, property: name) ?? type
                textLibraryProperties[symbol] = JVMForeignMethod(owner: owner, name: jvmName, descriptor: "()" + result.descriptor, parameters: [], result: result, isStatic: false, isInterface: interface, isAbstract: false)
            }
        }
        // These declarations use the Java overload for signed and reference
        // arrays. Unsigned arrays still bind through the Kotlin facade/mangling.
        func usesJavaArrayToString(facade: String?, name: String, receiver: JVMValueType?) -> Bool {
            facade == "kotlin/collections/ArraysKt"
                && name == "contentToString" && receiver != nil && receiver?.unsignedName == nil
        }

        func visit(_ ids: [DeclID], catalog: JVMTextLibrarySourceBinding? = nil) throws {
            for id in ids {
                switch ast.arena.decl(id) {
                case let .funDecl(f):
                    guard let catalog, let symbol = sema.bindings.declSymbol(for: id) else { continue }
                    if f.isInline, catalog.inlineBodyOnly {
                        inlineDeclarations[symbol] = f
                        continue
                    }
                    // Runtime facades are registered separately, once. Only
                    // explicitly catalogued legacy owners use this visitor.
                    guard catalog.runtimeFacade == nil,
                          let signature = sema.symbols.functionSignature(for: symbol) else { continue }
                    let source = context.interner.resolve(f.name)
                    guard let owner = catalog.legacyFunctionFacadeOverrides?[source] ?? catalog.legacyFunctionFacade else { continue }
                    let receiverType = try signature.receiverType.map(type)
                    let adaptation = catalog.legacyTextLibraryBinding == .regex
                        ? (source == "toRegex" ? "toRegex" : source != "get" ? "regexExtension" : nil)
                        : nil
                    try method(symbol, owner: owner, name: source, declarations: f.valueParams, extensionReceiver: receiverType, adaptation: adaptation, staticMember: true)
                case let .classDecl(c):
                    guard let symbol = sema.bindings.declSymbol(for: id) else { continue }
                    let source = try className(symbol), owner = JVMClasspathIndex.builtinName(source) ?? source
                    try members(c.memberFunctions, c.memberProperties, owner: owner, interface: false)
                    if source != "kotlin/text/RegexOption" {
                        let parent = sema.symbols.symbol(symbol)!
                        for constructor in sema.symbols.lookupAll(fqName: parent.fqName + [context.interner.intern("<init>")]) {
                            let site = sema.symbols.symbol(constructor)?.declSite
                            let params = site == c.range ? c.primaryConstructorParams : c.secondaryConstructors.first { $0.range == site }?.valueParams ?? []
                            try method(constructor, owner: owner, name: "<init>", declarations: params)
                        }
                    }
                    try visit(c.nestedClasses + c.nestedObjects)
                    if let companion = c.companionObject { try visit([companion]) }
                case let .interfaceDecl(c):
                    guard let symbol = sema.bindings.declSymbol(for: id) else { continue }
                    let source = try className(symbol), owner = JVMClasspathIndex.builtinName(source) ?? source
                    try members(c.memberFunctions, c.memberProperties, owner: owner, interface: true)
                    try visit(c.nestedClasses + c.nestedObjects)
                case let .objectDecl(c):
                    guard let symbol = sema.bindings.declSymbol(for: id) else { continue }
                    try members(c.memberFunctions, c.memberProperties, owner: className(symbol), interface: false)
                default: break
                }
            }
        }
        func registerCollectionFactory(_ id: DeclID) throws {
            guard case let .funDecl(declaration) = ast.arena.decl(id),
                  let symbol = sema.bindings.declSymbol(for: id),
                  let signature = sema.symbols.functionSignature(for: symbol),
                  signature.receiverType == nil,
                  sema.symbols.symbol(symbol)?.fqName == [
                      context.interner.intern("kotlin"),
                      context.interner.intern("collections"),
                      declaration.name,
                  ]
            else { return }
            let name = context.interner.resolve(declaration.name)
            let owner: String
            switch name {
            case "arrayListOf", "listOf", "listOfNotNull", "mutableListOf", "emptyList":
                owner = "kotlin/collections/CollectionsKt"
            case "setOf", "setOfNotNull", "mutableSetOf", "hashSetOf", "linkedSetOf", "emptySet":
                owner = "kotlin/collections/SetsKt"
            case "mapOf", "mutableMapOf", "emptyMap":
                owner = "kotlin/collections/MapsKt"
            default:
                return
            }
            try method(symbol, owner: owner, name: name, declarations: declaration.valueParams,
                       adaptation: "collectionFactory", staticMember: true)
        }
        func registerMapEntryComponent(_ id: DeclID) throws {
            guard case let .funDecl(declaration) = ast.arena.decl(id),
                  let symbol = sema.bindings.declSymbol(for: id),
                  let signature = sema.symbols.functionSignature(for: symbol)
            else { return }
            let source = context.interner.resolve(declaration.name)
            guard ["component1", "component2"].contains(source) else { return }
            let owner = "java/util/Map$Entry"
            let name = source == "component1" ? "getKey" : "getValue"
            let result = try type(signature.returnType)
            var method = JVMForeignMethod(owner: owner, name: name, descriptor: "()" + result.descriptor, parameters: [], result: result, isStatic: false, isInterface: true, isAbstract: false)
            method.isSuspend = signature.isSuspend
            textLibraryMethods[symbol] = JVMTextLibraryMethod(method: method, declarations: declaration.valueParams)
        }

        for file in ast.files {
            let catalog = context.jvmTextLibraryBindings[file.fileID]
            let catalogDeclarations = context.jvmStdlibDeclarationFiles.contains(file.fileID) ? file.topLevelDecls : []
            let safeContinuationDecls = catalogDeclarations.filter { id in
                guard case .classDecl = ast.arena.decl(id) else { return false }
                return catalogNominalMatches(id, fileID: file.fileID, names: [["kotlin", "coroutines", "SafeContinuation"]])
            }
            if !safeContinuationDecls.isEmpty {
                try visit(safeContinuationDecls)
                for id in safeContinuationDecls {
                    guard case .classDecl = ast.arena.decl(id),
                          let symbol = sema.bindings.declSymbol(for: id),
                          let declaration = sema.symbols.symbol(symbol) else { continue }
                    for constructor in sema.symbols.lookupAll(
                        fqName: declaration.fqName + [context.interner.intern("<init>")]
                    ) {
                        if let method = textLibraryMethods[constructor]?.method {
                            methods[constructor] = method
                        }
                    }
                }
            }
            let durationDecls = catalogDeclarations.filter { id in
                guard case .classDecl = ast.arena.decl(id) else { return false }
                return catalogNominalMatches(id, fileID: file.fileID, names: [["kotlin", "time", "Duration"]])
            }
            if !durationDecls.isEmpty {
                try visit(durationDecls)
                for id in durationDecls {
                    guard case let .classDecl(duration) = ast.arena.decl(id) else { continue }
                    let owner = "kotlin/time/Duration"
                    for member in duration.memberFunctions {
                        guard case let .funDecl(function) = ast.arena.decl(member),
                              let symbol = sema.bindings.declSymbol(for: member) else { continue }
                        let name = context.interner.resolve(function.name)
                        switch name {
                        case "isNegative", "isPositive", "isInfinite", "isFinite",
                             "toDouble", "toLong", "toInt", "toString":
                            try method(symbol, owner: owner, name: name + "-impl", declarations: function.valueParams, extensionReceiver: .long, staticMember: true)
                        case "compareTo", "plus", "minus":
                            guard let mangled = durationParameterMangledName(name, symbol: symbol) else { continue }
                            try method(symbol, owner: owner, name: mangled, declarations: function.valueParams, extensionReceiver: .long, staticMember: true)
                        case "unaryMinus":
                            // The authored Duration declaration returns a
                            // nonnullable value even if an imported boxed
                            // compatibility bridge supplies a platform type.
                            guard let signature = sema.symbols.functionSignature(for: symbol),
                                  let mangled = durationReturnMangledName(name, semantic: sema.types.makeNonNullable(signature.returnType)) else { continue }
                            try method(symbol, owner: owner, name: mangled, declarations: function.valueParams, extensionReceiver: .long, staticMember: true, physicalResult: .long)
                        default:
                            break
                        }
                    }
                }
            }
            if let owner = catalog?.runtimeFacade {
                for id in file.topLevelDecls {
                    switch ast.arena.decl(id) {
                    case let .funDecl(function):
                        guard let symbol = sema.bindings.declSymbol(for: id), let signature = sema.symbols.functionSignature(for: symbol) else { continue }
                        let source = context.interner.resolve(function.name)
                        if owner == "kotlin/LazyKt",
                           context.jvmStdlibDeclarationFiles.contains(file.fileID),
                           sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve) == ["kotlin", "getValue"] { continue }
                        let receiver = try signature.receiverType.map(type)
                        let functionOwner = catalog?.legacyFunctionFacadeOverrides?[source] ?? owner
                        let javaArrayToString = usesJavaArrayToString(facade: functionOwner, name: source, receiver: receiver)
                        try method(symbol, owner: javaArrayToString ? "java/util/Arrays" : functionOwner,
                                   name: javaArrayToString ? "toString" : source,
                                   declarations: function.valueParams, extensionReceiver: receiver, staticMember: true)
                        if function.isInline { inlineDeclarations[symbol] = function }
                    case let .propertyDecl(property):
                        guard let symbol = sema.bindings.declSymbol(for: id), let valueType = sema.symbols.propertyType(for: symbol) else { continue }
                        let name = context.interner.resolve(property.name)
                        if property.modifiers.contains(.const) {
                            textLibraryFields[symbol] = JVMField(owner: owner, name: name, type: try type(valueType), access: 0x19)
                        } else if let receiverSemantic = sema.symbols.extensionPropertyReceiverType(for: symbol) {
                            if !property.isVar, property.contextReceivers.isEmpty,
                               let getter = property.getter, property.modifiers.contains(.inline) || getter.isInline,
                               getter.body != .unit, let accessor = sema.symbols.extensionPropertyGetterAccessor(for: symbol) {
                                inlineDeclarations[accessor] = FunDecl(
                                    range: getter.range, name: property.name, modifiers: property.modifiers,
                                    annotations: property.annotations + getter.annotations, typeParams: property.typeParams,
                                    receiverType: property.receiverType, contextReceivers: property.contextReceivers,
                                    returnType: getter.returnType ?? property.type, body: getter.body, isInline: true
                                )
                            }
                            let receiverType = try type(receiverSemantic)
                            let resultType = try type(valueType)
                            let booleanIs = name.hasPrefix("is") && name.count > 2 && name.dropFirst(2).first!.isUppercase
                            let defaultGetter = booleanIs ? name : "get" + name.prefix(1).uppercased() + name.dropFirst()
                            let accessor = sema.symbols.extensionPropertyGetterAccessor(for: symbol)
                            let getter: String
                            // The use-site @get:JvmName belongs to the property declaration,
                            // not its synthesized accessor symbol. Share the producer's evaluator.
                            if let explicit = try explicitAccessorJvmName(for: symbol, target: "get") {
                                getter = explicit
                            } else if let accessor, let explicit = externalJvmName(for: accessor) {
                                getter = explicit
                            } else if let accessor, inlineDeclarations[accessor] != nil,
                                      receiverType.unsignedName != nil {
                                getter = defaultGetter + "-" + JVMNameHash.suffix(valueClassMangleElement(receiverType))
                            } else {
                                getter = defaultGetter
                            }
                            let parameters = [receiverType]
                            textLibraryProperties[symbol] = JVMForeignMethod(
                                owner: owner,
                                name: getter,
                                descriptor: "(" + receiverType.descriptor + ")" + resultType.descriptor,
                                parameters: parameters,
                                result: resultType,
                                isStatic: true,
                                isInterface: false,
                                isAbstract: false
                            )
                        }
                    default:
                        continue
                    }
                }
            }
            if context.jvmStdlibDeclarationFiles.contains(file.fileID) {
                for id in file.topLevelDecls {
                    guard case let .classDecl(declaration) = ast.arena.decl(id),
                          catalogNominalMatches(id, fileID: file.fileID, names: [["kotlin", "Result"]])
                    else { continue }
                    for memberID in declaration.memberFunctions {
                        guard case let .funDecl(function) = ast.arena.decl(memberID),
                              function.isInline,
                              let symbol = sema.bindings.declSymbol(for: memberID)
                        else { continue }
                        inlineDeclarations[symbol] = function
                    }
                }
            }
            let collectionAndContextDecls = catalogDeclarations.filter { id in
                switch ast.arena.decl(id) {
                case .classDecl:
                    return catalogNominalMatches(id, fileID: file.fileID, names: [
                        ["java", "util", "AbstractList"],
                        ["java", "util", "AbstractSet"],
                        ["java", "util", "AbstractMap"],
                        ["java", "util", "AbstractCollection"],
                        ["kotlin", "collections", "IndexedValue"],
                        ["kotlin", "coroutines", "AbstractCoroutineContextElement"],
                        ["kotlin", "coroutines", "AbstractCoroutineContextKey"],
                    ])
                case .interfaceDecl:
                    return catalogNominalMatches(id, fileID: file.fileID, names: [
                        ["java", "util", "ListIterator"],
                        ["java", "util", "RandomAccess"],
                        ["java", "util", "MapEntry"],
                        ["kotlin", "coroutines", "CoroutineContext"],
                        ["kotlin", "coroutines", "ContinuationInterceptor"],
                    ])
                case .objectDecl:
                    return catalogNominalMatches(id, fileID: file.fileID, names: [
                        ["kotlin", "coroutines", "EmptyCoroutineContext"],
                    ])
                default:
                    return false
                }
            }
            if !collectionAndContextDecls.isEmpty {
                try visit(collectionAndContextDecls)
            }
            // The inline UTF-8 overloads share kotlin.String's function name
            // but belong to an explicit Kotlin facade, not Java constructors.
            if catalog?.runtimeFacade == nil {
                for id in catalogDeclarations {
                    guard case let .funDecl(declaration) = ast.arena.decl(id),
                          !declaration.isInline,
                          let symbol = sema.bindings.declSymbol(for: id),
                          sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve) == ["kotlin", "String"],
                          let signature = sema.symbols.functionSignature(for: symbol),
                          signature.receiverType == nil,
                          signature.returnType == sema.types.stringType
                    else { continue }
                    try method(symbol, owner: "java/lang/String", name: "<init>", declarations: declaration.valueParams)
                }
            }
            if context.jvmStdlibDeclarationFiles.contains(file.fileID) {
                for id in file.topLevelDecls {
                    guard case let .objectDecl(declaration) = ast.arena.decl(id),
                          catalogNominalMatches(id, fileID: file.fileID, names: [["kotlin", "text", "Charsets"]]) else { continue }
                    for member in declaration.memberProperties {
                        guard case let .propertyDecl(property) = ast.arena.decl(member),
                              let symbol = sema.bindings.declSymbol(for: member),
                              let valueType = sema.symbols.propertyType(for: symbol) else { continue }
                        let propertyName = context.interner.resolve(property.name)
                        if propertyName.hasPrefix("UTF_32") {
                            // JDK StandardCharsets has no UTF_32 fields; resolve via Charset.forName.
                            textLibraryCharsetNames[symbol] = propertyName.replacingOccurrences(of: "_", with: "-")
                            continue
                        }
                        textLibraryFields[symbol] = JVMField(owner: "java/nio/charset/StandardCharsets", name: propertyName, type: try type(valueType), access: 0x19)
                    }
                }
            }
            if catalog?.legacyTextLibraryBinding == .collections {
                let collectionNames = ["Iterator", "Iterable", "Collection", "MutableIterator", "MutableIterable", "MutableCollection", "List", "MutableList", "Set", "MutableSet", "Map", "MutableMap"]
                    .map { ["kotlin", "collections", $0] }
                try visit(catalogDeclarations.filter { id in
                    guard case .interfaceDecl = ast.arena.decl(id) else { return false }
                    return catalogNominalMatches(id, fileID: file.fileID, names: collectionNames)
                })
                for id in file.topLevelDecls {
                    guard case let .funDecl(declaration) = ast.arena.decl(id) else { continue }
                    if ["component1", "component2"].contains(context.interner.resolve(declaration.name)) {
                        try registerMapEntryComponent(id)
                    }
                    if declaration.isInline,
                       declaration.receiverType != nil,
                       context.interner.resolve(declaration.name) == "remove",
                       let symbol = sema.bindings.declSymbol(for: id) {
                        inlineDeclarations[symbol] = declaration
                    }
                }
                for id in file.topLevelDecls {
                    try registerCollectionFactory(id)
                }
            }
            let rangeInterfaces = catalogDeclarations.filter { id in
                guard case .interfaceDecl = ast.arena.decl(id) else { return false }
                return catalogNominalMatches(id, fileID: file.fileID, names: [
                    ["kotlin", "ranges", "ClosedRange"],
                    ["kotlin", "ranges", "OpenEndRange"],
                ])
            }
            if !rangeInterfaces.isEmpty {
                try visit(rangeInterfaces)
            }
            if let catalog {
                let hasLegacyMembers = catalog.legacyTextLibraryBinding == .nominalMembers
                    || catalog.legacyTextLibraryBinding == .regex
                let hasLegacyFunctions = catalog.runtimeFacade == nil
                    && (catalog.legacyFunctionFacade != nil
                        || catalog.inlineBodyOnly)
                if hasLegacyMembers || hasLegacyFunctions {
                    let declarations = catalogDeclarations.filter { id in
                        switch ast.arena.decl(id) {
                        case .classDecl, .interfaceDecl, .objectDecl: return hasLegacyMembers
                        case .funDecl: return hasLegacyFunctions
                        default: return false
                        }
                    }
                    try visit(declarations, catalog: catalog)
                }
            }
            let lazyNominals = catalogDeclarations.filter { id in
                switch ast.arena.decl(id) {
                case .interfaceDecl:
                    return catalogNominalMatches(id, fileID: file.fileID, names: [["kotlin", "Lazy"]])
                case .classDecl:
                    return catalogNominalMatches(id, fileID: file.fileID, names: [["kotlin", "LazyThreadSafetyMode"]])
                default:
                    return false
                }
            }
            if !lazyNominals.isEmpty {
                try visit(lazyNominals)
            }
        }

        // Trust the resolved annotation on catalog-supplied direct class
        // members, rather than inferring inlining from the owner or filename.
        // Existing special ABI mappings take precedence.
        for file in ast.files where context.jvmStdlibDeclarationFiles.contains(file.fileID) {
            for id in file.topLevelDecls {
                guard case let .classDecl(declaration) = ast.arena.decl(id),
                      let owner = sema.bindings.declSymbol(for: id)
                else { continue }
                for memberID in declaration.memberFunctions {
                    guard case let .funDecl(function) = ast.arena.decl(memberID),
                          function.isInline, function.receiverType == nil,
                          let symbol = sema.bindings.declSymbol(for: memberID),
                          inlineDeclarations[symbol] == nil, textLibraryMethods[symbol] == nil,
                          methods[symbol] == nil, references[symbol] == nil,
                          sema.symbols.annotations(for: symbol).contains(where: {
                              $0.annotationFQName == KnownCompilerAnnotation.inlineOnly.qualifiedName
                          }) || function.modifiers.contains(.final) && function.modifiers.contains(.override)
                    else { continue }
                    if case .unit = function.body { continue }
                    // Retain metadata for callable references, but emit the
                    // body for calls rather than invoking the foreign method.
                    try method(
                        symbol, owner: className(owner), name: context.interner.resolve(function.name),
                        declarations: function.valueParams
                    )
                    inlineDeclarations[symbol] = function
                }
            }
        }
    }
}

extension JVMFunctionBuilder {
    func emitRegexExtension(member: JVMForeignMethod, source: JVMValue, values: [JVMValue],
                            usesDefault: Bool, resolved: @autoclosure () throws -> JVMValueType?) throws -> JVMValue? {
        var actual = Array(values.dropFirst())
        if usesDefault {
            actual[actual.count - 1] = try constant(.int(0), .int)
        }
        actual.insert(source, at: 0)
        return try jdkCall(member.owner, member.name, member.parameters, member.result,
                           receiver: values[0], arguments: actual, resolved: resolved())
    }

    func kotlinMathName(for symbolID: SymbolID) -> String? {
        guard let symbol = program.sema.symbols.symbol(symbolID) else { return nil }
        let components = symbol.fqName.map(context.interner.resolve)
        guard components.count == 3, components[0] == "kotlin", components[1] == "math" else { return nil }
        return components[2]
    }

    // Kotlin's JVM stdlib keeps these implementation methods private and
    // relies on Kotlin inlining. External bytecode must call public JDK APIs.
    func kotlinMathFunctionCall(_ symbolID: SymbolID, entry: JVMTextLibraryMethod, receiver: JVMValue?, values: [JVMValue], id: ExprID) throws -> JVMValue? {
        guard let name = kotlinMathName(for: symbolID) else { return nil }
        let resultType = try program.expressionType(id)
        switch name {
        case "hypot", "ln1p", "sqrt":
            guard values.count == (name == "hypot" ? 2 : 1) else { return nil }
            let method = name == "ln1p" ? "log1p" : name
            if entry.method.result == .float {
                let arguments = try values.map { try convert($0, to: .double) }
                guard let result = try jdkCall("java/lang/Math", method, Array(repeating: .double, count: values.count), .double, arguments: arguments) else { return nil }
                return try convert(result, to: .float)
            }
            return try jdkCall("java/lang/Math", method, entry.method.parameters, entry.method.result, arguments: values, resolved: resultType)
        case "withSign":
            guard let receiver, let receiverType = entry.extensionReceiver,
                  receiverType == .double || receiverType == .float,
                  values.count == 1 else { return nil }
            let arguments = [try convert(receiver, to: receiverType), try convert(values[0], to: receiverType)]
            return try jdkCall("java/lang/Math", "copySign", [receiverType, receiverType], receiverType, arguments: arguments, resolved: resultType)
        case "abs":
            guard values.count == 1, entry.method.parameters.count == 1,
                  entry.method.result == entry.method.parameters[0],
                  [.int, .long, .float, .double].contains(entry.method.parameters[0]) else { return nil }
            return try jdkCall("java/lang/Math", "abs", entry.method.parameters, entry.method.result, arguments: values, resolved: resultType)
        case "min", "max":
            guard values.count == 2, entry.method.parameters.count == 2,
                  entry.method.parameters[0] == entry.method.parameters[1],
                  entry.method.result == entry.method.parameters[0],
                  [.int, .long, .float, .double].contains(entry.method.parameters[0]) else { return nil }
            return try jdkCall("java/lang/Math", name, entry.method.parameters, entry.method.result, arguments: values, resolved: resultType)
        case "pow":
            guard let receiver, values.count == 1, entry.method.result.unsignedName == nil else { return nil }
            let base = try convert(receiver, to: .double)
            let exponent = try convert(values[0], to: .double)
            guard let result = try jdkCall("java/lang/Math", "pow", [.double, .double], .double, arguments: [base, exponent]) else { return nil }
            return try convert(result, to: entry.method.result)
        default:
            return nil
        }
    }

    func textMatchComponent(_ object: JVMValue, index: Int) throws -> JVMValue {
        let list = try jdkCall("kotlin/text/MatchResult$Destructured", "toList", [], .reference("java/util/List", nullable: false), receiver: object)!
        return try jdkCall("java/util/List", "get", [.int], .reference("java/lang/Object", nullable: true), receiver: list, arguments: [constant(.int(Int32(index)), .int)], interface: true, resolved: .string)!
    }
    func durationRawValue(_ value: JVMValue) throws -> JVMValue {
        guard value.type != .long, value.type.referenceName == "kotlin/time/Duration" else { return value }
        return try jdkCall("kotlin/time/Duration", "unbox-impl", [], .long, receiver: value)!
    }

    private func selectedTextPropertySymbol(_ id: ExprID) -> (symbol: SymbolID?, call: SymbolID?) {
        let bindings = program.sema.bindings
        let call = bindings.callBinding(for: id)?.chosenCallee
        let accessorProperty = call.flatMap { accessor -> SymbolID? in
            if let property = program.sema.symbols.propertySymbol(forAccessor: accessor)
                ?? program.sema.symbols.accessorOwnerProperty(for: accessor) { return property }
            guard let parent = program.sema.symbols.parentSymbol(for: accessor),
                  program.sema.symbols.symbol(parent)?.kind == .property else { return nil }
            return parent
        }
        return (bindings.identifierSymbol(for: id) ?? accessorProperty ?? call, call)
    }

    func durationValueClassProperty(_ id: ExprID, receiver: ExprID) throws -> JVMValue? {
        let (symbol, _) = selectedTextPropertySymbol(id)
        guard let symbol,
              let fqName = program.sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve),
              fqName.count == 4, Array(fqName.prefix(3)) == ["kotlin", "time", "Duration"],
              fqName[3].hasPrefix("inWhole")
        else { return nil }
        let receiverValue = try requireValue(receiver)
        let getter = "get" + fqName[3].prefix(1).uppercased() + fqName[3].dropFirst() + "-impl"
        return try jdkCall(
            "kotlin/time/Duration", getter, [.long], .long,
            arguments: [try durationRawValue(receiverValue)], resolved: program.expressionType(id)
        )
    }

    func durationValueClassPlusCall(_ args: [CallArgument], receiver: ExprID?, receiverValue: JVMValue?, id: ExprID, expectedResult: JVMValueType? = nil) throws -> JVMIntrinsicResult? {
        guard args.count == 1, !args[0].isSpread,
              let callee = program.sema.bindings.callBinding(for: id)?.chosenCallee,
              let symbol = program.sema.symbols.symbol(callee),
              context.interner.resolve(symbol.name) == "plus"
        else { return nil }
        let fqName = symbol.fqName.map(context.interner.resolve).joined(separator: "/")
        guard fqName == "kotlin/time/Duration/plus",
              let mangled = program.durationParameterMangledName("plus", symbol: callee),
              let receiverValue = try receiverValue ?? receiver.map(requireValue) ?? implicitExtensionReceiver(id)
        else { return nil }
        let lhs = try durationRawValue(receiverValue)
        let rhs = try durationRawValue(requireValue(args[0].expr))
        let resolved = try expectedResult ?? program.expressionType(id)
        let resolvedResult = resolved.referenceName == "kotlin/time/Duration" && resolved.isNullable ? .long : resolved
        return JVMIntrinsicResult(value: try jdkCall(
            "kotlin/time/Duration", mangled, [.long, .long], .long,
            arguments: [lhs, rhs], resolved: resolvedResult
        ))
    }

    func catalogInlineExtensionGetterBinding(_ id: ExprID) -> CallBinding? {
        let sema = program.sema
        let bindings = sema.bindings
        if let binding = bindings.extensionPropertyGetterCalls[id],
           program.inlineDeclarations[binding.chosenCallee] != nil {
            return binding
        }
        // Bare property reads can carry only the selected property symbol.
        // Use its exact getter when there is no substitution to recover.
        guard case .nameRef = arena.expr(id), let property = bindings.identifierSymbol(for: id),
              let accessor = sema.symbols.extensionPropertyGetterAccessor(for: property),
              program.inlineDeclarations[accessor] != nil,
              let signature = sema.symbols.functionSignature(for: accessor),
              signature.typeParameterSymbols.isEmpty, signature.contextParameterTypes.isEmpty else { return nil }
        return CallBinding(chosenCallee: accessor, substitutedTypeArguments: [], parameterMapping: [:])
    }

    private func isCatalogTextLengthReceiver(_ type: TypeID) -> Bool {
        let sema = program.sema
        if type == sema.types.stringType { return true }
        guard case let .classType(receiver) = sema.types.kind(of: type),
              receiver.args.isEmpty, receiver.nullability == .nonNull,
              let symbol = sema.symbols.symbol(receiver.classSymbol) else { return false }
        let name = symbol.fqName.map(context.interner.resolve)
        return name == ["kotlin", "String"] || name == ["kotlin", "CharSequence"]
    }

    func textLibraryProperty(_ id: ExprID, receiver: ExprID? = nil) throws -> JVMValue? {
        let (symbol, call) = selectedTextPropertySymbol(id)
        guard let symbol else { return nil }
        if let getter = catalogInlineExtensionGetterBinding(id),
           call == nil || call == getter.chosenCallee,
           let result = try inlineBoundCall([], binding: getter, receiver: receiver, id: id) {
            return result.value
        }
        if let accessor = program.sema.symbols.extensionPropertyGetterAccessor(for: symbol),
           program.inlineDeclarations[accessor] != nil {
            // The recorded getter identity is for callable-reference metadata,
            // not an alternative external call when an inline body cannot be bound.
            throw fail("Cannot bind JVM inline extension property getter.", id)
        }
        let knownNames = KnownCompilerNames(interner: context.interner)
        if let fqName = program.sema.symbols.symbol(symbol)?.fqName,
           fqName.count == 5,
           fqName.starts(with: knownNames.kotlinTimeDurationFQName),
           fqName[3] == knownNames.companion,
           ["nanoseconds", "microseconds", "milliseconds", "seconds", "minutes", "hours", "days"].contains(context.interner.resolve(fqName[4])) {
            guard let source = try receiver.map(requireValue) ?? implicitExtensionReceiver(id),
                  [.int, .long, .double].contains(source.type) else {
                throw fail("Duration unit properties require an Int, Long, or Double receiver.", id)
            }
            let unitType = JVMValueType.reference("kotlin/time/DurationUnit", nullable: false)
            let unit = try value(unitType)
            instructions.append(.getStatic(JVMField(owner: "kotlin/time/DurationUnit", name: context.interner.resolve(fqName[4]).uppercased(), type: unitType, access: 0x4019), unit))
            return try jdkCall("kotlin/time/DurationKt", "toDuration", [source.type, unitType], .long, arguments: [source, unit], resolved: program.expressionType(id))
        }
        if let charsetName = program.textLibraryCharsetNames[symbol] {
            // A receiver that is a value expression (e.g. `loadCharsets().UTF_32`)
            // still has to run for its side effects; a plain `Charsets` type
            // reference has nothing to evaluate.
            if let receiver {
                let target = program.sema.bindings.identifierSymbol(for: receiver).flatMap { program.sema.symbols.symbol($0) }
                let isTypeReference = target.map { $0.kind == .object && $0.fqName.map(context.interner.resolve) == ["kotlin", "text", "Charsets"] } ?? false
                if !isTypeReference { _ = try requireValue(receiver) }
            }
            let name = try constant(.string(charsetName), .string)
            return try jdkCall("java/nio/charset/Charset", "forName", [.string], .reference("java/nio/charset/Charset", nullable: false), arguments: [name], resolved: program.expressionType(id))
        }
        // kotlin.math.absoluteValue is @InlineOnly in kotlin-stdlib, so its facade
        // getter is private. Lower it to java.lang.Math.abs like the abs() function.
        if let fqName = program.sema.symbols.symbol(symbol)?.fqName, fqName.count == 3,
           context.interner.resolve(fqName[0]) == "kotlin",
           context.interner.resolve(fqName[1]) == "math",
           context.interner.resolve(fqName[2]) == "absoluteValue",
           let source = try receiver.map(requireValue) ?? implicitExtensionReceiver(id) {
            let resultType = try program.expressionType(id)
            let carrier = source.type.numericCarrier ?? source.type
            guard [.int, .long, .float, .double].contains(carrier),
                  carrier.unsignedName == nil, resultType.unsignedName == nil else { return nil }
            let argument = try convert(source, to: carrier)
            guard let absValue = try jdkCall("java/lang/Math", "abs", [carrier], carrier, arguments: [argument]) else { return nil }
            return try convert(absValue, to: resultType)
        }
        if let field = program.textLibraryFields[symbol] {
            return try convert(loadStatic(field), to: program.expressionType(id))
        }
        if program.textLibraryProperties[symbol] == nil,
           let property = program.sema.symbols.symbol(symbol),
           let site = property.declSite,
           context.jvmStdlibDeclarationFiles.contains(site.start.file),
           property.fqName.map(context.interner.resolve) == ["kotlin", "text", "length"],
           let declaredReceiver = program.sema.symbols.extensionPropertyReceiverType(for: symbol),
           isCatalogTextLengthReceiver(declaredReceiver) {
            let object = try receiver.map(requireValue) ?? instance(id)
            return try textLength(object)
        }
        if let site = program.sema.symbols.symbol(symbol)?.declSite,
           context.jvmImports?.declarationFiles.contains(site.start.file) == true,
           let declaration = program.sema.bindings.declSymbols.first(where: { $0.value == symbol })?.key,
           case let .propertyDecl(property) = arena.decl(declaration), property.modifiers.contains(.const),
           let initializer = property.initializer,
           case let .constant(literal) = try program.annotationConstant(initializer) {
            return try constant(literal, program.expressionType(id))
        }
        guard let method = program.textLibraryProperties[symbol] ?? context.jvmImports?.importedTopLevelGetters[symbol] else { return nil }
        if ComposePlugin.hasJVMComposableAnnotation(method.annotations) {
            guard let composer = activeComposer else { throw fail("JVM @Composable property getters require an active Composer.", id) }
            guard activeRegions.isEmpty else { throw fail("JVM @Composable calls are unsupported inside a try expression.", id) }
            let maskCount = method.parameters.reversed().prefix(while: { $0 == .int }).count
            let composerIndex = method.parameters.count - maskCount - 1
            guard maskCount > 0, composerIndex >= 0, composerIndex <= 1,
                  method.parameters[composerIndex].referenceName == JVMCompose.composer else {
                throw fail("Unsupported JVM composable property getter signature.", id)
            }
            var prefix: [JVMValue] = []
            if composerIndex == 1 {
                guard let receiverValue = try receiver.map(requireValue) ?? implicitExtensionReceiver(id) else {
                    throw fail("Missing JVM extension property receiver.", id)
                }
                prefix.append(try convert(receiverValue, to: method.parameters[0]))
            }
            let unchanged = try constant(.int(0), .int)
            var hidden = [composer]
            hidden.append(contentsOf: repeatElement(unchanged, count: maskCount))
            let resultType = try program.expressionType(id)
            let result = try value(foreignResultType(method.result, resolved: resultType))
            try beginComposeGroup(composer, key: composeCallKey(at: id))
            instructions.append(.foreignCall(method, receiver: nil, arguments: prefix + hidden, result: result))
            _ = try jdkCall(JVMCompose.composer, JVMCompose.end, [], .unit, receiver: composer, interface: true)
            return try convert(result, to: resultType)
        }
        if method.isStatic {
            if method.parameters.isEmpty {
                return try jdkCall(method.owner, method.name, [], method.result, resolved: program.expressionType(id))
            }
            let extensionReceiver: JVMValue?
            if let receiver { extensionReceiver = try requireValue(receiver) }
            else { extensionReceiver = implicitExtensionReceiver(id) }
            guard let extensionReceiver, method.parameters.count == 1 else {
                throw fail("Missing JVM extension property receiver.", id)
            }
            if kotlinMathName(for: symbol) == "ulp" {
                return try jdkCall("java/lang/Math", "ulp", method.parameters, method.result, arguments: [extensionReceiver], resolved: program.expressionType(id))
            }
            let receiverArgument = method.owner == "kotlin/time/Duration" ? try durationRawValue(extensionReceiver) : extensionReceiver
            let resolved = method.owner == "kotlin/time/Duration" ? nil : try program.expressionType(id)
            return try jdkCall(method.owner, method.name, method.parameters, method.result, arguments: [receiverArgument], resolved: resolved)
        }
        let object = try receiver.map(requireValue) ?? instance(id)
        return try jdkCall(method.owner, method.name, [], method.result, receiver: object, interface: method.isInterface, resolved: program.expressionType(id))
    }

    func textLibraryCall(_ args: [CallArgument], receiver: ExprID? = nil, receiverValue: JVMValue? = nil, id: ExprID, expectedResult: JVMValueType? = nil) throws -> JVMIntrinsicResult? {
        if let result = try durationValueClassPlusCall(args, receiver: receiver, receiverValue: receiverValue, id: id, expectedResult: expectedResult) {
            return result
        }
        guard let binding = program.sema.bindings.callBinding(for: id),
              program.inlineDeclarations[binding.chosenCallee] == nil,
              let entry = program.textLibraryMethods[binding.chosenCallee] else { return nil }
        if let intrinsic = try stdlibBitIntrinsic(binding.chosenCallee, args: args), !intrinsic.takesArgument,
           let receiver = try receiverValue ?? receiver.map(requireValue) ?? implicitExtensionReceiver(id) {
            return JVMIntrinsicResult(value: try emitBitIntrinsic(intrinsic, operand: receiver, id: id))
        }
        if isStdlibUnsignedArrayViewConversion(binding.chosenCallee, args: args),
           let receiver = try receiverValue ?? receiver.map(requireValue) ?? implicitExtensionReceiver(id) {
            let resultType = try program.expressionType(id)
            guard receiver.type.descriptor == resultType.descriptor else {
                throw fail("JVM unsigned array view conversion requires matching physical types.", id)
            }
            return JVMIntrinsicResult(value: try convert(receiver, to: resultType))
        }
        let method = entry.method
        if method.isStatic, entry.adaptation == nil, entry.extensionReceiver == .char,
           let target = try charNumericConversionTarget(binding.chosenCallee, args: args) {
            guard let char = try receiverValue ?? receiver.map(requireValue) ?? implicitExtensionReceiver(id) else {
                throw fail("Missing JVM Char conversion receiver.", id)
            }
            return JVMIntrinsicResult(value: try convert(char, to: target))
        }
        if method.owner == "java/lang/Comparable", method.name == "compareTo", let receiver,
           case .memberCall = arena.expr(id), case let .nameRef(name, _) = arena.expr(receiver),
           let local = scopes.reversed().compactMap({ $0[name] }).first,
           let origin = local.numericBoxingOrigin {
            let saved = evaluatedOperands
            evaluatedOperands[receiver] = origin
            defer { evaluatedOperands = saved }
            return try scalarMember(receiver, name: "compareTo", args: args, id: id)
        }
        if method.owner == "java/lang/Comparable", method.name == "compareTo", let receiver,
           (evaluatedOperands[receiver]?.type ?? (try? program.expressionType(receiver)))?.numericCarrier != nil {
            return try scalarMember(receiver, name: "compareTo", args: args, id: id)
        }
        if entry.adaptation == "collectionFactory", ["kotlin/collections/CollectionsKt", "kotlin/collections/SetsKt", "kotlin/collections/MapsKt"].contains(method.owner),
           ["listOf", "mutableListOf", "setOf", "mutableSetOf", "emptyList", "emptySet", "mutableMapOf", "mapOf", "emptyMap"].contains(method.name),
           args.allSatisfy({ !$0.isSpread && $0.label == nil }) { return nil }
        let kotlinBuilderOperations: Set<String> = ["get", "set", "subSequence", "substring", "deleteAt", "deleteRange", "setRange", "clear", "appendLine", "appendRange", "insertRange"]
        if method.owner == "java/lang/StringBuilder", args.contains(where: { $0.label != nil }),
           !kotlinBuilderOperations.contains(entry.adaptation ?? "") {
            throw fail("Named arguments are prohibited for Java StringBuilder constructors and methods.", id)
        }
        let explicit = try method.isConstructor || method.isStatic && entry.extensionReceiver == nil ? nil : receiverValue ?? receiver.map(requireValue)
        let implicit = implicitExtensionReceiver(id)
        let object = try method.isConstructor || method.isStatic && entry.extensionReceiver == nil ? nil : explicit ?? (entry.extensionReceiver != nil ? implicit : instance(id))
        let parameters = Array(method.parameters.dropFirst(entry.extensionReceiver == nil ? 0 : 1))
        let ordered: (values: [JVMValue], masks: [UInt32], contextValues: [Int: JVMValue])
        if entry.declarations.count == 1, entry.declarations[0].isVararg {
            let any = try arrayComponent(parameters[0])
            let op = JVMTextOperation(name: method.name, receiver: "", receiverType: any, parameters: [JVMTextParameter(name: context.interner.resolve(entry.declarations[0].name), type: any, fallback: nil, variadic: true)], sourceResult: "", result: method.result, owner: method.owner, method: nil, instance: false)
            ordered = (try textArguments(op, args: args, binding: binding, source: zero(any), id: id), [0], [:])
        } else { ordered = try arguments(args, binding: binding, parameters: parameters, declarations: entry.declarations, id: id) }
        let values = ordered.values
        if method.owner == "kotlin/text/StringsKt", method.name == "format",
           entry.extensionReceiver == .string,
           let declaration = program.sema.symbols.symbol(binding.chosenCallee),
           let site = declaration.declSite,
           context.sourceManager.origin(of: site.start.file)?.isBundledStdlib == true,
           context.jvmStdlibDeclarationFiles.contains(site.start.file),
           declaration.fqName.map(context.interner.resolve) == ["kotlin", "text", "format"] {
            guard let object, method.result == .string, entry.declarations.last?.isVararg == true else {
                throw fail("Invalid JVM String format signature.", id)
            }
            let array = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
            let locale = JVMValueType.reference("java/util/Locale", nullable: true)
            let resolved = try expectedResult ?? program.expressionType(id)
            if parameters == [array], values.count == 1 {
                return JVMIntrinsicResult(value: try jdkCall("java/lang/String", "format", [.string, array], .string,
                                                              arguments: [object, values[0]], resolved: resolved))
            }
            if parameters == [locale, array], values.count == 2 {
                return JVMIntrinsicResult(value: try jdkCall("java/lang/String", "format", [locale, .string, array], .string,
                                                              arguments: [values[0], object, values[1]], resolved: resolved))
            }
            throw fail("Invalid JVM String format signature.", id)
        }
        if let result = try kotlinMathFunctionCall(binding.chosenCallee, entry: entry, receiver: object, values: values, id: id) {
            return JVMIntrinsicResult(value: result)
        }
        if entry.adaptation == "collectionFactory", entry.declarations.first?.isVararg == true, ["mapOf", "listOf", "setOf"].contains(method.name), args.count == 1, !args[0].isSpread, args[0].label == nil {
            let element = try arrayComponent(parameters[0])
            let single = try indexedRead(values[0], index: constant(.int(0), .int), type: element)
            return JVMIntrinsicResult(value: try jdkCall(method.owner, method.name, [element], method.result, arguments: [single], resolved: program.expressionType(id)))
        }
        if method.owner == "kotlin/text/MatchResult$Destructured", method.name.hasPrefix("component"), let component = Int(method.name.dropFirst(9)) {
            return JVMIntrinsicResult(value: try textMatchComponent(object!, index: component - 1))
        }
        if method.isConstructor {
            return JVMIntrinsicResult(value: try constructJDK(method.owner, parameters: method.parameters, arguments: values))
        }
        if entry.adaptation == "toRegex" {
            return JVMIntrinsicResult(value: try constructJDK("kotlin/text/Regex", parameters: [.string] + parameters, arguments: [object!] + values))
        }
        if entry.adaptation == "regexExtension" {
            return JVMIntrinsicResult(value: try emitRegexExtension(member: entry.regexExtensionMember,
                source: object!, values: values, usesDefault: ordered.masks.contains(where: { $0 != 0 }),
                resolved: program.expressionType(id)))
        }
        if method.owner == "java/lang/StringBuilder", let name = entry.adaptation {
            if name == "clear" {
                _ = try jdkCall(method.owner, "setLength", [.int], .unit, receiver: object, arguments: [constant(.int(0), .int)])
                return JVMIntrinsicResult(value: object)
            }
            if name == "appendLine" {
                if !values.isEmpty { _ = try jdkCall(method.owner, "append", parameters, method.result, receiver: object, arguments: values) }
                return JVMIntrinsicResult(value: try jdkCall(method.owner, "append", [.char], method.result, receiver: object, arguments: [constant(.int(10), .char)]))
            }
            if name == "appendRange" || name == "insertRange" {
                var actual = values
                let array = parameters.contains { $0.referenceName == "[C" }
                if array {
                    let count = try value(.int)
                    instructions.append(.binary(.subtract, values[values.count - 1], values[values.count - 2], count)); actual[actual.count - 1] = count
                }
                return JVMIntrinsicResult(value: try jdkCall(method.owner, name == "appendRange" ? "append" : "insert", parameters, method.result, receiver: object, arguments: actual))
            }
        }
        var actual = (entry.extensionReceiver == nil ? [] : [object!]) + values, params = method.parameters
        if method.owner == "kotlin/time/Duration", method.isStatic, entry.extensionReceiver == .long {
            actual = try actual.indices.map { index in
                index < params.count && params[index] == .long && actual[index].type.referenceName == "kotlin/time/Duration" ? try durationRawValue(actual[index]) : actual[index]
            }
        }
        let usesDefaults = ordered.masks.contains { $0 != 0 }
        if usesDefaults {
            if !method.isStatic { actual.insert(object!, at: 0); params.insert(.reference(method.owner, nullable: false), at: 0) }
            actual += try maskArguments(ordered.masks, constructor: false)
            params += Array(repeating: JVMValueType.int, count: ordered.masks.count) + [.reference("java/lang/Object", nullable: true)]
        }
        let superReceiver = receiver.flatMap { id -> ExprID? in
            if case .superRef = arena.expr(id) { return id }
            return nil
        }
        if method.isSuspend || superReceiver != nil {
            guard !usesDefaults else { throw fail("Unsupported JVM library defaults for a suspend or super call.", id) }
            let target: JVMForeignMethod
            if superReceiver != nil, entry.adaptation == "charIteratorNext" {
                target = method
            } else {
                target = try superReceiver.map { try superMethod(method, receiver: $0) } ?? method
            }
            var converted: [JVMValue] = []
            for (argument, parameter) in zip(actual, params) { converted.append(try convert(argument, to: parameter)) }
            let resultType = try expectedResult ?? program.expressionType(id)
            let result = resultType == .unit ? nil : try value(resultType)
            instructions.append(.foreignCall(target, receiver: method.isStatic ? nil : object, arguments: converted, result: result))
            return JVMIntrinsicResult(value: result)
        }
        return JVMIntrinsicResult(value: try jdkCall(method.owner, method.name + (usesDefaults ? "$default" : ""), params, method.result, receiver: method.isStatic || usesDefaults ? nil : object, arguments: actual, interface: method.isInterface && !usesDefaults, resolved: expectedResult ?? program.expressionType(id)))
    }
}
