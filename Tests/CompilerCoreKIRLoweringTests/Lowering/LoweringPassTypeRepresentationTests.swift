@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

#if canImport(Testing)
import Foundation

extension LoweringPassRegressionTests {
    @Test
    func nonReifiedErasedReturnSharesDNNShapeButKeepsMissingSymbolPolicy() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let ordinaryName = interner.intern("T")
        let ordinary = symbols.define(
            kind: .typeParameter, name: ordinaryName, fqName: [ordinaryName],
            declSite: nil, visibility: .public
        )
        let reifiedName = interner.intern("R")
        let reified = symbols.define(
            kind: .typeParameter, name: reifiedName, fqName: [reifiedName],
            declSite: nil, visibility: .public, flags: [.reifiedTypeParameter]
        )
        let missing = SymbolID(rawValue: -123)
        #expect(symbols.symbol(missing) == nil)
        for (symbol, expectedReturn, expectedABI) in [
            (ordinary, true, true), (reified, false, false), (missing, true, false),
        ] {
            let parameter = types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .nullable)))
            for parts in [[parameter, types.anyType], [types.anyType, parameter]] {
                let dnn = types.make(.intersection(parts))
                #expect(kirDefinitelyNotNullTypeParameter(of: dnn, sema: sema) == parameter)
                #expect(kirIsNonReifiedErasedReturnType(dnn, sema: sema) == expectedReturn)
                #expect(kirIsNonReifiedErasedABIType(dnn, sema: sema) == expectedABI)
            }
            #expect(kirIsNonReifiedErasedReturnType(parameter, sema: sema) == expectedReturn)
            #expect(kirIsNonReifiedErasedABIType(parameter, sema: sema) == expectedABI)

            for parts in [[parameter, types.nullableAnyType], [parameter, types.stringType],
                          [parameter, types.anyType, types.stringType], [parameter]] {
                let nonDNN = types.make(.intersection(parts))
                #expect(kirDefinitelyNotNullTypeParameter(of: nonDNN, sema: sema) == nil)
                #expect(!kirIsNonReifiedErasedReturnType(nonDNN, sema: sema))
            }
        }
        #expect(!kirIsNonReifiedErasedReturnType(types.anyType, sema: sema))
        #expect(!kirIsNonReifiedErasedReturnType(types.intType, sema: sema))
    }

    @Test
    func testInheritedGenericFunctionReferenceTagsSubstitutedReturnType() throws {
        let source = """
        interface H<T> { fun foo(x: T, y: Int): T? }
        interface A : H<A>
        interface B<U> : H<U>

        fun main() {
            println(A::foo.returnType.toString())
            println(H<A>::foo.returnType.toString())
            println(B<Int>::foo.returnType.toString())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "InheritedGenericFuncRef", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "inherited generic function reference should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let taggedReturnTypes = findAllKIRFunctions(in: module).flatMap { function in
            function.body.flatMap { instruction -> [String] in
                guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                      arguments.count >= 3
                else { return [] }
                return function.body.compactMap { def in
                    guard case let .constValue(result, value) = def,
                          result == arguments[2],
                          case let .stringLiteral(name) = value
                    else { return nil }
                    return ctx.interner.resolve(name)
                }
            }
        }
        #expect(taggedReturnTypes.contains("A?"), "A::foo must tag the substituted return type")
        #expect(taggedReturnTypes.contains("T?"), "H<A>::foo must keep the declared return type")
        #expect(taggedReturnTypes.contains("U?"), "B<Int>::foo must keep the declared return type")
    }

    @Test
    func testInheritedGenericFunctionReferenceParameterMetadataUsesMemberScope() throws {
        let source = """
        interface H<T> { fun foo(x: T, y: Int): T? }
        interface A : H<A>
        interface B<U> : H<U>

        fun main() {
            println(A::foo.parameters[0].type.toString())
            println(A::foo.parameters[2].type.toString())
            println(H<A>::foo.parameters[0].type.toString())
            println(H<A>::foo.parameters[1].type.toString())
            println(B<Int>::foo.parameters[0].type.toString())
            println(B<Int>::foo.parameters[1].type.toString())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "InheritedGenericFuncRefParams", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "inherited generic function reference should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let parameterTypeNames = findAllKIRFunctions(in: module).flatMap { function in
            function.body.flatMap { instruction -> [String] in
                guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                      arguments.count >= 3
                else { return [] }
                return function.body.compactMap { def in
                    guard case let .constValue(result, value) = def,
                          result == arguments[2],
                          case let .stringLiteral(name) = value
                    else { return nil }
                    return ctx.interner.resolve(name)
                }
            }
        }
        #expect(parameterTypeNames.contains("A"), "A::foo instance parameter must be A")
        #expect(parameterTypeNames.contains("H<T>"), "H<A>::foo instance parameter must be H<T>")
        #expect(parameterTypeNames.contains("B<U>"), "B<Int>::foo instance parameter must be B<U>")
        #expect(parameterTypeNames.contains("T"), "H<A>::foo value parameter must keep T")
        #expect(parameterTypeNames.contains("U"), "B<Int>::foo value parameter must keep U")
        #expect(
            parameterTypeNames.contains("kotlin.Int"),
            "declared Int value parameter renders the qualified JVM name"
        )
    }
}

extension LoweringPassRegressionTests {

    @Test
    func testInheritedGenericPropertyReferenceTagsSubstitutedReturnType() throws {
        let source = """
        interface H<T> { val parent: T? }
        interface A : H<A>

        fun main() {
            A::parent.returnType.toString()
            H<A>::parent.returnType.toString()
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "InheritedGenericPropRef", emit: .kirDump, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "inherited generic property reference should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let taggedReturnTypes = findAllKIRFunctions(in: module).flatMap { function in
            function.body.flatMap { instruction -> [String] in
                guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                      arguments.count >= 3
                else { return [] }
                return function.body.compactMap { def in
                    guard case let .constValue(result, value) = def,
                          result == arguments[2],
                          case let .stringLiteral(name) = value
                    else { return nil }
                    return ctx.interner.resolve(name)
                }
            }
        }
        #expect(taggedReturnTypes.contains("A?"), "A::parent must tag the substituted return type")
        #expect(taggedReturnTypes.contains("T?"), "H<A>::parent must keep the declared return type")
    }
}

extension LoweringPassRegressionTests {
    @Test
    func objectAndInterfaceOwnersEmitMemberReflectionRegistration() throws {
        let source = """
            object O { var y: String = ""; fun g(): Int = 1 }
            interface IBase { fun baseFun() }
            interface I : IBase { var x: Int; fun f() }
            class Outer {
                object NestedObj { val p: Int = 1 }
                interface NestedIface { val q: Int }
            }
            fun main() {}
            """
        let ctx = try loweringContext(from: [source], moduleName: "ObjIfaceMembers", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)

        let kclassCreateName = ctx.interner.intern("__kk_kclass_create")
        let memberRegisterName = ctx.interner.intern("__kk_kclass_register_member")
        let ctorCreateName = ctx.interner.intern("__kk_kconstructor_create")
        let registerSuperName = ctx.interner.intern("__kk_type_register_super")
        let registerIfaceName = ctx.interner.intern("__kk_type_register_iface")
        let anySymbol = try #require(sema.types.anyClassSymbol)
        let anyNominalID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: anySymbol,
            sema: sema,
            interner: ctx.interner
        )
        let ibaseNominalID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: try #require(ctx.symbol("IBase")),
            sema: sema,
            interner: ctx.interner
        )

        let objectO = try #require(ctx.symbol("O"))
        let interfaceI = try #require(ctx.symbol("I"))
        let nestedObj = try #require(ctx.symbol("Outer.NestedObj"))
        let nestedIface = try #require(ctx.symbol("Outer.NestedIface"))
        let owners = [objectO, interfaceI, nestedObj, nestedIface]
        var ownerByToken: [Int64: SymbolID] = [:]
        for owner in owners {
            let nominalID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: ctx.interner)
            let token = RuntimeTypeCheckToken.encode(base: RuntimeTypeCheckToken.nominalBase, nullable: false, payload: nominalID)
            ownerByToken[token] = owner
        }
        try #require(ownerByToken.count == owners.count)

        var initializerOwners: Set<SymbolID> = []
        var memberCallsByOwner: [SymbolID: Int] = [:]
        var ctorCallsByOwner: [SymbolID: Int] = [:]
        var superTargetsByOwner: [SymbolID: [Int64]] = [:]
        var ifaceTargetsByOwner: [SymbolID: [Int64]] = [:]
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            var literalByExpr: [KIRExprID: Int64] = [:]
            for instruction in function.body {
                guard case let .constValue(result, .intLiteral(value)) = instruction
                else { continue }
                literalByExpr[result] = value
            }
            let targets = function.body.compactMap { instruction -> (SymbolID, KIRExprID)? in
                guard case let .call(_, callee, arguments, result?, _, _, _, _) = instruction,
                      callee == kclassCreateName, arguments.count == 2,
                      let token = literalByExpr[arguments[0]], let owner = ownerByToken[token]
                else { return nil }
                return (owner, result)
            }
            for (ownerSymbol, kclass) in targets {
                // The registration must use the KClass created for the actual owner.
                let memberCalls = function.body.filter { instruction in
                    guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                          callee == memberRegisterName else { return false }
                    return arguments.first == kclass
                }
                // Constructor registration is forbidden even in a second initializer
                // which creates this KClass but registers no members.
                let constructorCalls = function.body.filter { instruction in
                    guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                          callee == ctorCreateName else { return false }
                    return (arguments.indices.contains(6) && arguments[6] == kclass)
                        || !memberCalls.isEmpty
                }
                if !constructorCalls.isEmpty {
                    ctorCallsByOwner[ownerSymbol, default: 0] += constructorCalls.count
                }
                guard !memberCalls.isEmpty else { continue }
                #expect(function.body.filter { instruction in
                    if case let .call(_, callee, _, _, _, _, _, _) = instruction { return callee == memberRegisterName }
                    return false
                }.count == memberCalls.count, "Every member registration must refer to the owner's KClass")
                let inserted = initializerOwners.insert(ownerSymbol).inserted
                #expect(inserted)
                memberCallsByOwner[ownerSymbol, default: 0] += memberCalls.count
                for instruction in function.body {
                    guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction
                    else { continue }
                    switch callee {
                    case registerSuperName:
                        let target = arguments.dropFirst().first.flatMap { literalByExpr[$0] }
                        superTargetsByOwner[ownerSymbol, default: []].append(target ?? -1)
                    case registerIfaceName:
                        let target = arguments.dropFirst().first.flatMap { literalByExpr[$0] }
                        ifaceTargetsByOwner[ownerSymbol, default: []].append(target ?? -1)
                    default:
                        break
                    }
                }
            }
        }
        #expect(initializerOwners == Set(owners))

        #expect(sema.symbols.symbol(objectO)?.kind == .object)
        #expect(memberCallsByOwner[objectO] == 2)
        #expect(sema.symbols.symbol(interfaceI)?.kind == .interface)
        #expect(memberCallsByOwner[interfaceI] == 2)
        #expect(memberCallsByOwner[nestedObj] == 1)
        #expect(memberCallsByOwner[nestedIface] == 1)

        #expect(ctorCallsByOwner[objectO] == nil)
        #expect(ctorCallsByOwner[interfaceI] == nil)
        #expect(ctorCallsByOwner[nestedObj] == nil)
        #expect(ctorCallsByOwner[nestedIface] == nil)

        #expect(superTargetsByOwner[interfaceI]?.contains(anyNominalID) == true)
        #expect(ifaceTargetsByOwner[interfaceI]?.contains(ibaseNominalID) == true)
        #expect(superTargetsByOwner[nestedIface]?.contains(anyNominalID) == true)
    }
}
#endif

@Suite
struct ProjectedGenericReturnCarrierTests {
    @Test
    func projectionsDoNotReplaceTheResolvedReturnCarrier() throws {
        let ctx = makeContextFromSource("""
        class Cell<T>(val value: T)
        fun <T : Any> Cell<T?>.read(): T? = value
        fun <T : Any> Cell<T?>.readWith(fallback: T): T? = value ?: fallback
        fun <T> Cell<out T>.readOut(): T? = value
        fun <T> Cell<out T>.readOutWith(fallback: T): T? = value ?: fallback

        fun captured(box: Cell<in String?>): Any? = box.read()
        fun capturedWithArgument(box: Cell<in String?>): Any? = box.readWith("fallback")
        fun covariant(box: Cell<out String?>): String? = box.readOut()
        fun star(box: Cell<*>): Any? = box.readOut()
        fun starWithArgument(box: Cell<*>): Any? = box.readOutWith("fallback")
        fun invariantString(box: Cell<String?>): String? = box.read()
        fun invariantLong(box: Cell<Long?>): Long? = box.read()
        fun invariantDouble(box: Cell<Double?>): Double? = box.read()
        """)
        try runToKIR(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)

        let projections = [
            ("captured", "read"), ("capturedWithArgument", "readWith"),
            ("covariant", "readOut"), ("star", "readOut"),
            ("starWithArgument", "readOutWith"),
        ]
        var beforeLowering: [String: TypeID] = [:]
        for (caller, callee) in projections {
            beforeLowering[caller] = try callResultType(caller: caller, callee: callee, ctx: ctx)
        }
        #expect(beforeLowering["captured"] == sema.types.nullableAnyType)
        #expect(beforeLowering["starWithArgument"] == sema.types.nullableAnyType)

        try LoweringPhase().run(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        for (caller, callee) in projections {
            #expect(try callResultType(caller: caller, callee: callee, ctx: ctx) == beforeLowering[caller], "\(caller)")
        }
        for (caller, type) in [
            ("invariantString", sema.types.makeNullable(sema.types.stringType)),
            ("invariantLong", sema.types.makeNullable(sema.types.longType)),
            ("invariantDouble", sema.types.makeNullable(sema.types.doubleType)),
        ] {
            #expect(try callResultType(caller: caller, callee: "read", ctx: ctx) == type, "\(caller)")
        }
    }

    private func callResultType(caller: String, callee: String, ctx: CompilationContext) throws -> TypeID {
        let module = try #require(ctx.kir)
        let results = module.arena.declarations.flatMap { declaration -> [KIRExprID] in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name) == caller
            else { return [] }
            return function.body.compactMap { instruction in
                guard case let .call(_, name, _, result, _, _, _, _) = instruction,
                      ctx.interner.resolve(name) == callee
                else { return nil }
                return result
            }
        }
        #expect(results.count == 1)
        let result = try #require(results.first)
        return try #require(module.arena.exprType(result))
    }
}
