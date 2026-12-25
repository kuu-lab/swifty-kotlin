@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

#if canImport(Testing)

@Suite
struct CallableReferenceBranchJoinLeanTests {

    @Test
    func productionIfWhenAndPropertyReferenceBranches() throws {
        let ctx = try semaContext(from: """
            fun narrowWhen(): String = "narrow"
            fun wideWhen(): Any = "wide"
            fun wideIf(): Any = "wide"
            fun wideMixed(): Any = "wide"
            class Holder<T>(val propertyForJoin: T) {
                fun getJoined(): T = propertyForJoin
            }
            fun chooseWhen(flag: Boolean) = when (flag) {
                true -> { val marker = 1; ::narrowWhen }
                else -> ::wideWhen
            }
            fun chooseIf(flag: Boolean, holder: Holder<String>) =
                if (flag) holder::getJoined else ::wideIf
            fun chooseMixed(flag: Boolean, holder: Holder<String>) =
                if (flag) holder::propertyForJoin else ::wideMixed
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let narrowReference = try #require(reference(named: "narrowWhen", in: ast, interner: ctx.interner))
        let wideWhenReference = try #require(reference(named: "wideWhen", in: ast, interner: ctx.interner))
        let narrowBinding = try #require(sema.bindings.callableReferenceBinding(for: narrowReference))
        #expect(narrowBinding.isCallableReferenceAdapter)
        let whenReferenceType = try #require(sema.bindings.exprType(for: narrowReference))
        #expect(whenReferenceType == sema.bindings.exprType(for: wideWhenReference))
        let whenWrapper = try #require(blockWrapper(endingIn: narrowReference, in: ast))
        #expect(sema.bindings.exprType(for: whenWrapper) == whenReferenceType)

        let boundReference = try #require(reference(named: "getJoined", in: ast, interner: ctx.interner))
        let wideIfReference = try #require(reference(named: "wideIf", in: ast, interner: ctx.interner))
        let boundBinding = try #require(sema.bindings.callableReferenceBinding(for: boundReference))
        #expect(boundBinding.isCallableReferenceAdapter)
        #expect(ctx.interner.resolve(sema.symbols.symbol(boundBinding.chosenCallee)?.name ?? .invalid) == "getJoined")
        #expect(boundBinding.substitutedTypeArguments.isEmpty)
        #expect(boundBinding.dispatchReceiverSymbol == nil)
        #expect(sema.bindings.callableRefKind(for: boundReference) == .functionRef)
        #expect(sema.bindings.exprType(for: boundReference) == sema.bindings.exprType(for: wideIfReference))

        let propertyReference = try #require(reference(named: "propertyForJoin", in: ast, interner: ctx.interner))
        let wideMixedReference = try #require(reference(named: "wideMixed", in: ast, interner: ctx.interner))
        #expect(sema.bindings.callableRefKind(for: propertyReference) == .propertyRef)
        #expect((sema.bindings.callableReferenceBinding(for: propertyReference)?.isCallableReferenceAdapter ?? false) == false)
        #expect((sema.bindings.callableReferenceBinding(for: wideMixedReference)?.isCallableReferenceAdapter ?? false) == false)

        let joinedFunctionType = try #require({
            if case let .functionType(functionType) = sema.types.kind(of: whenReferenceType) {
                return functionType
            }
            return nil
        }())
        let narrowType = sema.types.make(.functionType(FunctionType(
            contextReceivers: joinedFunctionType.contextReceivers,
            receiver: joinedFunctionType.receiver,
            params: joinedFunctionType.params,
            returnType: sema.types.stringType,
            isSuspend: joinedFunctionType.isSuspend,
            isCallableReference: joinedFunctionType.isCallableReference,
            nullability: joinedFunctionType.nullability,
            throws: joinedFunctionType.throws
        )))
        #expect(sema.types.isSubtype(narrowType, whenReferenceType))

        let metadata = CallBinding(
            chosenCallee: narrowBinding.chosenCallee,
            substitutedTypeArguments: [sema.types.stringType],
            parameterMapping: [0: 1],
            contextParameterArgumentMapping: [2: 3],
            defaultArgumentOwner: narrowBinding.chosenCallee,
            dispatchReceiverSymbol: narrowBinding.chosenCallee,
            contextParameterReceiverSymbols: [narrowBinding.chosenCallee, nil],
            hidesKCallable: true,
            boundContextParameterTypes: [sema.types.stringType]
        )
        sema.bindings.bindCallableReference(narrowReference, binding: metadata)
        sema.bindings.bindExprType(narrowReference, type: narrowType)

        let range = try #require(ast.arena.exprRange(narrowReference))
        let innerBlock = ast.arena.appendExpr(.blockExpr(
            statements: [], trailingExpr: narrowReference, range: range
        ))
        let outerBlock = ast.arena.appendExpr(.blockExpr(
            statements: [], trailingExpr: innerBlock, range: range
        ))
        ControlFlowTypeChecker.adaptCallableReferenceBranches(
            expressions: [outerBlock, wideWhenReference],
            branchTypes: [narrowType, whenReferenceType],
            resultType: whenReferenceType,
            ast: ast,
            sema: sema
        )

        let adaptedBinding = try #require(sema.bindings.callableReferenceBinding(for: narrowReference))
        #expect(adaptedBinding.chosenCallee == metadata.chosenCallee)
        #expect(adaptedBinding.substitutedTypeArguments == metadata.substitutedTypeArguments)
        #expect(adaptedBinding.parameterMapping == metadata.parameterMapping)
        #expect(adaptedBinding.contextParameterArgumentMapping == metadata.contextParameterArgumentMapping)
        #expect(adaptedBinding.defaultArgumentOwner == metadata.defaultArgumentOwner)
        #expect(adaptedBinding.dispatchReceiverSymbol == metadata.dispatchReceiverSymbol)
        #expect(adaptedBinding.contextParameterReceiverSymbols.count == 2)
        #expect(adaptedBinding.contextParameterReceiverSymbols[0] == metadata.contextParameterReceiverSymbols[0])
        #expect(adaptedBinding.contextParameterReceiverSymbols[1] == nil)
        #expect(adaptedBinding.isCallableReferenceAdapter)
        #expect(adaptedBinding.hidesKCallable)
        #expect(adaptedBinding.boundContextParameterTypes == metadata.boundContextParameterTypes)
        #expect(sema.bindings.exprType(for: narrowReference) == whenReferenceType)
        #expect(sema.bindings.exprType(for: innerBlock) == whenReferenceType)
        #expect(sema.bindings.exprType(for: outerBlock) == whenReferenceType)
    }

    private func reference(named name: String, in ast: ASTModule, interner: StringInterner) -> ExprID? {
        ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(expression),
                  interner.resolve(member) == name
            else {
                return nil
            }
            return expression
        }.first
    }

    private func blockWrapper(endingIn reference: ExprID, in ast: ASTModule) -> ExprID? {
        ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            guard case let .blockExpr(_, trailingExpr?, _) = ast.arena.expr(expression),
                  terminalReference(in: trailingExpr, ast: ast) == reference
            else {
                return nil
            }
            return expression
        }.first
    }

    private func terminalReference(in expression: ExprID, ast: ASTModule) -> ExprID? {
        return switch ast.arena.expr(expression) {
        case .callableRef:
            expression
        case let .blockExpr(_, trailingExpr?, _):
            terminalReference(in: trailingExpr, ast: ast)
        default:
            nil
        }
    }
}
#endif

@Suite
struct CallableReferenceInferenceContextLeanTests {
    private let helpers = TypeCheckHelpers()
    private let inference = SymbolID(rawValue: 41)
    private let otherInference = SymbolID(rawValue: 42)
    private let rigid = SymbolID(rawValue: 43)
    private let nominal = SymbolID(rawValue: 44)
    private let sema = SemaModule(
        symbols: SymbolTable(), types: TypeSystem(), bindings: BindingTable(), diagnostics: DiagnosticEngine()
    )

    private var types: TypeSystem { sema.types }

    private var parameters: Set<SymbolID> { [inference, otherInference] }

    private func contains(_ type: TypeID) -> Bool {
        helpers.callableReferenceExpectedTypeHasInferenceParameters(type, inferenceParameters: parameters, sema: sema)
    }

    private func postponed(_ type: TypeID?) -> SymbolID? {
        helpers.postponedCallableReferenceReturnTypeParameter(type, inferenceParameters: parameters, sema: sema)
    }

    private func function(
        contexts: [TypeID] = [], receiver: TypeID? = nil, inputs: [TypeID] = [], result: TypeID
    ) -> TypeID {
        types.make(.functionType(FunctionType(
            contextReceivers: contexts, receiver: receiver, params: inputs, returnType: result
        )))
    }

    @Test
    func containmentFollowsProjectedAndEnclosingArgumentsButSkipsStarsAndCaptureBounds() {
        let variable = types.make(.typeParam(TypeParamType(symbol: inference, nullability: .nullable)))
        let capture = types.make(.typeParam(TypeParamType(
            symbol: inference, capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: variable)
        )))
        let star = types.make(.classType(ClassType(classSymbol: nominal, args: [.star])))
        let projected = types.make(.classType(ClassType(classSymbol: nominal, args: [.star, .out(variable)])))
        let enclosing = types.make(.classType(ClassType(classSymbol: nominal, enclosingTypeArgs: [.in(variable)])))
        let invariant = types.make(.classType(ClassType(classSymbol: nominal, args: [.invariant(variable)])))
        let classToken = types.make(.kClassType(KClassType(argument: variable)))
        #expect(!contains(star))
        #expect(!contains(capture))
        #expect(contains(projected))
        #expect(contains(enclosing))
        #expect(contains(invariant))
        #expect(contains(classToken))
        #expect(!contains(types.make(.typeParam(TypeParamType(symbol: rigid)))))
        #expect(!helpers.callableReferenceExpectedTypeHasInferenceParameters(
            variable, inferenceParameters: [], sema: sema
        ))
    }

    @Test
    func contextAndExtensionReceiversAndNestedIntersectionInputsBlockPostponement() {
        let variable = types.make(.typeParam(TypeParamType(symbol: inference)))
        let other = types.make(.typeParam(TypeParamType(symbol: otherInference, nullability: .nullable)))
        let intersection = types.make(.intersection([types.nullableNothingType, other]))
        let nested = function(inputs: [types.intType], result: intersection)
        #expect(contains(intersection))
        #expect(contains(function(contexts: [other], result: types.intType)))
        #expect(contains(function(receiver: other, result: types.intType)))
        #expect(contains(function(inputs: [nested, nested], result: types.intType)))
        #expect(postponed(function(contexts: [other], result: variable)) == nil)
        #expect(postponed(function(receiver: other, result: variable)) == nil)
        #expect(postponed(function(inputs: [nested, nested], result: variable)) == nil)
        #expect(postponed(function(result: intersection)) == nil)
        #expect(postponed(intersection) == nil)
    }

    @Test
    func onlyDirectReturnParameterCanBePostponedEvenWhenCaptured() {
        let variable = types.make(.typeParam(TypeParamType(symbol: inference, nullability: .nullable)))
        let capture = types.make(.typeParam(TypeParamType(
            symbol: inference, capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: variable)
        )))
        let star = types.make(.classType(ClassType(classSymbol: nominal, args: [.star])))
        let rigidReturn = types.make(.typeParam(TypeParamType(symbol: rigid)))
        #expect(contains(function(result: variable)))
        #expect(!contains(function(result: capture)))
        #expect(postponed(function(inputs: [star], result: variable)) == inference)
        #expect(postponed(function(receiver: capture, result: capture)) == inference)
        #expect(postponed(function(result: rigidReturn)) == nil)
        #expect(postponed(function(result: function(result: variable))) == nil)
        #expect(postponed(nil) == nil)
    }
}

@Suite
struct CallableReferenceVarargMemberTests {
    @Test func reflectiveCallUsesDeclaredVarargAndOrdinaryExtensionTier() throws {
        let ctx = try semaContext(from: """
        package sample

        fun (() -> Int).call(label: String): String = "extension:" + label
        fun value(): Int = 7
        fun arg(value: Int): Int = value
        fun check(flag: () -> Int) {
            val noArgs: Int = (::value).call()
            val positional: Int = (::arg).call(7)
            val spread: Int = (::arg).call(*arrayOf(7))
            val named: Int = (::arg).call(args = arrayOf(7))
            val lexical: String = flag.call(label = "lambda")
            val reference: String = (::value).call(label = "reference")
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let memberName = ["kotlin", "reflect", "KCallable", "call"].map(ctx.interner.intern)
        let extensionName = ["sample", "call"].map(ctx.interner.intern)
        var memberCalls = 0
        var extensionCalls = 0
        var namedCalls = 0
        for (id, binding) in sema.bindings.callBindings {
            guard let declaration = sema.symbols.symbol(binding.chosenCallee),
                  declaration.fqName == memberName || declaration.fqName == extensionName,
                  case let .memberCall(_, _, _, args, _)? = ast.arena.expr(id)
            else { continue }
            if declaration.fqName == memberName {
                memberCalls += 1
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                if args.first?.label == ctx.interner.intern("args") {
                    namedCalls += 1
                    #expect(binding.parameterMapping == [0: 0])
                    #expect(signature.valueParameterIsVararg == [true])
                    #expect(args.first?.isSpread == false)
                }
            } else {
                extensionCalls += 1
            }
        }
        #expect(memberCalls == 4)
        #expect(namedCalls == 1)
        #expect(extensionCalls == 2)
    }

    @Test func rawReflectiveCallRejectsUnsupportedTypeArgumentsAndLabels() throws {
        let ctx = makeContextFromSource("""
        fun target(): Int = 7
        fun check() {
            (::target).call<String>()
            (::target).call(wrong = 7)
        }
        """, includeStdlib: true)
        try runSema(ctx)
        let lines = Set(ctx.errorDiagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        })
        #expect(lines == [3, 4])
    }
}

@Suite
struct CallableReferenceCallByContextTests {
    @Test func callableReferenceCallByRejectsExplicitFunctionTypeArguments() throws {
        _ = try semaContext(from: """
        fun target(): Int = 7
        fun check() { (::target).callBy<String>(emptyMap()) }
        """, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: true)
    }

    @Test func inapplicableCallableReferenceMemberDoesNotMaskExtensionAmbiguity() throws {
        _ = try semaContext(from: """
        interface Left
        interface Right
        class Both : Left, Right
        fun (() -> Int).callBy(value: Left): String = "left"
        fun (() -> Int).callBy(value: Right): String = "right"
        fun target(): Int = 7
        fun check(): String = (::target).callBy(Both())
        """, expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: true)
    }

    @Test func applicableCallableReferenceMemberWinsBeforeExpectedReturnType() throws {
        _ = try semaContext(from: """
        import kotlin.reflect.KParameter
        fun (() -> Int).callBy(args: Map<KParameter, Any?>): String = "extension"
        fun target(): Int = 7
        fun check(): String = (::target).callBy(emptyMap())
        """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: true)
    }

    @Test(arguments: [EmitMode.kirDump])
    func boundCallByContextualizesEmptyMap(mode: EmitMode) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.*
        class Sample { fun value(): Int = 42 }
        fun check() {
            val bound = Sample()::value
            val inferred: Int = bound.callBy(emptyMap())
            val explicit: Int = bound.callBy(emptyMap<KParameter, Any?>())
            val cast = bound as KFunction<*>
            val erased: Any? = cast.callBy(emptyMap())
        }
        """, emit: mode, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [EmitMode.kirDump])
    func incompatibleMapKeyTypeStillReportsAnError(mode: EmitMode) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.*
        class Sample { fun value(): Int = 42 }
        fun check() {
            val bound = Sample()::value
            bound.callBy(emptyMap<String, Any?>())
        }
        """, expecting: [.error(atLeast: true)], emit: mode, includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
    }
}

@Suite
struct CallableReferenceCallByExtensionTests {
    private func check(_ sources: [String], mode: EmitMode, expectsError: Bool = false) throws {
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: mode, includeStdlib: true)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == expectsError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
        }
    }

    @Test(arguments: [EmitMode.kirDump])
    func stringExtensionsKeepTheirExpectedArgumentAndReturnTypes(mode: EmitMode) throws {
        try check(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(label: String): String = "custom:" + label
        fun (() -> Int).withLabel(label: String): String = "control:" + label
        fun <T : String> label(): T = "generic" as T
        fun value(): Int = 42
        fun check() {
            val ref = ::value
            val control: String = ref.withLabel("x")
            val custom: String = ref.callBy("x")
            val generic: String = ref.callBy(label())
            val member: Int = ref.callBy(emptyMap())
            val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
            val erased: Any? = (ref as KFunction<*>).callBy(emptyMap())
        }
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.kirDump])
    func mapExtensionDoesNotDisplaceApplicableReflectiveMember(mode: EmitMode) throws {
        try check(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(args: Map<String, Any?>): String = "custom"
        fun value(): Int = 42
        fun check() {
            val ref = ::value
            val custom: String = ref.callBy(emptyMap<String, Any?>())
            val populated: String = ref.callBy(mapOf("label" to 1))
            val member: Int = ref.callBy(emptyMap())
            val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
        }
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.kirDump])
    func explicitlyImportedExtensionIsVisible(mode: EmitMode) throws {
        try check(["""
        package extras
        fun (() -> Int).callBy(label: String): String = label
        """, """
        package consumer
        import extras.callBy
        fun value(): Int = 42
        fun check(): String = (::value).callBy("imported")
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.kirDump])
    func unimportedExtensionDoesNotBecomeVisible(mode: EmitMode) throws {
        try check(["""
        package extras
        fun (() -> Int).callBy(label: String): String = label
        """, """
        package consumer
        fun value(): Int = 42
        fun check(): String = (::value).callBy("unimported")
        """], mode: mode, expectsError: true)
    }

    @Test(arguments: [EmitMode.kirDump])
    func inapplicableExtensionDoesNotAllowAnInvalidMemberMap(mode: EmitMode) throws {
        try check(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(label: Boolean): String = "custom"
        fun value(): Int = 42
        fun check() { (::value).callBy(emptyMap<String, Any?>()) }
        """], mode: mode, expectsError: true)
    }
}
