@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

    struct CrossFilePropertyInferenceTests {
        @Test
        func inferredBooleanPropertiesResolveInEitherFileOrder() throws {
            let use = """
            package sample
            fun readInferredTopLevel(): Boolean = inferredTopLevel
            fun readExplicitTopLevel(): Boolean = explicitTopLevel
            fun readInferredMember(holder: Holder): Boolean = holder.inferredMember
            fun readExplicitMember(holder: Holder): Boolean = holder.explicitMember
            fun readLazy(descriptor: Descriptor<String, Any>): Boolean = descriptor.defaultValueSet
            fun readExplicitReturn(holder: Holder): Boolean = holder.explicitReturn()
            fun readInferredReturnWithoutConstraint(holder: Holder) = holder.inferredReturn()
            """
            let declarations = """
            package sample
            val inferredTopLevel = true
            val explicitTopLevel: Boolean = true
            class Holder {
                val inferredMember = true
                val explicitMember: Boolean = true
                fun inferredReturn() = true
                fun explicitReturn(): Boolean = true
            }
            class ArgType<T : Any>
            class Descriptor<T : Any, TResult>(
                val type: ArgType<T>,
                val defaultValue: TResult? = null
            ) {
                val defaultValueSet by lazy {
                    defaultValue != null && (defaultValue is List<*> && defaultValue.isNotEmpty() || defaultValue !is List<*>)
                }
            }
            """

            for sources in [[use, declarations], [declarations, use]] {
                let (sema, interner) = try SemaFixture(
                    surface: "inferred Boolean properties across files",
                    includeStdlib: true
                ).make(sources: sources)

                try expectPropertyType(
                    ["sample", "inferredTopLevel"],
                    equals: sema.types.booleanType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "explicitTopLevel"],
                    equals: sema.types.booleanType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "Holder", "inferredMember"],
                    equals: sema.types.booleanType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "Holder", "explicitMember"],
                    equals: sema.types.booleanType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "Descriptor", "defaultValueSet"],
                    equals: sema.types.booleanType,
                    in: sema,
                    interner: interner
                )
                for functionName in ["inferredReturn", "explicitReturn"] {
                    let function = try #require(sema.symbols.lookup(
                        fqName: ["sample", "Holder", functionName].map(interner.intern)
                    ))
                    #expect(
                        sema.symbols.functionSignature(for: function)?.returnType == sema.types.booleanType
                    )
                }
            }
        }

        @Test
        func inferredPropertiesWithKnownCallsAndMemberReadsResolveInEitherFileOrder() throws {
            let use = """
            package sample
            fun readTopLevelCall(): Int = topLevelCallValue
            fun readDefaultWinner(): Int = defaultWinner
            fun readVarargWinner(): Int = varargWinner
            fun readMemberCall(holder: Holder): Int = holder.memberCallValue
            fun readMemberRead(holder: Holder): Int = holder.memberReadValue
            """
            let declarations = """
            package sample
            fun explicitInt(): Int = 7
            val topLevelCallValue = explicitInt()
            val defaultWinner = chooseDefault(1)
            val varargWinner = chooseVararg(1)
            fun chooseDefault(value: Int): Int = value
            fun chooseDefault(value: Int, extra: String = ""): String = extra
            fun chooseVararg(value: Int): Int = value
            fun chooseVararg(value: Int, vararg extras: String): String = ""
            class Holder {
                val payload: Payload = Payload(1)
                val memberReadValue = payload.number
                val memberCallValue = explicitInt()
            }
            class Payload(val number: Int)
            """

            for sources in [[use, declarations], [declarations, use]] {
                let (sema, interner) = try SemaFixture(
                    surface: "known-signature calls and member reads across files",
                    includeStdlib: false
                ).make(sources: sources)

                try expectPropertyType(
                    ["sample", "topLevelCallValue"],
                    equals: sema.types.intType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "defaultWinner"],
                    equals: sema.types.intType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "varargWinner"],
                    equals: sema.types.intType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "Holder", "memberCallValue"],
                    equals: sema.types.intType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "Holder", "memberReadValue"],
                    equals: sema.types.intType,
                    in: sema,
                    interner: interner
                )
            }
        }

        @Test
        func inferredIntegerStringAndDependentPropertiesResolveInEitherFileOrder() throws {
            let use = """
            package sample
            fun readTopLevelInt(): Int = dependentInt
            fun readTopLevelString(): String = dependentString
            fun readMemberInt(holder: Holder): Int = holder.dependentMemberInt
            fun readMemberString(holder: Holder): String = holder.dependentMemberString
            fun readLazyInt(holder: Holder): Int = holder.lazyMemberInt
            fun readLazyString(holder: Holder): String = holder.lazyMemberString
            """
            let declarations = """
            package sample
            val dependentInt = forwardInt + 2
            val forwardInt = 40
            val dependentString = forwardString + "!"
            val forwardString = "forward"
            class Holder {
                val forwardMemberInt = 40
                val forwardMemberString = "member"
                val dependentMemberInt = forwardMemberInt + 2
                val dependentMemberString = forwardMemberString + "!"
                val lazyMemberInt by lazy { forwardMemberInt + 2 }
                val lazyMemberString by lazy { forwardMemberString + "!" }
            }
            """

            for sources in [[use, declarations], [declarations, use]] {
                let (sema, interner) = try SemaFixture(
                    surface: "inferred Int and String properties across files",
                    includeStdlib: true
                ).make(sources: sources)

                for propertyName in ["forwardInt", "dependentInt"] {
                    try expectPropertyType(
                        ["sample", propertyName],
                        equals: sema.types.intType,
                        in: sema,
                        interner: interner
                    )
                }
                for propertyName in ["forwardString", "dependentString"] {
                    try expectPropertyType(
                        ["sample", propertyName],
                        equals: sema.types.stringType,
                        in: sema,
                        interner: interner
                    )
                }
                for propertyName in ["forwardMemberInt", "dependentMemberInt", "lazyMemberInt"] {
                    try expectPropertyType(
                        ["sample", "Holder", propertyName],
                        equals: sema.types.intType,
                        in: sema,
                        interner: interner
                    )
                }
                for propertyName in ["forwardMemberString", "dependentMemberString", "lazyMemberString"] {
                    try expectPropertyType(
                        ["sample", "Holder", propertyName],
                        equals: sema.types.stringType,
                        in: sema,
                        interner: interner
                    )
                }
            }
        }

        @Test
        func inferredPropertyCyclesKeepTheirTypeDiagnosticInEitherFileOrder() throws {
            let use = """
            package sample
            fun readCycle(): Int = cycleA
            """
            let declarations = """
            package sample
            val cycleA = cycleB
            val cycleB = cycleA
            """

            for sources in [[use, declarations], [declarations, use]] {
                let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: false)
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
            }
        }

        @Test
        func directConstructorPropertyStillPrechecksAgainstItsHeader() throws {
            let use = """
            package sample
            fun readToken(): Token = directToken
            """
            let declarations = """
            package sample
            val directToken = Token()
            class Token
            """

            for sources in [[use, declarations], [declarations, use]] {
                let (sema, interner) = try SemaFixture(
                    surface: "direct constructor property pre-inference",
                    includeStdlib: false
                ).make(sources: sources)
                let tokenSymbol = try #require(sema.symbols.lookup(
                    fqName: ["sample", "Token"].map(interner.intern)
                ))
                let tokenType = sema.types.make(.classType(ClassType(
                    classSymbol: tokenSymbol,
                    args: [],
                    nullability: .nonNull
                )))
                try expectPropertyType(
                    ["sample", "directToken"],
                    equals: tokenType,
                    in: sema,
                    interner: interner
                )
            }
        }

        @Test
        func genericConstructorBindsNothingFromCompanionMemberInEitherFileOrder() throws {
            let use = """
            package sample
            fun readBox() = box
            fun readExplicitBox() = explicitBox
            """
            let declarations = """
            package sample
            val earlyBox = Box(Node.EMPTY, 0)
            class Node<K, V>(val x: Int) {
                companion object { val EMPTY = Node<Nothing, Nothing>(0) }
            }
            class Box<K, V>(val node: Node<K, V>, val i: Int)
            val box = Box(Node.EMPTY, 0)
            val explicitBox = Box<Nothing, Nothing>(Node.EMPTY, 0)
            """

            for sources in [[use, declarations], [declarations, use]] {
                let (sema, interner) = try SemaFixture(
                    surface: "generic constructor binds Nothing from a companion member",
                    includeStdlib: false
                ).make(sources: sources)
                let nodeSymbol = try #require(sema.symbols.lookup(
                    fqName: ["sample", "Node"].map(interner.intern)
                ))
                let boxSymbol = try #require(sema.symbols.lookup(
                    fqName: ["sample", "Box"].map(interner.intern)
                ))
                let nodeType = sema.types.make(.classType(ClassType(
                    classSymbol: nodeSymbol,
                    args: [.invariant(sema.types.nothingType), .invariant(sema.types.nothingType)],
                    nullability: .nonNull
                )))
                let boxType = sema.types.make(.classType(ClassType(
                    classSymbol: boxSymbol,
                    args: [.invariant(sema.types.nothingType), .invariant(sema.types.nothingType)],
                    nullability: .nonNull
                )))
                try expectPropertyType(
                    ["sample", "Node", "Companion", "EMPTY"],
                    equals: nodeType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "earlyBox"],
                    equals: boxType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "box"],
                    equals: boxType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "explicitBox"],
                    equals: boxType,
                    in: sema,
                    interner: interner
                )
                for functionName in ["readBox", "readExplicitBox"] {
                    let function = try #require(sema.symbols.lookup(
                        fqName: ["sample", functionName].map(interner.intern)
                    ))
                    #expect(sema.symbols.functionSignature(for: function)?.returnType == boxType)
                }
            }
        }

        @Test
        func inferredPropertyWithLambdaArgumentInitializerResolvesInEitherFileOrder() throws {
            let use = """
            package sample
            object Holder {
                val built: DateTimeFormat<String> = Lib.buildDate {
                    date(inferredFormat)
                    date(lazyFormat)
                }
            }
            """
            let declarations = """
            package sample
            interface DateTimeFormat<T>
            class LocalDateFormat : DateTimeFormat<String>
            object Lib {
                fun buildDate(block: Builder.() -> Unit): DateTimeFormat<String> {
                    block(object : Builder {
                        override fun date(format: DateTimeFormat<String>) {}
                        override fun chars(value: String) {}
                    })
                    return LocalDateFormat()
                }
                interface Builder {
                    fun date(format: DateTimeFormat<String>)
                    fun chars(value: String)
                }
            }
            val inferredFormat = Lib.buildDate { chars("x") }
            val lazyFormat by lazy { Lib.buildDate { chars("y") } }
            """

            for sources in [[use, declarations], [declarations, use]] {
                let (sema, interner) = try SemaFixture(
                    surface: "inferred property with a lambda-argument initializer across files",
                    includeStdlib: true
                ).make(sources: sources)

                let formatSymbol = try #require(sema.symbols.lookup(
                    fqName: ["sample", "DateTimeFormat"].map(interner.intern)
                ))
                let formatType = sema.types.make(.classType(ClassType(
                    classSymbol: formatSymbol,
                    args: [.invariant(sema.types.stringType)],
                    nullability: .nonNull
                )))
                try expectPropertyType(
                    ["sample", "inferredFormat"],
                    equals: formatType,
                    in: sema,
                    interner: interner
                )
                try expectPropertyType(
                    ["sample", "lazyFormat"],
                    equals: formatType,
                    in: sema,
                    interner: interner
                )
            }
        }

        @Test
        func functionInitializedPropertyKeepsDeclarationOrder() throws {
            let source = """
            package sample
            fun newToken() = Token()
            val functionInitializedToken = newToken()
            fun readToken(): Token = functionInitializedToken
            class Token
            """
            let (sema, interner) = try SemaFixture(
                surface: "function-initialized property order",
                includeStdlib: false
            ).make(source: source)
            let tokenSymbol = try #require(sema.symbols.lookup(
                fqName: ["sample", "Token"].map(interner.intern)
            ))
            let tokenType = sema.types.make(.classType(ClassType(
                classSymbol: tokenSymbol,
                args: [],
                nullability: .nonNull
            )))

            try expectPropertyType(
                ["sample", "functionInitializedToken"],
                equals: tokenType,
                in: sema,
                interner: interner
            )
            let functionSymbol = try #require(sema.symbols.lookup(
                fqName: ["sample", "newToken"].map(interner.intern)
            ))
            #expect(sema.symbols.functionSignature(for: functionSymbol)?.returnType == tokenType)
        }

        private func expectPropertyType(
            _ fqName: [String],
            equals expectedType: TypeID,
            in sema: SemaModule,
            interner: StringInterner
        ) throws {
            let property = try #require(sema.symbols.lookup(
                fqName: fqName.map(interner.intern)
            ))
            #expect(sema.symbols.propertyType(for: property) == expectedType)
        }
    }

/// BUG-159: top-level signatures must resolve types declared in files that are
/// processed later, independently of the order in which inputs are given.
@Suite
struct CrossFileForwardReferenceSemaTests {
    @Test func topLevelFunctionSignatureResolvesTypeDeclaredInLaterFile() throws {
        let user = """
        fun useB(x: B?): Int = 0
        fun makeB(): B = B()
        fun B.ext(): Int = 0
        val prop: B? = null
        """
        let later = """
        class B
        """
        for sources in [[user, later], [later, user]] {
            let ctx = try semaContext(from: sources, includeStdlib: false)
            assertNoDiagnostic("KSWIFTK-SEMA-0025", in: ctx)
        }
    }

    @Test func classMemberSignatureResolvesTypeDeclaredInLaterFile() throws {
        let user = """
        class A {
            fun make(): Later = Later()
            val value: Later? = null
        }
        """
        let later = """
        class Later
        """
        let ctx = try semaContext(from: [user, later], includeStdlib: false)
        assertNoDiagnostic("KSWIFTK-SEMA-0025", in: ctx)
    }

    @Test func typeAliasResolvesTypeDeclaredInLaterFile() throws {
        let user = """
        typealias Alias = Later
        fun useAlias(x: Alias?): Int = 0
        """
        let later = """
        interface Later
        """
        let ctx = try semaContext(from: [user, later], includeStdlib: false)
        assertNoDiagnostic("KSWIFTK-SEMA-0025", in: ctx)
    }

    @Test func duplicateTopLevelClassAcrossFilesIsStillReported() throws {
        let ctx = try semaContext(from: ["class Dup", "class Dup"], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-SEMA") })
    }
}
