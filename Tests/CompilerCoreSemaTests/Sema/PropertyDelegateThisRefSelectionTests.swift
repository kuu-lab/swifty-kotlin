#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PropertyDelegateThisRefSelectionTests {
    @Test
    func accessorPlanCoversLocalExtensionOwnerAndTopLevelRoutes() {
        let ownerExpectations: [(
            LeanPropertyDelegateOwnerKind,
            LeanPropertyDelegateThisRefRoute,
            LeanPropertyDelegateThisRefRoute
        )] = [
            (.none, .nullableAny, .nullableAny),
            (.classOwner, .ownerTypeEmptyArgs, .implicitReceiver),
            (.interface, .ownerTypeEmptyArgs, .implicitReceiver),
            (.object, .ownerTypeEmptyArgs, .implicitReceiver),
            (.enumClass, .ownerTypeEmptyArgs, .implicitReceiver),
            (.other, .nullableAny, .nullableAny),
        ]
        for (ownerKind, expectedOwnerRoute, expectedImplicitRoute) in ownerExpectations {
            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .accessor,
                propertyIsLocal: true,
                hasExtensionReceiver: true,
                ownerKind: ownerKind,
                hasImplicitReceiver: true,
                receiverSubtypes: []
            ) == LeanPropertyDelegateThisRefPlan(route: .nullableAny, receiverIndex: nil))

            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .accessor,
                propertyIsLocal: false,
                hasExtensionReceiver: true,
                ownerKind: ownerKind,
                hasImplicitReceiver: false,
                receiverSubtypes: []
            ) == LeanPropertyDelegateThisRefPlan(route: .extensionReceiver, receiverIndex: nil))

            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .accessor,
                propertyIsLocal: false,
                hasExtensionReceiver: false,
                ownerKind: ownerKind,
                hasImplicitReceiver: false,
                receiverSubtypes: []
            ) == LeanPropertyDelegateThisRefPlan(route: expectedOwnerRoute, receiverIndex: nil))

            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .accessor,
                propertyIsLocal: false,
                hasExtensionReceiver: false,
                ownerKind: ownerKind,
                hasImplicitReceiver: true,
                receiverSubtypes: []
            ) == LeanPropertyDelegateThisRefPlan(route: expectedImplicitRoute, receiverIndex: nil))
        }
    }

    @Test
    func provideDelegatePlanSelectsFirstOrderedSubtypeOrGenericOwnerFallback() {
        for ownerKind in [LeanPropertyDelegateOwnerKind.classOwner, .interface, .object, .enumClass] {
            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .provideDelegate,
                propertyIsLocal: false,
                hasExtensionReceiver: false,
                ownerKind: ownerKind,
                hasImplicitReceiver: false,
                receiverSubtypes: [false, true, false, true]
            ) == LeanPropertyDelegateThisRefPlan(route: .dispatchReceiver, receiverIndex: 1))

            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .provideDelegate,
                propertyIsLocal: false,
                hasExtensionReceiver: false,
                ownerKind: ownerKind,
                hasImplicitReceiver: false,
                receiverSubtypes: [false, false]
            ) == LeanPropertyDelegateThisRefPlan(route: .ownerTypeTypeParameterArgs, receiverIndex: nil))

            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .provideDelegate,
                propertyIsLocal: true,
                hasExtensionReceiver: false,
                ownerKind: ownerKind,
                hasImplicitReceiver: false,
                receiverSubtypes: [true]
            ) == LeanPropertyDelegateThisRefPlan(route: .nullableAny, receiverIndex: nil))
        }
    }

    @Test
    func provideDelegateDispatchOwnerTakesPrecedenceOverExtensionReceiver() {
        for ownerKind in [LeanPropertyDelegateOwnerKind.classOwner, .interface, .object, .enumClass] {
            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .provideDelegate,
                propertyIsLocal: false,
                hasExtensionReceiver: true,
                ownerKind: ownerKind,
                hasImplicitReceiver: true,
                receiverSubtypes: []
            ) == LeanPropertyDelegateThisRefPlan(route: .ownerTypeTypeParameterArgs, receiverIndex: nil))

            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .provideDelegate,
                propertyIsLocal: false,
                hasExtensionReceiver: true,
                ownerKind: ownerKind,
                hasImplicitReceiver: true,
                receiverSubtypes: [true]
            ) == LeanPropertyDelegateThisRefPlan(route: .dispatchReceiver, receiverIndex: 0))
        }
    }

    @Test
    func provideDelegatePlanKeepsExtensionAndTopLevelAccessorShapeOutsideDispatchOwners() {
        for ownerKind in [LeanPropertyDelegateOwnerKind.none, .other] {
            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .provideDelegate,
                propertyIsLocal: false,
                hasExtensionReceiver: true,
                ownerKind: ownerKind,
                hasImplicitReceiver: true,
                receiverSubtypes: []
            ) == LeanPropertyDelegateThisRefPlan(route: .extensionReceiver, receiverIndex: nil))

            #expect(LeanParser.propertyDelegateThisRefPlan(
                operation: .provideDelegate,
                propertyIsLocal: false,
                hasExtensionReceiver: false,
                ownerKind: ownerKind,
                hasImplicitReceiver: true,
                receiverSubtypes: []
            ) == LeanPropertyDelegateThisRefPlan(route: .nullableAny, receiverIndex: nil))
        }
    }

    @Test
    func minimalNoStdlibDelegatedPropertyAcceptsMatchingThisRef() throws {
        let ctx = try semaContext(from: """
        class ActualDelegate {
            operator fun getValue(thisRef: Host, property: Any?): Int = 1
        }
        class Provider {
            operator fun provideDelegate(thisRef: Host, property: Any?): ActualDelegate = ActualDelegate()
        }
        class Host {
            val member: Int by Provider()
        }
        class TopDelegate {
            operator fun getValue(thisRef: Any?, property: Any?): Int = 2
        }
        val topLevel: Int by TopDelegate()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let member = try #require(sema.symbols.lookup(fqName: ["Host", "member"].map(ctx.interner.intern)))
        let topLevel = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("topLevel")]))
        #expect(sema.symbols.delegateProvideDelegateSymbol(for: member) != nil)
        #expect(sema.symbols.delegateGetValueSymbol(for: member) != nil)
        #expect(sema.symbols.delegateGetValueSymbol(for: topLevel) != nil)
    }

    @Test
    func minimalNoStdlibDelegatedPropertyRejectsIncompatibleThisRef() throws {
        _ = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: String, property: Any?): Int = 1
        }
        val topLevel: Int by Delegate()
        """, expecting: [.error("KSWIFTK-SEMA-0103", count: 1)], includeStdlib: false)
    }

    @Test
    func localDelegatedPropertyInsideClassKeepsNullableAnyThisRef() throws {
        _ = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: Host, property: Any?): Int = 1
        }
        class Host {
            fun use() {
                val local: Int by Delegate()
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0103", count: 1)], includeStdlib: false)
    }

    @Test
    func memberDelegatedPropertyAcceptsOwnerTypeAsThisRef() throws {
        let ctx = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: Host, property: Any?): Int = 1
        }
        class Host {
            val member: Int by Delegate()
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let host = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Host")]))
        let memberName = ctx.interner.intern("member")
        let property = try #require(sema.symbols.children(of: host).first {
            sema.symbols.symbol($0)?.name == memberName
        })
        #expect(sema.symbols.delegateGetValueSymbol(for: property) != nil)
    }

    @Test
    func memberDelegatedPropertyRejectsThisRefOutsideOwnerType() throws {
        _ = try semaContext(from: """
        class Other
        class Delegate {
            operator fun getValue(thisRef: Other, property: Any?): Int = 1
        }
        class Host {
            val member: Int by Delegate()
        }
        """, expecting: [.error("KSWIFTK-SEMA-0103", count: 1)], includeStdlib: false)
    }

    @Test
    func extensionDelegatedPropertyUsesExtensionReceiverAsThisRef() throws {
        let ctx = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: String, property: Any?): Int = 1
        }
        val String.extensionMember: Int by Delegate()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("extensionMember")]))
        #expect(sema.symbols.delegateGetValueSymbol(for: property) != nil)
    }
}
#endif
