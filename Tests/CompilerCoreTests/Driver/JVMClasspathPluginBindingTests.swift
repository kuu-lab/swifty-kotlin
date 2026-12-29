@testable import CompilerCore
import Testing

struct JVMClasspathPluginBindingTests {
    @Test func projectedCallsAndBindingFactsStayScopedToExactIDs() {
        let state = JVMClasspathPluginBindings()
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
        state.resetEagerSymbols()
        #expect(state.composableSymbols.isEmpty)
        #expect(state.callbackParameters[symbol] == [0])
        #expect(state.importedCalls[symbol]?.defaultMask == 2)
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
                isVararg: false, hasDefaultValue: true)], typeParameters: [], contextParameters: [], receiver: nil, isSuspend: false)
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
        var wrongOwner = JVMForeignMethod(owner: "fixture/Other", name: "screen", descriptor: memberDescriptor,
            parameters: [composer, .int], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        wrongOwner.kotlinFunction = member.kotlinFunction
        wrongOwner.annotations = member.annotations
        #expect(memberSelection.selectMember(from: [wrongOwner]) == nil)
        var staticMember = JVMForeignMethod(owner: owner, name: "screen", descriptor: memberDescriptor,
            parameters: [composer, .int], result: .unit, isStatic: true, isInterface: false, isAbstract: false)
        staticMember.kotlinFunction = member.kotlinFunction
        staticMember.annotations = member.annotations
        #expect(memberSelection.selectMember(from: [staticMember]) == nil)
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
        #expect(callbackSelection.matchesAlternateABI(callbackMethod, callbackParameters: match.callbackParameters))
        let ordinary = JVMForeignMethod(owner: owner, name: "install", descriptor: "(" + logical.descriptor + ")V",
            parameters: [logical], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        #expect(!callbackSelection.matchOrdinaryCandidate(ordinary).eligible)
        #expect(callbackSelection.selectMember(from: [ordinary]) == nil)
        #expect(ComposePlugin.facadeBindingFacts(callbackMethod, in: classpath).callbackParameters == nil)
    }
}
