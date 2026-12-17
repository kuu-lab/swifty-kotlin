#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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
