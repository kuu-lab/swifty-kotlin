#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct SuperReferenceLeanTests {
    @Test func bindsClassAndQualifiedInterfacesWithLiftedTypeArguments() throws {
        let ctx = try semaContext(from: """
        interface Left<T> { fun leftValue(x: T): T = x }
        interface Right { fun rightValue(): Int = 4 }
        open class Base<T> {
            fun baseValue(x: T): T = x
            fun qualifiedBaseValue(x: T): T = x
        }
        class Child : Left<String>, Base<Int>(), Right {
            fun bareClass(): Int = super.baseValue(1)
            fun qualifiedClass(): Int = super<Base>.qualifiedBaseValue(2)
            fun qualifiedLeft(): String = super<Left>.leftValue("left")
            fun qualifiedRight(): Int = super<Right>.rightValue()
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        try assertSuperReceiver(of: "baseValue", in: ctx, owner: "Base", arguments: [.invariant(sema.types.intType)])
        try assertSuperReceiver(of: "qualifiedBaseValue", in: ctx, owner: "Base", arguments: [.invariant(sema.types.intType)])
        try assertSuperReceiver(of: "leftValue", in: ctx, owner: "Left", arguments: [.invariant(sema.types.stringType)])
        try assertSuperReceiver(of: "rightValue", in: ctx, owner: "Right")
    }

    @Test func selectsTheSuperReceiverBeforeMemberLookup() throws {
        let ctx = try semaContext(from: """
        interface Left
        interface Right
        open class Base<T>
        class Mixed : Left, Base<Int>(), Right {
            fun test() = super.missingOnBase()
        }
        interface InterfacesOnly : Left, Right {
            fun test() = super.missingOnInterface()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'missingOnBase'"),
            .error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'missingOnInterface'"),
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        try assertSuperReceiver(of: "missingOnBase", in: ctx, owner: "Base", arguments: [.invariant(sema.types.intType)])
        try assertSuperReceiver(of: "missingOnInterface", in: ctx, owner: "InterfacesOnly")
    }

    @Test func bindsBareAndQualifiedSuperToTheEnumOwningTheEntry() throws {
        let ctx = try semaContext(from: """
        enum class Mode {
            ONLY {
                override fun value(): Int = super.value()
                override fun other(): Int = super<Mode>.other()
            };
            open fun value(): Int = 1
            open fun other(): Int = 2
        }
        """, includeStdlib: false)
        try assertSuperReceiver(of: "value", in: ctx, owner: "Mode")
        try assertSuperReceiver(of: "other", in: ctx, owner: "Mode")
    }

    @Test func reportsMissingClassAndNonDirectQualifier() throws {
        _ = try semaContext(from: """
        interface Root { fun test() = super.missing() }

        open class Ancestor { fun value(): Int = 1 }
        open class Parent : Ancestor()
        class Child : Parent() {
            fun test() = super<Ancestor>.value()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0052", containing: "Class has no superclass."),
            .error("KSWIFTK-SEMA-0054", containing: "No type 'Ancestor' found in direct supertypes"),
        ], includeStdlib: false)
    }

    @Test func rejectsTheEnumAsItsOwnQualifiedSuperOutsideAnEntry() throws {
        _ = try semaContext(from: """
        enum class Mode {
            ONLY;
            fun test() = super<Mode>.value()
            fun value(): Int = 1
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0054", containing: "No type 'Mode' found in direct supertypes"),
        ], includeStdlib: false)
    }

    private func assertSuperReceiver(
        of member: String,
        in ctx: CompilationContext,
        owner: String,
        arguments: [TypeArg] = []
    ) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let receivers = memberCallExprIDs(named: member, in: ast, interner: ctx.interner).compactMap { call -> ExprID? in
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call),
                  case .superRef = ast.arena.expr(receiver)
            else { return nil }
            return receiver
        }
        try #require(receivers.count == 1)
        let type = try #require(sema.bindings.exprType(for: receivers[0]))
        guard case let .classType(receiver) = sema.types.kind(of: type) else {
            Issue.record("Expected a nominal super receiver for \(member)")
            return
        }
        let symbol = try #require(sema.symbols.symbol(receiver.classSymbol))
        #expect(ctx.interner.resolve(symbol.name) == owner)
        #expect(receiver.args == arguments)
    }
}
#endif
