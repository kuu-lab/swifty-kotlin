#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testNullableUnderlyingValueClassInitBoxesIntoNullableSlot() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?)
        fun store(): V? = V(null)
        """
        let callees = try loweredCallees(for: source, function: "store", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.valueClassBox.name), "V -> V? must box the payload into the nominal value-class box: \(callees)")
        #expect(!callees.contains(RuntimeCall.tagValueClassBox.name), "Nullable-underlying value classes must not use the primitive tag path: \(callees)")
    }

    @Test
    func testNullableUnderlyingValueClassUnwrapUnboxes() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?)
        fun unwrap(v: V?): V = v!!
        """
        let callees = try loweredCallees(for: source, function: "unwrap", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.valueClassUnbox.name), "V? -> V must unbox the nominal box back to the payload: \(callees)")
    }

    @Test
    func testNullableUnderlyingValueClassArgumentUnboxesForNonNullParameter() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?)
        fun take(v: V): String? = v.x
        fun call(v: V?): String? = take(v!!)
        """
        let callees = try loweredCallees(for: source, function: "call", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.valueClassUnbox.name), "Passing V? where V is expected must unbox: \(callees)")
    }

    @Test
    func testNullableUnderlyingValueClassSafeReadUsesInboundsFieldAccess() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?)
        fun read(v: V?): String? = v?.x
        """
        let callees = try loweredCallees(for: source, function: "read", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.arrayGetInbounds.name), "v?.x must read the payload field out of the value-class box: \(callees)")
    }

    @Test
    func testNestedNullableValueClassSafeCallBoxesMemberResult() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?)
        @JvmInline
        value class V2(val x: V)
        fun read(n: V2?): V? = n?.x
        """
        let callees = try loweredCallees(for: source, function: "read", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.arrayGetInbounds.name), "n?.x must read the V field out of the V2 box: \(callees)")
        #expect(callees.contains(RuntimeCall.valueClassBox.name), "The non-null V member result must be boxed before merging into V?: \(callees)")
    }

    @Test
    func testNestedNullableValueClassChainedSafeCallBoxesMemberResult() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?)
        @JvmInline
        value class V2(val x: V)
        fun read(n: V2?): String? = n?.x?.x
        """
        let callees = try loweredCallees(for: source, function: "read", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.valueClassBox.name), "n?.x must produce a boxed V before the chained ?.x field read: \(callees)")
        #expect(callees.filter { $0 == RuntimeCall.arrayGetInbounds.name }.count >= 2, "Both ?.x levels must read fields through value-class boxes: \(callees)")
    }

    @Test
    func testNullableUnderlyingValueClassAnyBoundaryUsesValueClassBox() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?)
        fun erase(): Any = V(null)
        """
        let callees = try loweredCallees(for: source, function: "erase", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.valueClassBox.name), "V -> Any must keep the nominal value-class identity in its box: \(callees)")
        #expect(!callees.contains(RuntimeCall.tagValueClassBox.name), "V -> Any must not tag a bare payload pointer: \(callees)")
    }

    @Test
    func testNullableUnderlyingValueClassFieldReadDoesNotReboxPayload() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: Any?)
        fun isNull(v: V): Boolean = v.x == null
        """
        let callees = try loweredCallees(for: source, function: "isNull", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.valueClassBox.name), "Reading V.x must preserve the raw nullable payload instead of boxing V: \(callees)")
    }

    @Test
    func testNullableUnderlyingValueClassMemberCallUnboxesReceiver() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class V(val x: String?) {
            fun tag(): String = "V(" + (x ?: "<null>") + ")"
        }
        fun read(v: V?): String? = v?.tag()
        """
        let callees = try loweredCallees(for: source, function: "read", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.valueClassUnbox.name), "Calling a member on V? must unbox the receiver before dispatch: \(callees)")
    }

    @Test
    func testNonNullableUnderlyingValueClassKeepsExistingRepresentation() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class S(val x: String)
        fun store(s: S): S? = s
        """
        let callees = try loweredCallees(for: source, function: "store", includeStdlib: false)
        #expect(!callees.contains(RuntimeCall.valueClassBox.name), "A value class whose payload cannot be null must keep its existing representation: \(callees)")
        #expect(!callees.contains(RuntimeCall.valueClassUnbox.name), "A value class whose payload cannot be null must not emit kk_value_class_unbox: \(callees)")
    }

    @Test
    func testConcreteGenericValueClassUsesInstantiatedUnderlyingTypeAtGenericBoundary() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class IC<T: Int>(val i: T) {
            init { counter += i }
        }
        var counter = 0
        fun <T> id(t: T) = t
        fun pass() {
            val ic = IC(42)
            counter = 0
            id(ic)
        }
        """
        let callees = try loweredCallees(for: source, function: "pass", includeStdlib: false)
        #expect(
            callees.contains(RuntimeCall.tagValueClassBox.name),
            "IC<Int> has a non-null Int payload and must use primitive boxing with its value-class tag: \(callees)"
        )
        #expect(
            !callees.contains(RuntimeCall.valueClassBox.name),
            "IC<Int> must not use the nominal box reserved for nullable underlying representations: \(callees)"
        )
    }

    @Test
    func testErasedGenericValueClassStillUsesNominalBoxAtGenericBoundary() throws {
        let source = """
        annotation class JvmInline
        @JvmInline
        value class Box<T>(val value: T)
        fun <T> id(value: T): T = value
        fun <T> erase(value: Box<T>): Any = id(value)
        """
        let callees = try loweredCallees(for: source, function: "erase", includeStdlib: false)
        #expect(
            callees.contains(RuntimeCall.valueClassBox.name),
            "An erased generic payload may carry null and must retain the nominal value-class box: \(callees)"
        )
        #expect(
            !callees.contains(RuntimeCall.tagValueClassBox.name),
            "An erased generic payload must not use the primitive box-and-tag route: \(callees)"
        )
    }

    private func loweredCallees(for source: String, function functionName: String, includeStdlib: Bool = true) throws -> [String] {
        var callees: [String] = []
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .object, includeStdlib: includeStdlib)
            try runToLowering(ctx)

            for path in paths {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "Unexpected errors for \(path): \(errors.map(\.message))")
            }

            let module: KIRModule = try #require(ctx.kir)
            let interner = ctx.interner
            let function = try findKIRFunction(named: functionName, in: module, interner: interner)
            callees = extractCallees(from: function.body, interner: interner)
        }
        return callees
    }
}

extension LoweringPassRegressionTests {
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
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_callable_ref_tag_kfunction",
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
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_kparameter_create_typed",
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
    func testInheritedGenericPropertyReferenceLeanSubstitution() throws {
        let variables = (0 ... 4).map { TypeVarID(rawValue: Int32($0)) }
        let first = TypeID(rawValue: 40)
        let second = TypeID(rawValue: Int32.min)
        let third = TypeID.invalid
        let assignments = try #require(LeanParser.liftedTypeArgumentSubstitution(
            variables: [variables[2], variables[0], nil, variables[4], variables[1]],
            arguments: [.invariant(first), .star, .invariant(first), .out(second), .in(third), .invariant(first)]
        ))
        #expect(assignments == [variables[2]: first, variables[4]: second, variables[1]: third])

        let shortAssignments = try #require(LeanParser.liftedTypeArgumentSubstitution(
            variables: variables.map(Optional.some),
            arguments: [.invariant(first)]
        ))
        #expect(shortAssignments == [variables[0]: first])
        #expect(LeanParser.liftedTypeArgumentSubstitution(variables: [variables[0]], arguments: [.star]) == [:])
        #expect(LeanParser.liftedTypeArgumentSubstitution(variables: [], arguments: [.invariant(first)]) == [:])
    }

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
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_callable_ref_tag_kproperty",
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

        let memberRegisterName = ctx.interner.intern("__kk_kclass_register_member")
        let ctorCreateName = ctx.interner.intern("__kk_kconstructor_create")
        let registerSuperName = ctx.interner.intern("kk_type_register_super")
        let registerIfaceName = ctx.interner.intern("kk_type_register_iface")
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

        var memberCallsByOwner: [SymbolID: Int] = [:]
        var ctorCallsByOwner: [SymbolID: Int] = [:]
        var superTargetsByOwner: [SymbolID: [Int64]] = [:]
        var ifaceTargetsByOwner: [SymbolID: [Int64]] = [:]
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("__ctor_reflect_init_")
            else { continue }
            let rawSuffix = ctx.interner.resolve(function.name)
                .split(separator: "_").last.flatMap { Int32($0) }
            let ownerSymbol = try #require(rawSuffix.map { SymbolID(rawValue: $0) })
            var literalByExpr: [KIRExprID: Int64] = [:]
            for instruction in function.body {
                guard case let .constValue(result, .intLiteral(value)) = instruction
                else { continue }
                literalByExpr[result] = value
            }
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction
                else { continue }
                switch callee {
                case memberRegisterName:
                    memberCallsByOwner[ownerSymbol, default: 0] += 1
                case ctorCreateName:
                    ctorCallsByOwner[ownerSymbol, default: 0] += 1
                case registerSuperName:
                    let target = arguments.dropFirst().first.flatMap { literalByExpr[$0] }
                    superTargetsByOwner[ownerSymbol, default: []]
                        .append(target ?? -1)
                case registerIfaceName:
                    let target = arguments.dropFirst().first.flatMap { literalByExpr[$0] }
                    ifaceTargetsByOwner[ownerSymbol, default: []]
                        .append(target ?? -1)
                default:
                    break
                }
            }
        }

        func ownerSymbol(named name: String) throws -> SymbolID {
            let interned = ctx.interner.intern(name)
            let symbol = try #require(Set(memberCallsByOwner.keys)
                .union(ctorCallsByOwner.keys)
                .union(superTargetsByOwner.keys)
                .union(ifaceTargetsByOwner.keys)
                .first { sema.symbols.symbol($0)?.name == interned })
            return symbol
        }

        let objectO = try ownerSymbol(named: "O")
        let interfaceI = try ownerSymbol(named: "I")
        let nestedObj = try ownerSymbol(named: "NestedObj")
        let nestedIface = try ownerSymbol(named: "NestedIface")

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
