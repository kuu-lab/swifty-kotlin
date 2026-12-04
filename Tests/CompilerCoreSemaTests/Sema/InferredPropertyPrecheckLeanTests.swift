@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InferredPropertyPrecheckLeanTests {
    @Test
    func selectsTheSameProbesAsThePreviousGuards() {
        let location = SourceLocation(file: .invalid, offset: 0)
        let range = SourceRange(start: location, end: location)
        let name = InternedString(rawValue: 0)
        let type = TypeRefID(rawValue: 0)
        let expression = ExprID(rawValue: 0)
        let body = FunctionBody.expr(expression, range)
        let getters: [PropertyAccessorDecl?] = [
            nil,
            PropertyAccessorDecl(range: range, kind: .getter, body: .unit),
            PropertyAccessorDecl(range: range, kind: .getter, body: .block([], range)),
            PropertyAccessorDecl(range: range, kind: .getter, body: body),
            PropertyAccessorDecl(range: range, kind: .getter, returnType: type, body: body),
        ]
        let setters: [PropertyAccessorDecl?] = [
            nil,
            PropertyAccessorDecl(range: range, kind: .setter, body: .unit),
            PropertyAccessorDecl(range: range, kind: .setter, body: .block([], range)),
        ]

        for flags in 0..<(1 << 12) {
            for (getterIndex, getter) in getters.enumerated() {
                for (setterIndex, setter) in setters.enumerated() {
                    let resolvedReceiver = flags & 1 != 0
                    let lazyDelegate = flags & 2 != 0
                    let property = PropertyDecl(
                        range: range,
                        name: name,
                        modifiers: [],
                        typeParams: flags & 4 == 0 ? [] : [TypeParamDecl(name: name)],
                        type: flags & 8 == 0 ? nil : type,
                        isVar: flags & 16 != 0,
                        initializer: flags & 32 == 0 ? nil : expression,
                        getter: getter,
                        setter: setter,
                        delegateExpression: flags & 64 == 0 ? nil : expression,
                        delegateBody: flags & 128 == 0 ? .block([], range) : body,
                        delegateBodyParams: flags & 256 == 0 ? [] : [name],
                        receiverType: flags & 512 == 0 ? nil : type,
                        contextReceivers: flags & 1024 == 0 ? [] : [ContextReceiverDecl(type: type)],
                        explicitBackingField: flags & 2048 == 0 ? nil : ExplicitBackingField()
                    )
                    #expect(
                        LeanParser.inferredPropertyProbe(
                            property, hasResolvedReceiver: resolvedReceiver, isLazyDelegate: lazyDelegate
                        ) == previousProbe(property, resolvedReceiver: resolvedReceiver, lazyDelegate: lazyDelegate),
                        "flags=\(flags) getter=\(getterIndex) setter=\(setterIndex)"
                    )
                }
            }
        }
    }

    @Test(arguments: [true, false])
    func preservesInferredTypesAcrossFileOrders(consumerFirst: Bool) throws {
        let consumer = """
        package sample

        fun fromExtension(receiver: Receiver): Int = receiver.extensionValue
        fun fromGetter(): Int = getterValue
        fun fromInitializer(): Int = initializedValue
        fun fromDelegate(): Int = delegatedValue
        fun fromNull(): Nothing? = nullValue
        """
        let declarations = """
        package sample

        class Receiver(val number: Int)
        val Receiver.extensionValue get() = this.number
        val getterValue get() = 7
        var initializedValue = 11
            private set
        val delegatedValue by lazy { 13 }
        val nullValue = null

        interface Lazy<out T> {
            operator fun getValue(thisRef: Any?, property: Any?): T
        }
        class LazyImpl<T>(private val value: T) : Lazy<T> {
            override fun getValue(thisRef: Any?, property: Any?): T = value
        }
        fun <T> lazy(initializer: () -> T): Lazy<T> = LazyImpl(initializer())
        """
        let ctx = try semaContext(
            from: consumerFirst ? [consumer, declarations] : [declarations, consumer],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        for (name, expected) in [
            ("extensionValue", sema.types.intType),
            ("getterValue", sema.types.intType),
            ("initializedValue", sema.types.intType),
            ("delegatedValue", sema.types.intType),
            ("nullValue", sema.types.nullableNothingType),
        ] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["sample", name].map(ctx.interner.intern)))
            #expect(sema.symbols.propertyType(for: symbol) == expected, "\(name)")
        }
    }

    private func previousProbe(
        _ property: PropertyDecl,
        resolvedReceiver: Bool,
        lazyDelegate: Bool
    ) -> LeanParser.InferredPropertyProbe {
        guard property.type == nil, property.explicitBackingField == nil else { return .skip }

        if resolvedReceiver || property.getter != nil {
            guard (property.receiverType != nil) == resolvedReceiver,
                  !property.isVar, property.setter == nil, property.typeParams.isEmpty,
                  property.contextReceivers.isEmpty, property.initializer == nil, property.delegateExpression == nil,
                  let getter = property.getter, getter.returnType == nil, case .expr = getter.body
            else { return .skip }
            return resolvedReceiver ? .extensionGetter : .getter
        }

        guard property.setter == nil || property.setter?.body == .unit,
              property.receiverType == nil
        else { return .skip }

        if property.delegateExpression == nil, property.initializer != nil { return .initializer }

        guard !property.isVar, property.initializer == nil, property.delegateBodyParams.isEmpty,
              property.delegateExpression != nil, lazyDelegate, case .expr = property.delegateBody
        else { return .skip }
        return .lazyBody
    }
}
