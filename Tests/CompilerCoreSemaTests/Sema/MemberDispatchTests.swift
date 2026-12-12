@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MemberRuntimeDispatchTests {
    @Test func testRangeRuntimeDispatchUsesTypedReceiverKind() {
        let cases: [(MemberDispatchReceiverKind, String, Int, String?)] = [
            (.intRange, "random", 0, nil),
            (.intRange, "random", 1, nil),
            (.longRange, "random", 0, nil),
            (.longRange, "random", 1, nil),
            (.charRange, "random", 0, nil),
            (.charRange, "random", 1, nil),
            (.uintRange, "randomOrNull", 0, nil),
            (.ulongRange, "randomOrNull", 1, nil),
            (.charRange, "randomOrNull", 0, nil),
            (.longRange, "firstOrNull", 0, runtimeABIName(.longRangeFirstOrNull)),
            (.longRange, "firstOrNull", 2, runtimeABIName(.rangeFirstOrNullPredicate)),
            (.longRange, "lastOrNull", 0, runtimeABIName(.longRangeLastOrNull)),
            (.longRange, "lastOrNull", 2, runtimeABIName(.rangeLastOrNullPredicate)),
            (.charProgression, "toList", 0, runtimeABIName(.charRangeToList)),
            (.charProgression, "step", 1, runtimeABIName(.charRangeStep)),
            (.longProgression, "step", 0, runtimeABIName(.longRangeStep)),
            (.uintProgression, "step", 2, nil),
            (.ulongProgression, "contains", 1, nil),
            // step(n) as a dot call (arity 1) must resolve to the progression-
            // constructing runtime function, not the step-property getter
            // (KSWIFTK-RUNTIME-0001: (1L..10L).step(2L) used to alias the getter
            // and hand back a raw step value instead of a new range handle).
            (.intRange, "step", 1, runtimeABIName(.opStep)),
            (.longRange, "step", 1, runtimeABIName(.opStep)),
            (.longProgression, "step", 1, runtimeABIName(.opStep)),
            (.uintRange, "step", 1, nil),
            (.ulongRange, "step", 1, nil),
        ]

        for (receiverKind, memberName, arity, expectedLinkName) in cases {
            let key = MemberDispatchKey(receiverKind: receiverKind, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.rangeRuntimeLinkName(for: key) == expectedLinkName,
                "\(receiverKind.rawValue).\(memberName)/\(arity)"
            )
        }
    }

    @Test func testRangeRuntimeDispatchPreservesPredicateAndProgressionRouting() {
        let cases: [(MemberDispatchReceiverKind, String, Int, String?)] = [
            (.longRange, "first", 0, "__kk_range_first"),
            (.longRange, "first", 1, "__kk_range_first_predicate"),
            (.longRange, "last", Int.min, "__kk_range_last"),
            (.longRange, "lastOrNull", Int.min, runtimeABIName(.rangeLastOrNullPredicate)),
            (.charRange, "take", 1, "__kk_char_range_take"),
            (.charProgression, "take", 1, "__kk_range_take"),
            (.charProgression, "step", 0, runtimeABIName(.charRangeStep)),
            (.uintRange, "contains", 1, runtimeABIName(.rangeContains)),
            (.uintRange, "first", 1, nil),
            (.uintProgression, "first", 0, nil),
            (.uintProgression, "first", 1, "__kk_uint_range_first_predicate"),
            (.ulongRange, "first", 0, "__kk_range_first"),
            (.ulongRange, "first", 1, nil),
            (.ulongProgression, "first", 0, nil),
            (.ulongProgression, "first", 1, "__kk_ulong_range_first_predicate"),
            (.ulongProgression, "average", 0, nil),
            (.intRange, "lastOrNull", Int.max, nil),
            (.intRange, "first\0", 0, nil),
        ]

        for (receiverKind, memberName, arity, expectedLinkName) in cases {
            let key = MemberDispatchKey(receiverKind: receiverKind, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.rangeRuntimeLinkName(for: key) == expectedLinkName,
                "\(key)"
            )
        }
    }

    @Test func testUIntRangeHOFDispatchDefersToBundledSource() {
        let sourceBackedMembers: [(String, Int)] = [
            ("iterator", 0), ("step", 1),
            ("forEach", 1),
            ("reduce", 1), ("reduceIndexed", 1), ("fold", 2), ("foldIndexed", 2),
            ("find", 1), ("findLast", 1),
            ("first", 1), ("firstOrNull", 1), ("last", 1), ("lastOrNull", 1),
            ("any", 1), ("all", 1), ("none", 1),
            ("take", 1), ("drop", 1), ("chunked", 1), ("windowed", 1),
        ]
        for member in sourceBackedMembers {
            let key = MemberDispatchKey(receiverKind: .uintRange, memberName: member.0, arity: member.1)
            #expect(
                MemberRuntimeDispatch.rangeRuntimeLinkName(for: key) == nil,
                "UIntRange.\(member.0) should be source-backed after KSP-1529"
            )
        }

        let progressionMembers: [(String, Int)] = [
            ("iterator", 0), ("step", 1),
            ("take", 1), ("drop", 1), ("chunked", 1), ("windowed", 1),
        ]
        for member in progressionMembers {
            let key = MemberDispatchKey(receiverKind: .uintProgression, memberName: member.0, arity: member.1)
            #expect(
                MemberRuntimeDispatch.rangeRuntimeLinkName(for: key) == nil,
                "UIntProgression.\(member.0) should be source-backed after KSP-1529"
            )
        }

        let uintProgressionKey = MemberDispatchKey(receiverKind: .uintProgression, memberName: "reduce", arity: 1)
        #expect(MemberRuntimeDispatch.rangeRuntimeLinkName(for: uintProgressionKey) == runtimeABIName(.uintRangeReduce))

        // KSP-1523 retains the constant-time step property bridge (arity 0),
        // demoted to an internal `__kk_` link by KSP-709.
        let uintStepPropertyKey = MemberDispatchKey(receiverKind: .uintProgression, memberName: "step", arity: 0)
        #expect(MemberRuntimeDispatch.rangeRuntimeLinkName(for: uintStepPropertyKey) == runtimeABIName(.uintRangeStep))
    }

    @Test func testUIntRangeKSP1523MembersNeverResolveToDeletedRuntimeNames() {
        let members: [(String, Int)] = [
            ("contains", 1), ("isEmpty", 0), ("first", 0), ("last", 0),
            ("firstOrNull", 0), ("lastOrNull", 0), ("count", 0), ("sum", 0),
            ("average", 0), ("reversed", 0), ("sorted", 0), ("toList", 0),
            ("toUIntArray", 0),
        ]
        for member in members {
            let key = MemberDispatchKey(receiverKind: .uintRange, memberName: member.0, arity: member.1)
            let resolved = MemberRuntimeDispatch.rangeRuntimeLinkName(for: key)
            #expect(
                !hasRuntimeABIFamily(resolved, .uintRange),
                "UIntRange.\(member.0)/\(member.1) resolved to \(resolved ?? "nil"), a deleted Runtime symbol"
            )
        }
    }

    @Test func testULongRangeHOFDispatchDefersToBundledSource() {
        let sourceBackedMembers: [(String, Int)] = [
            ("map", 1), ("mapIndexed", 1), ("mapNotNull", 1),
            ("filter", 1), ("filterIndexed", 1), ("filterNot", 1),
            ("forEach", 1),
            ("reduce", 1), ("reduceIndexed", 1), ("fold", 2), ("foldIndexed", 2),
            ("find", 1), ("findLast", 1),
            ("first", 1), ("firstOrNull", 1), ("last", 1), ("lastOrNull", 1),
            ("any", 1), ("all", 1), ("none", 1),
            ("iterator", 0), ("step", 1),
            ("take", 1), ("drop", 1), ("chunked", 1), ("windowed", 1),
            ("contains", 1), ("isEmpty", 0), ("firstOrNull", 0), ("lastOrNull", 0),
            ("count", 0), ("sum", 0), ("reversed", 0), ("sorted", 0), ("toList", 0),
        ]
        for member in sourceBackedMembers {
            let key = MemberDispatchKey(receiverKind: .ulongRange, memberName: member.0, arity: member.1)
            #expect(
                MemberRuntimeDispatch.rangeRuntimeLinkName(for: key) == nil,
                "ULongRange.\(member.0) should be source-backed after KSP-1530"
            )
        }

        let progressionMembers: [(String, Int)] = [
            ("iterator", 0), ("step", 1),
            ("take", 1), ("drop", 1), ("chunked", 1), ("windowed", 1),
            ("map", 1), ("mapIndexed", 1), ("mapNotNull", 1),
            ("filter", 1), ("filterIndexed", 1), ("filterNot", 1),
        ]
        for member in progressionMembers {
            let key = MemberDispatchKey(receiverKind: .ulongProgression, memberName: member.0, arity: member.1)
            #expect(
                MemberRuntimeDispatch.rangeRuntimeLinkName(for: key) == nil,
                "ULongProgression.\(member.0) should be source-backed after KSP-1530"
            )
        }

        // reduce/fold/forEach/etc. on ULongProgression are outside KSP-1530's
        // scope and still share the (KSP-709-demoted) __kk_ulong_range_*
        // runtime prefix.
        let ulongProgressionKey = MemberDispatchKey(receiverKind: .ulongProgression, memberName: "reduce", arity: 1)
        #expect(isInternalCompilerDispatch(MemberRuntimeDispatch.rangeRuntimeLinkName(for: ulongProgressionKey), .ulongRangeReduce))

        let ulongProgressionForEachKey = MemberDispatchKey(receiverKind: .ulongProgression, memberName: "forEach", arity: 1)
        #expect(
            MemberRuntimeDispatch.rangeRuntimeLinkName(for: ulongProgressionForEachKey)
                == runtimeABIName(.ulongRangeForEach)
        )

        // KSP-1524 retains the constant-time step property bridge (arity 0),
        // demoted to an internal `__kk_` link by KSP-709.
        let ulongStepPropertyKey = MemberDispatchKey(receiverKind: .ulongProgression, memberName: "step", arity: 0)
        #expect(MemberRuntimeDispatch.rangeRuntimeLinkName(for: ulongStepPropertyKey) == runtimeABIName(.ulongRangeStep))
    }

    @Test func testULongRangeKSP1524MembersNeverResolveToDeletedRuntimeNames() {
        let members: [(String, Int)] = [
            ("contains", 1), ("isEmpty", 0), ("first", 0), ("last", 0),
            ("firstOrNull", 0), ("lastOrNull", 0), ("count", 0), ("sum", 0),
            ("average", 0), ("reversed", 0), ("sorted", 0), ("toList", 0),
        ]
        for member in members {
            let key = MemberDispatchKey(receiverKind: .ulongRange, memberName: member.0, arity: member.1)
            let resolved = MemberRuntimeDispatch.rangeRuntimeLinkName(for: key)
            #expect(
                !hasRuntimeABIFamily(resolved, .ulongRange),
                "ULongRange.\(member.0)/\(member.1) resolved to \(resolved ?? "nil"), a deleted Runtime symbol"
            )
        }
    }

    @Test func testCollectionRuntimeDispatchUsesStdlibSurfaceSpec() {
        let cases: [(MemberDispatchReceiverKind, String, Int, String)] = [
            (.iterable, "firstNotNullOf", 1, runtimeABIName(.iterableFirstNotNullOf)),
            (.list, "forEach", 1, runtimeABIName(.listForEach)),
            (.sequence, "firstOrNull", 0, runtimeABIName(.sequenceFirstOrNull)),
        ]

        for (receiverKind, memberName, arity, expectedLinkName) in cases {
            let key = MemberDispatchKey(receiverKind: receiverKind, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.collectionRuntimeLinkName(for: key) == expectedLinkName,
                "\(receiverKind.rawValue).\(memberName)/\(arity)"
            )
        }
    }

    @Test func testCollectionRuntimeDispatchIgnoresNonSurfaceMembers() {
        let cases: [(MemberDispatchReceiverKind, String, Int)] = [
            (.list, "size", 0),
            (.map, "getValue", 1),
            (.sequence, "toList", 0),
            (.intRange, "map", 1),
            // KSP-1344: Sequence firstNotNullOf family migrated to bundled Kotlin source.
            (.sequence, "firstNotNullOf", 1),
            (.sequence, "firstNotNullOfOrNull", 1),
        ]

        for (receiverKind, memberName, arity) in cases {
            let key = MemberDispatchKey(receiverKind: receiverKind, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.collectionRuntimeLinkName(for: key) == nil,
                "\(receiverKind.rawValue).\(memberName)/\(arity)"
            )
        }
    }

    @Test func testCollectionRuntimeDispatchDoesNotOverrideSourceBackedListTransformHOFMembers() {
        // KSP-421: List transform higher-order functions are now bundled Kotlin source.
        for (memberName, arity) in [
            ("map", 1),
            ("mapNotNull", 1),
            ("mapIndexed", 1),
            ("mapIndexedNotNull", 1),
            ("flatMap", 1),
            ("flatMapIndexed", 1),
            ("flatten", 0),
            ("mapTo", 2),
            ("mapNotNullTo", 2),
            ("mapIndexedTo", 2),
            ("mapIndexedNotNullTo", 2),
            ("flatMapTo", 2),
            ("flatMapIndexedTo", 2),
        ] {
            let key = MemberDispatchKey(receiverKind: .list, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.collectionRuntimeLinkName(for: key) == nil,
                "List.\(memberName)/\(arity) should be source-backed after KSP-421"
            )
        }
    }

    @Test func testCollectionRuntimeDispatchDoesNotOverrideSourceBackedMapHOFMembers() {
        // KSP-430: Map higher-order functions are now bundled Kotlin source.
        for (memberName, arity) in [
            ("forEach", 1),
            ("map", 1),
            ("mapNotNull", 1),
            ("flatMap", 1),
            ("filter", 1),
            ("filterNot", 1),
            ("filterKeys", 1),
            ("filterValues", 1),
            ("mapValues", 1),
            ("mapKeys", 1),
            ("mapTo", 2),
            ("mapNotNullTo", 2),
            ("mapValuesTo", 2),
            ("mapKeysTo", 2),
            ("any", 1),
            ("all", 1),
            ("none", 1),
            ("count", 1),
            ("maxByOrNull", 1),
            ("minByOrNull", 1),
            ("plus", 1),
            ("minus", 1),
        ] {
            let key = MemberDispatchKey(receiverKind: .map, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.collectionRuntimeLinkName(for: key) == nil,
                "Map.\(memberName)/\(arity) should be source-backed after KSP-430"
            )
        }
    }

    @Test func testStringRuntimeDispatchUsesFlatStringTable() {
        let cases: [(String, Int, String, Bool)] = [
            ("lowercase", 0, runtimeABIName(.stringLowercaseFlat), false),
            ("uppercase", 0, "kk_string_uppercase_flat", false),
            ("toDouble", 0, "__kk_string_toDouble_flat", true),
            ("toDoubleOrNull", 0, "__kk_string_toDoubleOrNull_flat", false),
            ("toFloatOrNull", 0, "__kk_string_toFloatOrNull_flat", false),
            ("toRegex", 0, "__kk_string_toRegex_flat", false),
            ("firstOrNull", 0, "__kk_string_firstOrNull_flat", false),
            ("lastOrNull", 0, "__kk_string_lastOrNull_flat", false),
            ("singleOrNull", 0, runtimeABIName(.stringSingleOrNullFlat), false),
            ("get", 1, "__kk_string_get_flat", false),
            ("compareTo", 1, "kk_string_compareTo_flat", false),
            ("matches", 1, "__kk_string_matches_regex_flat", false),
            ("encodeToByteArray", 1, "__kk_string_encodeToByteArray_charset_flat", false),
            ("toByteArray", 1, "__kk_string_toByteArray_charset_flat", false),
        ]

        for (memberName, arity, expectedLinkName, canThrow) in cases {
            let key = MemberDispatchKey(receiverKind: .string, memberName: memberName, arity: arity)
            let spec = MemberRuntimeDispatch.stringRuntimeCall(for: key)
            #expect(spec?.runtimeLinkName == expectedLinkName, "String.\(memberName)/\(arity)")
            #expect(spec?.canThrow == canThrow, "String.\(memberName)/\(arity) canThrow")
            #expect(spec?.argumentMode == .lowered, "String.\(memberName)/\(arity) argument mode")
            #expect(spec?.thrownResultMode == MemberRuntimeThrownResultMode.none, "String.\(memberName)/\(arity) thrown result")
        }
    }

    @Test func testStringRuntimeDispatchRejectsOtherReceiversAndArities() {
        for receiver in [MemberDispatchReceiverKind.charSequence, .list] {
            let key = MemberDispatchKey(receiverKind: receiver, memberName: "toDouble", arity: 0)
            #expect(MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil)
        }
        for arity in [Int.min, -1, 1, 2, Int.max] {
            let key = MemberDispatchKey(receiverKind: .string, memberName: "toDouble", arity: arity)
            #expect(MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil)
        }
        let key = MemberDispatchKey(receiverKind: .string, memberName: "toDoublé", arity: 0)
        #expect(MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil)
    }

    @Test func testStringRuntimeDispatchDoesNotOverrideSourceBackedMembers() {
        for memberName in ["ifBlank", "ifEmpty"] {
            let key = MemberDispatchKey(receiverKind: .string, memberName: memberName, arity: 1)
            #expect(MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil)
        }
        // KSP-404: prefix/suffix members are bundled Kotlin source.
        let ksp404Cases: [(String, Int)] = [
            ("startsWith", 1),
            ("endsWith", 1),
            ("removePrefix", 1),
            ("removeSuffix", 1),
            ("removeSurrounding", 1),
            ("removeSurrounding", 2),
        ]
        for (memberName, arity) in ksp404Cases {
            let key = MemberDispatchKey(receiverKind: .string, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil,
                "String.\(memberName)/\(arity) should be source-backed after KSP-404"
            )
        }
        // KSP-405: take/drop members are bundled Kotlin source.
        let ksp405Cases: [(String, Int)] = [
            ("take", 1),
            ("takeLast", 1),
            ("drop", 1),
            ("dropLast", 1),
            ("takeWhile", 1),
            ("takeLastWhile", 1),
            ("dropWhile", 1),
        ]
        for (memberName, arity) in ksp405Cases {
            let key = MemberDispatchKey(receiverKind: .string, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil,
                "String.\(memberName)/\(arity) should be source-backed after KSP-405"
            )
        }
        // KSP-410: filter/count/any/all/none/filterNot/find/findLast/onEach/
        // partition/sumBy/sumByDouble/filterIndexed/onEachIndexed/reduce
        // family/fold family are bundled Kotlin source. map/mapIndexed are
        // excluded (BUG-176 keeps them Swift-backed).
        let ksp410Cases: [(String, Int)] = [
            ("filter", 1),
            ("filterNot", 1),
            ("any", 1),
            ("all", 1),
            ("none", 1),
            ("count", 1),
            ("find", 1),
            ("findLast", 1),
            ("onEach", 1),
            ("partition", 1),
            ("sumBy", 1),
            ("sumByDouble", 1),
            ("filterIndexed", 1),
            ("onEachIndexed", 1),
            ("reduce", 1),
            ("reduceOrNull", 1),
            ("reduceIndexed", 1),
            ("reduceIndexedOrNull", 1),
            ("reduceRight", 1),
            ("reduceRightOrNull", 1),
            ("reduceRightIndexed", 1),
            ("reduceRightIndexedOrNull", 1),
            ("fold", 2),
            ("foldIndexed", 2),
            ("foldRight", 2),
            ("foldRightIndexed", 2),
        ]
        for (memberName, arity) in ksp410Cases {
            let key = MemberDispatchKey(receiverKind: .string, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil,
                "String.\(memberName)/\(arity) should be source-backed after KSP-410"
            )
        }
        // KSP-414: integer and boolean string parsing members are bundled Kotlin source.
        let ksp414Cases: [(String, Int)] = [
            ("toInt", 0), ("toInt", 1),
            ("toLong", 0),
            ("toShort", 0),
            ("toByte", 0), ("toByte", 1),
            ("toIntOrNull", 0), ("toIntOrNull", 1),
            ("toLongOrNull", 0),
            ("toShortOrNull", 0),
            ("toByteOrNull", 0),
            ("toUByteOrNull", 0), ("toUByteOrNull", 1),
            ("toUShortOrNull", 0), ("toUShortOrNull", 1),
            ("toUIntOrNull", 0), ("toUIntOrNull", 1),
            ("toULongOrNull", 0), ("toULongOrNull", 1),
            ("toBoolean", 0), ("toBooleanStrict", 0), ("toBooleanStrictOrNull", 0),
        ]
        for (memberName, arity) in ksp414Cases {
            let key = MemberDispatchKey(receiverKind: .string, memberName: memberName, arity: arity)
            #expect(
                MemberRuntimeDispatch.stringRuntimeCall(for: key) == nil,
                "String.\(memberName)/\(arity) should be source-backed after KSP-414"
            )
        }
    }
}

@Suite
struct MemberExtensionMutationTests {
    @Test
    func tokenHandlerResolvesReceiverMutationAndCalls() throws {
        let ctx = try kirContext(from: """
        class B { var seconds: Int = 0 }
        class P {
            fun B.handleToken(chunk: String) { seconds = chunk.toInt() }
            fun go(b: B) = b.handleToken("5")
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let handler = try findKIRFunction(named: "handleToken", in: module, interner: ctx.interner)
        #expect(handler.params.count == 3)
        let caller = try findKIRFunction(named: "go", in: module, interner: ctx.interner)
        #expect(caller.body.contains { instruction in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
            return symbol == handler.symbol && arguments.count == 3
        })
    }

    @Test(arguments: ["val seconds: Int = 0", "private var seconds: Int = 0"], ["=", "+="])
    func receiverMutationRejectsImmutableOrPrivateProperties(property: String, operation: String) throws {
        let source = """
        class B { \(property) }
        class P {
            fun B.handleToken() { seconds \(operation) 5 }
            fun go(b: B) = b.handleToken()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            let code = property.hasPrefix("val") ? "KSWIFTK-SEMA-0014" : "KSWIFTK-SEMA-0040"
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == code })
        }
    }

    @Test
    func privateReceiverMutationIsAllowedInsideItsOwner() throws {
        let source = """
        class B {
            private var seconds: Int = 0
            fun B.update() {
                seconds = 5
                seconds += 2
            }
            fun go(b: B) = b.update()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runToKIR(ctx)
            #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        }
    }

    @Test
    func memberExtensionRequiresDispatchReceiverInScope() throws {
        let source = """
        class B { var seconds: Int = 0 }
        class P {
            fun B.handleToken() { seconds = 5 }
        }
        fun outside(b: B) = b.handleToken()
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}
