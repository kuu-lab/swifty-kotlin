@testable import CompilerCore
import CompilerJVMABI
import Testing

struct JVMClasspathPluginBindingTests {
    @Test func sharedForeignMethodPreservesCoreIdentityAndConstructionDefaults() {
        #expect(ObjectIdentifier(CompilerCore.JVMForeignMethod.self) == ObjectIdentifier(CompilerJVMABI.JVMForeignMethod.self))
        let owner = "fixture/Owner"
        let ordinary: CompilerCore.JVMForeignMethod = CompilerJVMABI.JVMForeignMethod(
            owner: owner, name: "call", descriptor: "()V", parameters: [],
            result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        #expect(!ordinary.isConstructor && ordinary.sourceName == "call")
        #expect(!ordinary.isFinal && !ordinary.isSpecial && !ordinary.takesReceiverAsArgument && !ordinary.isAccessorlessField)
        #expect(!ordinary.isVarargs && !ordinary.isSuspend && !ordinary.isProtected && !ordinary.isPackagePrivate)
        #expect(!ordinary.isSynthetic && !ordinary.isSubclassAccessibleConstructor)
        #expect(ordinary.annotations.isEmpty && ordinary.parameterAnnotations.isEmpty && ordinary.annotationDefault == nil)
        #expect(ordinary.kotlinSuspendFunction == nil && ordinary.genericResultParameter == nil && ordinary.genericSignature == nil)
        #expect(ordinary.kotlinOwnerResultParameter == nil && ordinary.kotlinConstructorParameterNames == nil)
        #expect(ordinary.kotlinConstructorParameterSourceTypes == nil && ordinary.kotlinCollisionSourceName == nil)
        #expect(ordinary.kotlinFunction == nil && ordinary.reifiedBody == nil)

        var method = CompilerJVMABI.JVMForeignMethod(
            owner: owner, name: "physical", descriptor: "(I)I", parameters: [.int], result: .int,
            isStatic: true, isInterface: false, isAbstract: false, isFinal: true,
            annotations: [.init(descriptor: "Lkotlin/Deprecated;", values: [
                ("level", .enumEntry("Lkotlin/DeprecationLevel;", "HIDDEN"))
            ], visible: false)], genericResultParameter: (name: "T", classParameterIndices: [0]),
            kotlinCollisionSourceName: "source")
        #expect(method.isFinal && method.isHiddenByDeprecation && method.sourceName == "source")
        #expect(method.genericResultParameter?.name == "T" && method.genericResultParameter?.classParameterIndices == [0])
        method.kotlinCollisionSourceName = nil
        #expect(method.sourceName == "physical")
        let constructor = CompilerCore.JVMForeignMethod.constructor(of: owner, parameters: [.int])
        #expect(constructor.isConstructor && constructor.descriptor == "(I)V" && constructor.result == .reference(owner, nullable: false))
    }

    @Test func regularMetadataCarriersPreserveCoreIdentityAndPolicy() {
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinFunction.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinFunction.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinFunction.Parameter.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinFunction.Parameter.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinFunction.Parameter.CallbackShape.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinFunction.Parameter.CallbackShape.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinValueConstructor.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinValueConstructor.self))

        let ordinary = CompilerJVMABI.JVMKotlinFunction.Parameter(
            name: nil, sourceType: "T", isVararg: true, hasDefaultValue: true)
        #expect(ordinary.name == nil && ordinary.isVararg && ordinary.hasDefaultValue)
        #expect(ordinary.callbackShape == nil && !ordinary.containsFunctionType && !ordinary.isCrossinline && !ordinary.isNoinline)
        let callback = CompilerJVMABI.JVMKotlinFunction.Parameter(
            name: "callback", sourceType: "() -> kotlin.Unit", isVararg: false, hasDefaultValue: false,
            callbackShape: .init(isNullable: false, isComposable: true, contextParameterCount: 0))
        let context = CompilerJVMABI.JVMKotlinFunction.Parameter(
            name: "context", sourceType: "context(T) () -> kotlin.Unit", isVararg: false, hasDefaultValue: false,
            callbackShape: .init(isNullable: false, isComposable: false, contextParameterCount: 1))
        var function: CompilerCore.JVMKotlinFunction = CompilerJVMABI.JVMKotlinFunction(
            name: "call", jvmName: nil, descriptor: nil, result: "kotlin.Unit",
            parameters: [ordinary, callback, context], typeParameters: [.init(name: "T", bounds: ["kotlin.Any"])],
            contextParameters: [ordinary], receiver: "T", isSuspend: false)
        #expect(function.leadingParameterCount == 2 && function.containsFunctionTypes)
        #expect(function.composableParameters == [1] && !function.hasInlineContextCallback)
        #expect(!function.isInline && !function.isOperator && !function.isInfix)
        #expect(!function.isGenericFinalGetter && !function.hasStableFinalParameters)
        #expect(!function.resultContainsFunctionType && !function.receiverContainsFunctionType)
        #expect(function.valueOperatorParameterDescriptors == nil && function.valueMemberParameterDescriptors == nil)
        #expect(function.mangledMemberParameterDescriptors == nil && function.mangledExtensionReceiverDescriptor == nil)
        function.isInline = true
        function.valueMemberParameterDescriptors = ["I"]
        #expect(function.hasInlineContextCallback && function.valueMemberParameterDescriptors == ["I"])
        let constructor: CompilerCore.JVMKotlinValueConstructor = CompilerJVMABI.JVMKotlinValueConstructor(
            descriptor: "(I)V", parameters: [ordinary], visibility: "internal")
        #expect(constructor.parameters.first?.sourceType == "T" && constructor.descriptor == "(I)V" && constructor.visibility == "internal")
    }

    @Test func projectedCallsAndBindingFactsStayScopedToExactIDs() {
        let index = JVMClasspathIndex()
        let state = index.pluginBindings
        let attachment: any JVMClasspathAttachment = index
        let independent = JVMClasspathIndex()
        let file = FileID(rawValue: 1)
        let other = FileID(rawValue: 2)
        let symbol = SymbolID(rawValue: 1)
        let otherSymbol = SymbolID(rawValue: 2)
        let method = JVMForeignMethod(owner: "fixture/Facade", name: "call", descriptor: "()V",
            parameters: [], result: .unit, isStatic: true, isInterface: false, isAbstract: false)
        state.registerProjectedCall(method, composable: .init(defaultMask: 2,
            convention: .kotlinDefault(extensionReceiver: true)), for: file)
        #expect(state.projectedMethodKeys == ["fixture/Facade.call()V"])
        #expect(state.containsProjectedSource(file))
        #expect(!state.containsProjectedSource(other))
        #expect(state.projectedCall(file: other, symbol: otherSymbol) == nil)
        let bound = state.projectedCall(file: file, symbol: symbol)
        #expect(bound?.method.descriptor == "()V")
        #expect(bound?.hasExtensionReceiver == true)
        #expect(state.importedCalls[symbol]?.defaultMask == 2)
        #expect(state.importedCalls[otherSymbol] == nil)
        state.removeProjectedCall(for: file)
        #expect(!state.containsProjectedSource(file))
        #expect(state.projectedMethodKeys.isEmpty)
        state.record(.init(callbackParameters: [0]), for: symbol)
        state.record(.init(isComposable: true), for: otherSymbol)
        #expect(state.callbackParameters[symbol] == [0])
        #expect(state.composableSymbols == [otherSymbol])
        #expect(attachment.composeContentSymbols.isEmpty)
        state.recordContentBinding(for: symbol)
        state.recordContentBinding(for: symbol)
        #expect(state.contentSymbols == [symbol])
        #expect(attachment.composeContentSymbols == [symbol])
        #expect(independent.composeContentSymbols.isEmpty)
        state.resetEagerSymbols()
        #expect(state.composableSymbols.isEmpty)
        #expect(attachment.composeContentSymbols == [symbol])
        #expect(independent.composeContentSymbols.isEmpty)
        #expect(state.callbackParameters[symbol] == [0])
        #expect(state.importedCalls[symbol]?.defaultMask == 2)
    }

    @Test func supplementalBindingUsesExactEmittedRangeRatherThanSameName() {
        let index = JVMClasspathIndex()
        let independent = JVMClasspathIndex()
        let file = FileID(rawValue: 1)
        let other = FileID(rawValue: 2)
        let method = JVMForeignMethod(owner: "fixture/View", name: "setContent", descriptor: "(Lkotlin/jvm/functions/Function2;)V",
            parameters: [.reference("kotlin/jvm/functions/Function2", nullable: false)], result: .unit,
            isStatic: false, isInterface: false, isAbstract: false)
        let projection = JVMClasspathSupplementalMethodProjection(
            sourceName: "setContent", source: "external fun setContent(content: () -> Unit): Unit\n",
            method: method, recordBinding: { $0.pluginBindings.recordContentBinding(for: $1) })
        index.pluginBindings.registerSupplementalMethod(projection, for: file, offsets: 100..<160)
        func site(_ file: FileID, _ start: Int, _ end: Int) -> SourceRange {
            SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
        }
        let wrong = [site(file, 20, 50), site(file, 160, 180), site(file, 99, 110),
                     site(file, 150, 161), site(file, 130, 130), site(other, 100, 159)]
        for (value, range) in wrong.enumerated() {
            let symbol = SymbolID(rawValue: Int32(value + 1))
            #expect(!index.pluginBindings.bindSupplementalMethod(at: range, name: "setContent", symbol: symbol, in: index))
            #expect(index.methods[symbol] == nil)
        }
        let symbol = SymbolID(rawValue: 100)
        let exact = site(file, 100, 159)
        #expect(!index.pluginBindings.bindSupplementalMethod(at: exact, name: "different", symbol: symbol, in: index))
        #expect(!independent.pluginBindings.bindSupplementalMethod(at: exact, name: "setContent", symbol: symbol, in: independent))
        #expect(index.pluginBindings.bindSupplementalMethod(at: exact, name: "setContent", symbol: symbol, in: index))
        #expect(index.methods[symbol]?.descriptor == method.descriptor)
        #expect(index.composeContentSymbols == [symbol])
        #expect(independent.composeContentSymbols.isEmpty)
    }

    @Test(arguments: [false, true])
    func metadataCallbackShapeMatchesRenderedSourceWithoutUsingItAsAuthority(indexed: Bool) throws {
        typealias Shape = JVMKotlinFunction.Parameter.CallbackShape
        func varint(_ value: Int) -> [UInt8] {
            value < 128 ? [UInt8(value)] : [UInt8(value & 127) | 128] + varint(value >> 7)
        }
        func field(_ number: Int, _ value: Int) -> [UInt8] {
            varint(number << 3) + varint(value)
        }
        func message(_ number: Int, _ bytes: [UInt8]) -> [UInt8] {
            varint((number << 3) | 2) + varint(bytes.count) + bytes
        }
        let names = [
            "probe", "callback", "kotlin/Unit", "kotlin/Function0", "kotlin/Function1",
            "kotlin/Function2", "kotlin/Int", "kotlin/String",
            "androidx/compose/runtime/Composable", "kotlin/ContextFunctionTypeParams",
            "kotlin/ExtensionFunctionType", "kotlin/coroutines/Continuation",
            "kotlin/Any", "kotlin/SuspendFunction1", "kotlin/Array", "fixture/Box",
            "fixture/Arrow->", "getProbe", "()Lfixture/Box;", "(Ljava/lang/Object;)V",
        ]
        func named(_ name: Int, _ arguments: [[UInt8]] = []) -> [UInt8] {
            field(6, name) + arguments.flatMap { message(2, message(2, $0)) }
        }
        let unit = named(2), int = named(6), string = named(7)
        let compose = message(100, field(1, 8))
        let context = message(100, field(1, 9) + message(2, message(2, field(2, 2))))
        let extensionType = message(100, field(1, 10))
        let loweredSuspend = named(5, [int, named(11, [unit]), named(12)]) + field(1, 1) + context
        let annotation = "@androidx.compose.runtime.Composable "
        let ordinary = Shape(isNullable: false, isComposable: false, contextParameterCount: 0)
        let composable = Shape(isNullable: false, isComposable: true, contextParameterCount: 0)
        let contextual = Shape(isNullable: false, isComposable: false, contextParameterCount: 1)
        let both = Shape(isNullable: false, isComposable: true, contextParameterCount: 1)
        let nullableCompose = Shape(isNullable: true, isComposable: true, contextParameterCount: 0)
        let nullableContext = Shape(isNullable: true, isComposable: false, contextParameterCount: 1)
        let plain = named(3, [unit])
        let contextType = named(4, [int, unit]) + context
        let cases: [(type: [UInt8], shape: Shape?, text: String, flags: Int, inline: Bool, vararg: Bool, containsFunction: Bool)] = [
            (plain, ordinary, "() -> kotlin.Unit", 0, true, false, true),
            (plain + compose, composable, annotation + "() -> kotlin.Unit", 0, true, false, true),
            (plain + compose + field(3, 1), nullableCompose, "(" + annotation + "() -> kotlin.Unit)?", 0, true, false, true),
            (contextType, contextual, "context(kotlin.Int) () -> kotlin.Unit", 0, true, false, true),
            (contextType + field(3, 1), nullableContext, "(context(kotlin.Int) () -> kotlin.Unit)?", 0, true, false, true),
            (contextType + compose, both, annotation + "context(kotlin.Int) () -> kotlin.Unit", 0, true, false, true),
            (contextType, contextual, "context(kotlin.Int) () -> kotlin.Unit", 4, true, false, true),
            (contextType, contextual, "context(kotlin.Int) () -> kotlin.Unit", 8, true, false, true),
            (contextType, contextual, "context(kotlin.Int) () -> kotlin.Unit", 0, false, false, true),
            (loweredSuspend, contextual, "context(kotlin.Int) suspend () -> kotlin.Unit", 0, true, false, true),
            (named(13, [int, unit]) + context, contextual, "context(kotlin.Int) suspend () -> kotlin.Unit", 0, true, false, true),
            (named(5, [int, string, unit]) + context + extensionType, contextual,
             "context(kotlin.Int) kotlin.String.() -> kotlin.Unit", 0, true, false, true),
            (named(15, [plain + compose]), nil, "fixture.Box<" + annotation + "() -> kotlin.Unit>", 0, true, false, true),
            (plain + compose, composable, annotation + "() -> kotlin.Unit", 0, true, true, true),
            (string, nil, "kotlin.String", 0, true, false, false),
            (named(16), nil, "fixture.Arrow->", 0, true, false, false),
        ]
        let nameTable = message(1, field(1, names.count))
        for test in cases {
            let source = indexed ? field(test.vararg ? 6 : 5, 0) : message(test.vararg ? 4 : 3, test.type)
            let varargCarrier = test.vararg ? message(3, named(14, [test.type])) : []
            let parameter = field(2, 1) + field(1, test.flags) + source + varargCarrier
            let function = field(2, 0) + field(9, test.inline ? 1 << 10 : 0)
                + message(3, unit) + message(6, parameter)
                // The adversarial nominal spelling cannot synthesize a
                // legal JVM descriptor; use an explicit physical signature.
                + (test.type == named(16) ? message(100, field(2, 19)) : [])
            let tableBytes = indexed ? message(30, message(1, test.type)) : []
            let payloadBytes = varint(nameTable.count) + nameTable + message(3, function) + tableBytes
            var payload = JVMKotlinMetadataPayload()
            payload.kind = 2
            payload.version = [2, 4]
            payload.data1 = [String(decoding: [0] + payloadBytes.map(UInt16.init), as: UTF16.self)]
            payload.data2 = names
            let table = try #require(try payload.functionTable(byteLimit: payloadBytes.count))
            let info = try #require(try payload.functions(in: table).first)
            let parameterInfo = try #require(info.parameters.first)
            #expect(parameterInfo.sourceType == test.text)
            #expect(parameterInfo.callbackShape == test.shape)
            #expect(parameterInfo.isVararg == test.vararg)
            #expect(parameterInfo.containsFunctionType == test.containsFunction)
            #expect(info.containsFunctionTypes == test.containsFunction)
            // These are the former rendering-based decisions, verified only
            // for genuinely decoded metadata, not used in production.
            #expect(info.composableParameters == (test.text.hasPrefix(annotation) ? [0] : []))
            #expect(info.hasInlineContextCallback == (test.inline && test.flags == 0 && test.text.hasPrefix("context(")))
        }

        // A non-final class member without other retention criteria should
        // retain genuine function containment anywhere in the parsed type.
        // A nominal metadata name containing the source arrow is not a type.
        let nested = named(15, [named(15, [plain + field(3, 1)])])
        let namedArrow = named(16)
        func member(result: [UInt8], receiver: [UInt8]? = nil, parameter: [UInt8]) throws -> JVMKotlinFunction? {
            let fn = field(2, 0) + field(9, 16) + message(3, result)
                + (receiver.map { message(5, $0) } ?? [])
                + message(6, field(2, 1) + message(3, parameter))
            let bytes = varint(nameTable.count) + nameTable + message(9, fn)
            var payload = JVMKotlinMetadataPayload()
            payload.kind = 1
            payload.version = [2, 4]
            payload.data1 = [String(decoding: [0] + bytes.map(UInt16.init), as: UTF16.self)]
            payload.data2 = names
            let table = try #require(try payload.functionTable(byteLimit: bytes.count))
            return try payload.functions(in: table).first
        }
        let nestedResult = try #require(try member(result: nested, parameter: string))
        #expect(nestedResult.resultContainsFunctionType && nestedResult.containsFunctionTypes)
        #expect(nestedResult.result == "fixture.Box<fixture.Box<(() -> kotlin.Unit)?>>")
        let nestedReceiver = try #require(try member(result: unit, receiver: nested, parameter: string))
        #expect(nestedReceiver.receiverContainsFunctionType && nestedReceiver.containsFunctionTypes)
        let nestedParameter = try #require(try member(result: unit, parameter: nested))
        #expect(nestedParameter.parameters.first?.containsFunctionType == true)
        #expect(nestedParameter.parameters.first?.callbackShape == nil)
        #expect(try member(result: namedArrow, parameter: string) == nil)
        #expect(try member(result: unit, parameter: namedArrow) == nil)

        // Preserve the broad receiver rejection for nested callbacks; an
        // ordinary nominal spelling must not accidentally trigger the gate.
        func property(receiver: [UInt8]) throws -> [JVMKotlinTopLevelProperty] {
            let getter = message(3, field(1, 17) + field(2, 18))
            let value = field(2, 0) + message(5, receiver) + message(3, named(15)) + message(100, getter)
            let bytes = varint(nameTable.count) + nameTable + message(4, value)
            var payload = JVMKotlinMetadataPayload()
            payload.kind = 2
            payload.version = [2, 4]
            payload.data1 = [String(decoding: [0] + bytes.map(UInt16.init), as: UTF16.self)]
            payload.data2 = names
            return try payload.topLevelProperties(byteLimit: bytes.count)
        }
        #expect(try property(receiver: nested).isEmpty)
        #expect(try property(receiver: string).first?.receiver == "kotlin.String")
        #expect(try property(receiver: namedArrow).first?.receiver == "fixture.Arrow->")

        // Text alone cannot authorize ABI lowering, even when it looks like a
        // rendered annotated/context function.
        let fake = JVMKotlinFunction(name: "fake", jvmName: nil, descriptor: nil, result: "Unit",
            parameters: [.init(name: "plain", sourceType: annotation + "() -> Unit", isVararg: false, hasDefaultValue: false),
                         .init(name: "contextual", sourceType: "context(Int) () -> Unit", isVararg: false, hasDefaultValue: false)],
            typeParameters: [], contextParameters: [], receiver: nil, isSuspend: false, isInline: true)
        #expect(fake.composableParameters.isEmpty)
        #expect(!fake.hasInlineContextCallback)
        #expect(!fake.containsFunctionTypes)
    }

    @Test func physicalMetadataNameIndexPreservesCandidateOrderAndFallbacks() {
        let index = JVMClasspathIndex()
        let owner = "fixture/Overloads"
        func function(_ name: String, physical: String, descriptor: String?, flags: Int = 6,
                      parameter: String = "kotlin/Int", result: String = "kotlin/Int") -> JVMKotlinFunctionInfo {
            JVMKotlinFunctionInfo(name: name, jvmName: physical, descriptor: descriptor, flags: flags,
                typeParameters: [], receiver: nil,
                parameters: [.init(name: "value", type: .named(parameter, [], nullable: false),
                                   varargType: nil, hasDefault: false)],
                result: .named(result, [], nullable: false))
        }
        func method(_ name: String, descriptor: String, parameter: JVMValueType, result: JVMValueType) -> JVMForeignMethod {
            JVMForeignMethod(owner: owner, name: name, descriptor: descriptor, parameters: [parameter],
                             result: result, isStatic: true, isInterface: false, isAbstract: false)
        }
        let int = method("wire", descriptor: "(I)I", parameter: .int, result: .int)
        let long = method("wire", descriptor: "(J)J", parameter: .long, result: .long)
        let computed = method("computed", descriptor: "(I)I", parameter: .int, result: .int)
        let fallback = method("fallback", descriptor: "(I)I", parameter: .int, result: .int)
        let ambiguous = method("ambiguous", descriptor: "(I)I", parameter: .int, result: .int)
        let otherAmbiguous = method("ambiguous", descriptor: "(J)I", parameter: .long, result: .int)
        let missing = method("logical", descriptor: "(I)I", parameter: .int, result: .int)
        let functions = [
            function("private", physical: "wire", descriptor: "(I)I", flags: 2),
            function("wire", physical: "different", descriptor: "(I)I"),
            function("logical", physical: "wire", descriptor: "(I)I"),
            function("later", physical: "wire", descriptor: "(I)I"),
            function("wide", physical: "wire", descriptor: "(J)J", parameter: "kotlin/Long", result: "kotlin/Long"),
            function("computed", physical: "computed", descriptor: nil),
            function("fallback", physical: "fallback", descriptor: nil, result: "kotlin/Long"),
            function("ambiguous", physical: "ambiguous", descriptor: nil, result: "kotlin/Long"),
        ]
        index.classes[owner] = JVMClassInfo(name: owner, flags: 1, superclass: nil, interfaces: [],
            methods: [int, long, computed, fallback, ambiguous, otherAmbiguous, missing])
        let metadata = JVMKotlinClassMetadata(classFlags: 0, companion: nil, typeParameters: [],
            functions: functions, properties: [], typeAliases: [], isPackage: false)
        index.kotlinMetadataByClass[owner] = metadata
        #expect(metadata.functions.map(\.name) == functions.map(\.name))
        #expect(metadata.functionIndicesByJVMName["wire"] == [0, 2, 3, 4])
        #expect(index.kotlinFunction(int)?.name == "logical")
        #expect(index.kotlinFunction(long)?.name == "wide")
        #expect(index.kotlinFunction(computed)?.name == "computed")
        #expect(index.kotlinFunction(fallback)?.name == "fallback")
        #expect(index.kotlinFunction(ambiguous) == nil)
        #expect(index.kotlinFunction(otherAmbiguous) == nil)
        #expect(index.kotlinFunction(missing) == nil)
    }

    @Test func composeFunctionSourceProjectionPreservesRoleAndPhysicalABI() {
        for hasDefault in [false, true] {
            let parameters: [JVMValueType] = [.int, JVMCompose.composerType, .int]
                + (hasDefault ? [.int] : [])
            let descriptor = "(" + parameters.map(\.descriptor).joined() + ")V"
            var method = JVMForeignMethod(owner: "fixture/Screen", name: "content", descriptor: descriptor,
                parameters: parameters, result: .unit, isStatic: false, isInterface: false, isAbstract: false)
            method.kotlinFunction = JVMKotlinFunction(name: "content", jvmName: nil, descriptor: descriptor,
                result: "kotlin.Unit", parameters: [.init(name: "size", sourceType: "kotlin.Int",
                    isVararg: false, hasDefaultValue: hasDefault)], typeParameters: [], contextParameters: [],
                receiver: nil, isSuspend: false)
            #expect(JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .fileFacade) == nil)
            #expect(JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .nominalMember) == nil)
            method.annotations = [.init(descriptor: ComposePlugin.jvmComposableDescriptor),
                                  .init(descriptor: ComposePlugin.jvmReadOnlyComposableDescriptor)]
            let facade = JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .fileFacade)
            let member = JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .nominalMember)
            #expect(facade?.annotationPrefix == "@androidx.compose.runtime.Composable ")
            #expect(member?.annotationPrefix == "@androidx.compose.runtime.Composable @androidx.compose.runtime.ReadOnlyComposable ")
            #expect(facade?.hasDefaultArguments == hasDefault)
            #expect(member?.hasDefaultArguments == hasDefault)
            method.kotlinFunction = nil
            #expect(JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .fileFacade) == nil)
            #expect(JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .nominalMember) == nil)
        }
    }

    @Test func composePropertySourceAnnotationPreservesDistinctGetterAuthorities() {
        let shapes: [[JVMValueType]] = [[], [JVMCompose.composerType, .int],
            [.int, JVMCompose.composerType, .int], [JVMCompose.composerType, .long]]
        for (index, parameters) in shapes.enumerated() {
            let descriptor = "(" + parameters.map(\.descriptor).joined() + ")I"
            var getter = JVMForeignMethod(owner: "fixture/Screen", name: "getSize", descriptor: descriptor,
                parameters: parameters, result: .int, isStatic: false, isInterface: true, isAbstract: false)
            for annotated in [false, true] {
                for readOnly in [false, true] {
                    getter.annotations = []
                    if annotated { getter.annotations.append(.init(descriptor: ComposePlugin.jvmComposableDescriptor)) }
                    if readOnly { getter.annotations.append(.init(descriptor: ComposePlugin.jvmReadOnlyComposableDescriptor)) }
                    let name = "@androidx.compose.runtime.Composable"
                        + (readOnly ? " @androidx.compose.runtime.ReadOnlyComposable" : "")
                    #expect(JVMFrameworkClasspathExposureRules.propertySourceAnnotation(getter, role: .fileFacade)
                        == (annotated ? name + " " : nil))
                    #expect(JVMFrameworkClasspathExposureRules.propertySourceAnnotation(getter, role: .nominalMember)
                        == (annotated && index == 1 ? " " + name : nil))
                }
            }
        }
    }

    @Test func composeCandidateSelectionPreservesUniqueMemberAndCallbackABI() {
        let classpath = JVMClasspathIndex()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let sema = SemaModule(symbols: SymbolTable(), types: types,
            bindings: BindingTable(), diagnostics: diagnostics, interner: interner)
        let ctx = CompilationContext(options: CompilerOptions(moduleName: "Fixture", inputs: [], outputPath: "/unused",
            emit: .jvmClass, target: .hostDefault(), includeStdlib: false),
            sourceManager: SourceManager(), diagnostics: diagnostics, interner: interner)
        let owner = "fixture/Screen"
        let unit = JVMKotlinType.named("kotlin/Unit", [], nullable: false)
        let callback = JVMKotlinType.function([], unit, receiver: nil, nullable: false, isComposable: true)
        let composer = JVMValueType.reference(JVMCompose.composer, nullable: false)
        let logical = JVMValueType.reference("kotlin/jvm/functions/Function0", nullable: false)
        let physical = JVMValueType.reference("kotlin/jvm/functions/Function2", nullable: false)
        let memberDescriptor = "(" + composer.descriptor + "I)V"
        var member = JVMForeignMethod(owner: owner, name: "screen", descriptor: memberDescriptor,
            parameters: [composer, .int], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        member.annotations = [JVMAnnotation(descriptor: ComposePlugin.jvmComposableDescriptor)]
        member.kotlinFunction = JVMKotlinFunction(name: "screen", jvmName: "screen", descriptor: memberDescriptor,
            result: "Unit", parameters: [], typeParameters: [], contextParameters: [], receiver: nil, isSuspend: false)
        let callbackDescriptor = "(" + physical.descriptor + ")V"
        var callbackMethod = JVMForeignMethod(owner: owner, name: "install", descriptor: callbackDescriptor,
            parameters: [physical], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        callbackMethod.kotlinFunction = JVMKotlinFunction(name: "install", jvmName: "install", descriptor: callbackDescriptor,
            result: "Unit", parameters: [.init(name: "content", sourceType: "@androidx.compose.runtime.Composable () -> Unit",
                isVararg: false, hasDefaultValue: true,
                callbackShape: .init(isNullable: false, isComposable: true, contextParameterCount: 0))],
            typeParameters: [], contextParameters: [], receiver: nil, isSuspend: false)
        classpath.classes[owner] = JVMClassInfo(name: owner, flags: 1, superclass: nil, interfaces: [],
            methods: [member, callbackMethod])
        classpath.kotlinMetadataByClass[owner] = JVMKotlinClassMetadata(classFlags: 0, companion: nil,
            typeParameters: [], functions: [
                JVMKotlinFunctionInfo(name: "screen", jvmName: "screen", descriptor: memberDescriptor, flags: 6,
                    typeParameters: [], receiver: nil, parameters: [], result: unit),
                JVMKotlinFunctionInfo(name: "install", jvmName: "install", descriptor: callbackDescriptor, flags: 6,
                    typeParameters: [], receiver: nil, parameters: [.init(name: "content", type: callback, varargType: nil,
                        hasDefault: true)], result: unit),
            ], properties: [], typeAliases: [], isPackage: false)
        let memberSelection = JVMClasspathPluginCandidateBinding(classpath: classpath, name: "screen", names: [],
            signature: FunctionSignature(parameterTypes: [], returnType: types.unitType), descriptorTypes: [], sema: sema,
            ctx: ctx, stubCallbacks: [])
        #expect(memberSelection.selectMember(from: [member])?.method.descriptor == memberDescriptor)
        #expect(memberSelection.selectMember(from: [member, member]) == nil)
        #expect(memberSelection.selectMember(from: [callbackMethod]) == nil)
        #expect(memberSelection.ordinaryFacts(for: member).isComposable)
        var unannotated = member
        unannotated.annotations = []
        #expect(memberSelection.selectMember(from: [unannotated]) == nil)
        #expect(!memberSelection.ordinaryFacts(for: unannotated).isComposable)
        #expect(!memberSelection.matchesAlternateABI(unannotated, callbackParameters: nil))
        var wrongOwner = JVMForeignMethod(owner: "fixture/Other", name: "screen", descriptor: memberDescriptor,
            parameters: [composer, .int], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        wrongOwner.kotlinFunction = member.kotlinFunction
        wrongOwner.annotations = member.annotations
        #expect(memberSelection.selectMember(from: [wrongOwner]) == nil)
        #expect(!memberSelection.ordinaryFacts(for: wrongOwner).isComposable)
        var staticMember = JVMForeignMethod(owner: owner, name: "screen", descriptor: memberDescriptor,
            parameters: [composer, .int], result: .unit, isStatic: true, isInterface: false, isAbstract: false)
        staticMember.kotlinFunction = member.kotlinFunction
        staticMember.annotations = member.annotations
        #expect(memberSelection.selectMember(from: [staticMember]) == nil)
        #expect(!memberSelection.ordinaryFacts(for: staticMember).isComposable)
        var wrongDescriptor = JVMForeignMethod(owner: owner, name: "screen", descriptor: "()V",
            parameters: [], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        wrongDescriptor.kotlinFunction = member.kotlinFunction
        wrongDescriptor.annotations = member.annotations
        #expect(memberSelection.selectMember(from: [wrongDescriptor]) == nil)
        #expect(memberSelection.matchOrdinaryCandidate(wrongDescriptor).eligible)
        #expect(!memberSelection.matchesAlternateABI(wrongDescriptor, callbackParameters: nil))
        #expect(!memberSelection.ordinaryFacts(for: wrongDescriptor).isComposable)
        let functionType = types.make(.functionType(FunctionType(params: [], returnType: types.unitType)))
        let callbackSelection = JVMClasspathPluginCandidateBinding(classpath: classpath, name: "install", names: ["content"],
            signature: FunctionSignature(parameterTypes: [functionType], returnType: types.unitType),
            descriptorTypes: [logical], sema: sema, ctx: ctx, stubCallbacks: [0])
        let selected = callbackSelection.selectMember(from: [callbackMethod])
        #expect(selected?.method.descriptor == callbackDescriptor)
        #expect(selected?.facts.callbackParameters == [0])
        #expect(selected?.requiresDefaults == true)
        #expect(callbackSelection.selectMember(from: [callbackMethod, callbackMethod]) == nil)
        let match = callbackSelection.matchOrdinaryCandidate(callbackMethod)
        #expect(match.eligible)
        #expect(match.callbackParameters == [0])
        let ordinaryCallbackFacts = callbackSelection.ordinaryFacts(for: callbackMethod)
        #expect(!ordinaryCallbackFacts.isComposable && ordinaryCallbackFacts.callbackParameters == [0])
        #expect(callbackSelection.matchesAlternateABI(callbackMethod, callbackParameters: match.callbackParameters))
        let ordinary = JVMForeignMethod(owner: owner, name: "install", descriptor: "(" + logical.descriptor + ")V",
            parameters: [logical], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        #expect(!callbackSelection.matchOrdinaryCandidate(ordinary).eligible)
        #expect(callbackSelection.selectMember(from: [ordinary]) == nil)
        #expect(callbackSelection.ordinaryFacts(for: ordinary).callbackParameters == nil)
        #expect(ComposePlugin.facadeBindingFacts(callbackMethod, in: classpath).callbackParameters == nil)
    }
}
