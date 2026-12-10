#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MemberCallBindingLeanTests {
    @Test
    func findsMemberThroughDiamondOwnerGraph() throws {
        let context = try semaContext(from: """
            package memberbinding

            interface Common {
                fun visit(value: String): Int
            }

            interface Left : Common
            interface Right : Common
            abstract class Diamond : Left, Right
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let root = try #require(sema.symbols.lookupAll(
            fqName: ["memberbinding", "Diamond"].map(context.interner.intern)
        ).first)
        let receiverType = sema.types.make(.classType(ClassType(classSymbol: root)))
        let expected = try #require(sema.symbols.lookupAll(
            fqName: ["memberbinding", "Common", "visit"].map(context.interner.intern)
        ).first)

        let selected = LeanMemberCallBindingPlanner.select(
            rootOwner: root,
            nullableReceiver: false,
            nonNullReceiverType: receiverType,
            argumentTypes: [sema.types.stringType],
            calleeName: context.interner.intern("visit"),
            sema: sema,
            interner: context.interner,
            ownerTypeArguments: []
        )

        #expect(selected == expected)
    }

    @Test
    func includesMatchingExtensionOnlyForNullableReceiver() throws {
        let context = try semaContext(from: """
            package memberbinding

            class Box
            fun Box?.mark(): Int = 1
            val Box?.markValue: Int get() = 1
            fun use(box: Box?) {}
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let boxName = ["memberbinding", "Box"].map(context.interner.intern)
        let box = try #require(sema.symbols.lookupAll(fqName: boxName).first)
        let use = try #require(sema.symbols.lookupAll(
            fqName: [context.interner.intern("memberbinding"), context.interner.intern("use")]
        ).first)
        let nullableBox = try #require(sema.symbols.functionSignature(for: use)?.parameterTypes.first)
        let nonNullBox = sema.types.makeNonNullable(nullableBox)
        let boxType = try #require(resolveClassType(nonNullBox, sema: sema))
        let mark = try #require(sema.symbols.lookupAll(fqName: [
            context.interner.intern("memberbinding"), context.interner.intern("mark")
        ]).first)

        let nullableSelection = LeanMemberCallBindingPlanner.select(
            rootOwner: boxType.classSymbol,
            nullableReceiver: true,
            nonNullReceiverType: nonNullBox,
            argumentTypes: [],
            calleeName: context.interner.intern("mark"),
            sema: sema,
            interner: context.interner,
            ownerTypeArguments: boxType.args
        )
        let nonNullableSelection = LeanMemberCallBindingPlanner.select(
            rootOwner: box,
            nullableReceiver: false,
            nonNullReceiverType: nonNullBox,
            argumentTypes: [],
            calleeName: context.interner.intern("mark"),
            sema: sema,
            interner: context.interner,
            ownerTypeArguments: []
        )
        let markValueName = context.interner.intern("markValue")
        let markValueProperty = try #require(sema.symbols.lookupAll(fqName: [
            context.interner.intern("memberbinding"), markValueName
        ]).first {
            sema.symbols.symbol($0)?.kind == .property
        })
        let markValueGetter = try #require(
            sema.symbols.extensionPropertyGetterAccessor(for: markValueProperty)
        )
        let nullablePropertySelection = LeanMemberCallBindingPlanner.select(
            rootOwner: boxType.classSymbol,
            nullableReceiver: true,
            nonNullReceiverType: nonNullBox,
            argumentTypes: [],
            calleeName: markValueName,
            sema: sema,
            interner: context.interner,
            ownerTypeArguments: boxType.args
        )

        #expect(nullableSelection == mark)
        #expect(nonNullableSelection == nil)
        #expect(nullablePropertySelection == markValueGetter)
    }

    @Test
    func acceptsGenericNullableMapExtensionByNominalReceiver() throws {
        let context = try semaContext(from: """
            package memberbinding

            class Map<K, V>
            fun <K, V> Map<K, V>?.isNullOrEmpty(): Boolean = false
            fun use(map: Map<Int, Boolean>?) {}
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let use = try #require(sema.symbols.lookupAll(fqName: [
            context.interner.intern("memberbinding"), context.interner.intern("use")
        ]).first)
        let nullableMap = try #require(sema.symbols.functionSignature(for: use)?.parameterTypes.first)
        let nonNullMap = sema.types.makeNonNullable(nullableMap)
        let mapType = try #require(resolveClassType(nonNullMap, sema: sema))
        let selected = LeanMemberCallBindingPlanner.select(
            rootOwner: mapType.classSymbol,
            nullableReceiver: true,
            nonNullReceiverType: nonNullMap,
            argumentTypes: [],
            calleeName: context.interner.intern("isNullOrEmpty"),
            sema: sema,
            interner: context.interner,
            ownerTypeArguments: mapType.args
        )

        let recovered = try #require(selected)
        let signature = try #require(sema.symbols.functionSignature(for: recovered))
        let declaredReceiver = try #require(signature.receiverType)
        let declaredClass = try #require(resolveClassType(
            sema.types.makeNonNullable(declaredReceiver), sema: sema
        ))
        #expect(sema.symbols.symbol(recovered)?.kind == .function)
        #expect(declaredClass.classSymbol == mapType.classSymbol)
    }

}
#endif
