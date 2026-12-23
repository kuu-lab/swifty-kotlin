import Foundation

package enum KnownCompilerAnnotation: CaseIterable {
    case deprecated
    case deprecatedSinceKotlin
    case replaceWith
    case metadata
    case requiresOptIn
    case repeatable
    case target
    case experimentalStdlibApi
    case experimentalVersionOverloading
    case jvmStatic
    case jvmName
    case jvmField
    case jvmOverloads
    case throws_
    case rootThrows
    case suppress
    case dslMarker
    case parameterName
    case publishedApi
    case wasExperimental
    case sinceKotlin
    case introducedAt
    case optIn
    case subclassOptInRequired
    case consistentCopyVisibility
    case exposedCopyVisibility
    case optionalExpectation
    case builderInference
    case experimentalTypeInference
    case overloadResolutionByLambdaReturnType
    case contextFunctionTypeParams
    case unsafeVariance
    case ksSymbolName
    case nativeThreadLocal
    case inlineOnly
    case retention
    case mustBeDocumented
    case jvmInline
    case jvmSynchronized
    case jvmRecord
    case jvmSynthetic
    case jvmRepeatable
    case lowPriorityInOverloadResolution
    case implicitIntegerCoercion
    case onlyInputTypes
    case nonStableParameterNames
    case jsExport
    case inherited
    case serializationTransient
    case serializationSerialName

    var simpleName: String {
        String(qualifiedName[qualifiedName.index(after: qualifiedName.lastIndex(of: ".")!)...])
    }

    var qualifiedName: String {
        switch self {
        case .deprecated:
            "kotlin.Deprecated"
        case .deprecatedSinceKotlin:
            "kotlin.DeprecatedSinceKotlin"
        case .replaceWith:
            "kotlin.ReplaceWith"
        case .metadata:
            "kotlin.Metadata"
        case .requiresOptIn:
            "kotlin.RequiresOptIn"
        case .repeatable:
            "kotlin.annotation.Repeatable"
        case .target:
            "kotlin.annotation.Target"
        case .experimentalStdlibApi:
            "kotlin.ExperimentalStdlibApi"
        case .experimentalVersionOverloading:
            "kotlin.ExperimentalVersionOverloading"
        case .jvmStatic:
            "kotlin.jvm.JvmStatic"
        case .jvmName:
            "kotlin.jvm.JvmName"
        case .jvmField:
            "kotlin.jvm.JvmField"
        case .jvmOverloads:
            "kotlin.jvm.JvmOverloads"
        case .throws_:
            "kotlin.jvm.Throws"
        case .rootThrows:
            "kotlin.Throws"
        case .suppress:
            "kotlin.Suppress"
        case .dslMarker:
            "kotlin.DslMarker"
        case .parameterName:
            "kotlin.ParameterName"
        case .publishedApi:
            "kotlin.PublishedApi"
        case .wasExperimental:
            "kotlin.WasExperimental"
        case .sinceKotlin:
            "kotlin.SinceKotlin"
        case .introducedAt:
            "kotlin.IntroducedAt"
        case .optIn:
            "kotlin.OptIn"
        case .subclassOptInRequired:
            "kotlin.SubclassOptInRequired"
        case .consistentCopyVisibility:
            "kotlin.ConsistentCopyVisibility"
        case .exposedCopyVisibility:
            "kotlin.ExposedCopyVisibility"
        case .optionalExpectation:
            "kotlin.OptionalExpectation"
        case .builderInference:
            "kotlin.BuilderInference"
        case .experimentalTypeInference:
            "kotlin.experimental.ExperimentalTypeInference"
        case .overloadResolutionByLambdaReturnType:
            "kotlin.OverloadResolutionByLambdaReturnType"
        case .contextFunctionTypeParams:
            "kotlin.ContextFunctionTypeParams"
        case .unsafeVariance:
            "kotlin.UnsafeVariance"
        case .ksSymbolName:
            "kotlin.internal.KsSymbolName"
        case .nativeThreadLocal:
            "kotlin.native.concurrent.ThreadLocal"
        case .inlineOnly:
            "kotlin.internal.InlineOnly"
        case .retention:
            "kotlin.annotation.Retention"
        case .mustBeDocumented:
            "kotlin.annotation.MustBeDocumented"
        case .jvmInline:
            "kotlin.jvm.JvmInline"
        case .jvmSynchronized:
            "kotlin.jvm.Synchronized"
        case .jvmRecord:
            "kotlin.jvm.JvmRecord"
        case .jvmSynthetic:
            "kotlin.jvm.JvmSynthetic"
        case .jvmRepeatable:
            "kotlin.jvm.JvmRepeatable"
        case .lowPriorityInOverloadResolution:
            "kotlin.internal.LowPriorityInOverloadResolution"
        case .implicitIntegerCoercion:
            "kotlin.internal.ImplicitIntegerCoercion"
        case .onlyInputTypes:
            "kotlin.internal.OnlyInputTypes"
        case .nonStableParameterNames:
            "kotlin.internal.NonStableParameterNames"
        case .jsExport:
            "kotlin.js.JsExport"
        case .inherited:
            "java.lang.annotation.Inherited"
        case .serializationTransient:
            "kotlinx.serialization.Transient"
        case .serializationSerialName:
            "kotlinx.serialization.SerialName"
        }
    }

    /// The unresolved-annotation fallback stays frozen to the names the compiler
    /// already recognised by name; cases added for `annotationFQName` lookups do
    /// not widen it implicitly.
    private var isKnownBuiltInFallback: Bool {
        switch self {
        case .retention, .mustBeDocumented, .jvmInline, .jvmSynchronized, .jvmRecord, .jvmSynthetic, .jvmRepeatable,
             .lowPriorityInOverloadResolution, .implicitIntegerCoercion, .onlyInputTypes,
             .nonStableParameterNames, .jsExport, .inherited, .serializationTransient, .serializationSerialName:
            false
        default:
            true
        }
    }

    package func matches(_ rawName: String) -> Bool {
        rawName == simpleName || rawName == qualifiedName
    }

    package static func isKnownBuiltInAnnotation(_ rawName: String) -> Bool {
        allCases.contains { $0.isKnownBuiltInFallback && $0.matches(rawName) }
    }
}

enum OptInMarkerClassParser {
    static let classReferenceRegex = try! NSRegularExpression(
        pattern: #"([A-Za-z_][A-Za-z0-9_\.]*)\s*::\s*class"#
    )
}

enum KnownCollectionKind {
    case list
    case set
    case map
    case collection
    case array
    case sequence
}

package struct KnownCompilerNames {

    let byte: InternedString
    let int: InternedString
    let string: InternedString

    let map: InternedString
    let mutableMap: InternedString
    let list: InternedString
    let mutableList: InternedString
    let set: InternedString
    let mutableSet: InternedString
    let hashSet: InternedString
    let linkedHashSet: InternedString
    let collection: InternedString
    let mutableCollection: InternedString
    let array: InternedString
    let intArray: InternedString
    let longArray: InternedString
    let shortArray: InternedString
    let byteArray: InternedString
    let ubyteArray: InternedString
    let ushortArray: InternedString
    let ulongArray: InternedString
    let doubleArray: InternedString
    let floatArray: InternedString
    let booleanArray: InternedString
    let charArray: InternedString
    let uintArray: InternedString

    let intRange: InternedString
    let longRange: InternedString
    let charRange: InternedString
    let uintRange: InternedString
    let ulongRange: InternedString
    let intProgression: InternedString
    let longProgression: InternedString
    let charProgression: InternedString
    let uintProgression: InternedString
    let ulongProgression: InternedString

    let regex: InternedString
    let findAll: InternedString
    let pattern: InternedString
    let groupValues: InternedString
    let component1: InternedString
    let component2: InternedString
    let next: InternedString
    let toRegex: InternedString
    let lines: InternedString
    let lineSequence: InternedString
    let trim: InternedString
    let trimStart: InternedString
    let trimEnd: InternedString
    let ifBlank: InternedString
    let ifEmpty: InternedString
    let matches: InternedString
    let split: InternedString
    let replaceFirst: InternedString
    let appendText: InternedString
    let sequence: InternedString
    let continuation: InternedString
    let suspendCoroutine: InternedString
    let resume: InternedString
    let resumeWith: InternedString
    let resumeWithException: InternedString
    let channel: InternedString
    let job: InternedString
    let deferred: InternedString
    let charsets: InternedString
    let throwable: InternedString
    let cancellationException: InternedString

    let null: InternedString
    let field: InternedString
    let thisName: InternedString
    package let main: InternedString
    let run: InternedString
    let withContext: InternedString
    let withTimeout: InternedString
    let withTimeoutOrNull: InternedString
    let suspendCoroutineUninterceptedOrReturn: InternedString
    let flow: InternedString
    let sample: InternedString
    let combine: InternedString
    let merge: InternedString
    let buffer: InternedString
    let debounce: InternedString
    let flowOn: InternedString
    let conflate: InternedString
    let collectLatest: InternedString
    let transform: InternedString
    let flatMapConcat: InternedString
    let flatMapMerge: InternedString
    let flatMapLatest: InternedString
    let emit: InternedString
    let emptyListFn: InternedString
    let listOf: InternedString
    let listOfNotNull: InternedString
    let arrayListOf: InternedString
    let emptySet: InternedString
    let setOf: InternedString
    let setOfNotNull: InternedString
    let mutableSetOf: InternedString
    let hashSetOf: InternedString
    let linkedSetOf: InternedString
    let emptyMap: InternedString
    let mapOf: InternedString
    let mutableMapOf: InternedString
    let hashMapOf: InternedString
    let linkedMapOf: InternedString
    let arrayList: InternedString
    let hashMap: InternedString
    let emptyArray: InternedString
    let className: InternedString
    let isInitialized: InternedString
    let propertiesName: InternedString
    let js: InternedString
    let javaClass: InternedString
    let objectInstance: InternedString
    let sealedSubclasses: InternedString
    let constructors: InternedString
    let isInstance: InternedString
    let findAssociatedObjectName: InternedString
    let size: InternedString
    let isEmpty: InternedString
    let getValue: InternedString
    let getOrDefault: InternedString
    let getOrElse: InternedString
    let getOrPut: InternedString
    let containsValue: InternedString
    let keyLabel: InternedString
    let defaultValueLabel: InternedString
    let fromLabel: InternedString
    let keysLabel: InternedString
    let pairLabel: InternedString
    let pairsLabel: InternedString
    let putAll: InternedString
    let runBlocking: InternedString
    let launch: InternedString
    let async: InternedString
    let produce: InternedString
    let coroutineScope: InternedString
    let supervisorScope: InternedString

    let contextOf: InternedString
    let sequenceFn: InternedString
    let compareBy: InternedString
    let compareByDescending: InternedString
    let compareValuesBy: InternedString
    let delay: InternedString
    let atomicIntArray: InternedString
    let atomicLongArray: InternedString
    let collections: InternedString
    let enumValues: InternedString
    let enumValueOf: InternedString
    let enumEntries: InternedString
    let enumEntriesIntrinsic: InternedString
    let enumIntrinsicFQNames: Set<[InternedString]>

    let get: InternedString
    let sbSet: InternedString
    let toString: InternedString
    let clear: InternedString
    let replace: InternedString

    let add: InternedString
    let addAll: InternedString
    let asIterable: InternedString
    let asReversed: InternedString
    let asSequence: InternedString
    let average: InternedString
    let binarySearch: InternedString
    let binarySearchBy: InternedString
    let chunked: InternedString
    let coerceAtLeast: InternedString
    let coerceAtMost: InternedString
    let coerceIn: InternedString
    let collect: InternedString
    let compareTo: InternedString
    let contains: InternedString
    let containsAll: InternedString
    let containsKey: InternedString
    let count: InternedString
    let distinct: InternedString
    let distinctBy: InternedString
    let filterKeys: InternedString
    let filterValues: InternedString
    let flatMap: InternedString
    let associateBy: InternedString
    let associateWith: InternedString
    let associate: InternedString
    let mapValues: InternedString
    let mapKeys: InternedString
    let takeWhile: InternedString
    let takeLastWhile: InternedString
    let dropWhile: InternedString
    let dropLastWhile: InternedString
    let onEach: InternedString
    let drop: InternedString
    let eachCount: InternedString
    let elementAt: InternedString
    let elementAtOrElse: InternedString
    let elementAtOrNull: InternedString
    let filter: InternedString
    let filterIndexed: InternedString
    let filterIsInstanceTo: InternedString
    let filterNotNull: InternedString
    let filterNotNullTo: InternedString
    let find: InternedString
    let first: InternedString
    let firstNotNullOf: InternedString
    let firstNotNullOfOrNull: InternedString
    let firstOrNull: InternedString
    let flatMapIndexed: InternedString
    let fold: InternedString
    let foldIndexed: InternedString
    let foldRight: InternedString
    let foldRightIndexed: InternedString
    let associateByTo: InternedString
    let associateWithTo: InternedString
    let groupByTo: InternedString
    let sortedArrayWith: InternedString
    let sortWith: InternedString
    let forEach: InternedString
    let format: InternedString
    let getOrNull: InternedString
    let indexOf: InternedString
    let indexOfFirst: InternedString
    let indexOfLast: InternedString
    let isNullOrEmpty: InternedString
    let iterator: InternedString
    let joinToString: InternedString
    let last: InternedString
    let lastIndexOf: InternedString
    let lastIndex: InternedString
    let indices: InternedString
    let code: InternedString
    let category: InternedString
    let directionality: InternedString
    let lastOrNull: InternedString
    let maxBy: InternedString
    let maxByOrNull: InternedString
    let maxOf: InternedString
    let maxOfOrNull: InternedString
    let maxOfWith: InternedString
    let maxOfWithOrNull: InternedString
    let maxOrNull: InternedString
    let maxWith: InternedString
    let maxWithOrNull: InternedString
    let min: InternedString
    let minBy: InternedString
    let minByOrNull: InternedString
    let minOf: InternedString
    let minOfOrNull: InternedString
    let minOfWith: InternedString
    let minOfWithOrNull: InternedString
    let minOrNull: InternedString
    let minWith: InternedString
    let minWithOrNull: InternedString
    let minus: InternedString
    let minusElement: InternedString
    let plus: InternedString
    let times: InternedString
    let div: InternedString
    let rem: InternedString
    let and: InternedString
    let or: InternedString
    let xor: InternedString
    let shl: InternedString
    let shr: InternedString
    let ushr: InternedString
    let toInt: InternedString
    let toUInt: InternedString
    let toLong: InternedString
    let toULong: InternedString
    let toFloat: InternedString
    let toDouble: InternedString
    let toByte: InternedString
    let toShort: InternedString
    let toUByte: InternedString
    let toUShort: InternedString
    let toChar: InternedString
    let downTo: InternedString
    let rangeTo: InternedString
    let rangeUntil: InternedString
    let unaryPlus: InternedString
    let unaryMinus: InternedString
    let reduce: InternedString
    let reduceIndexed: InternedString
    let reduceIndexedOrNull: InternedString
    let reduceOrNull: InternedString
    let reduceRight: InternedString
    let reduceRightIndexed: InternedString
    let reduceRightIndexedOrNull: InternedString
    let reduceRightOrNull: InternedString
    let reduceTo: InternedString
    let remove: InternedString
    let removeAll: InternedString
    let requireNoNulls: InternedString
    let retainAll: InternedString
    let indexLabel: InternedString
    let removeFirst: InternedString
    let removeLast: InternedString
    let removeFirstOrNull: InternedString
    let removeLastOrNull: InternedString
    let reverse: InternedString
    let shuffle: InternedString
    let reversed: InternedString
    let runningFold: InternedString
    let runningFoldIndexed: InternedString
    let runningReduce: InternedString
    let runningReduceIndexed: InternedString
    let scan: InternedString
    let scanIndexed: InternedString
    let shuffled: InternedString
    let single: InternedString
    let singleOrNull: InternedString
    let slice: InternedString
    let sort: InternedString
    let sortBy: InternedString
    let sortByDescending: InternedString
    let sorted: InternedString
    let sortedBy: InternedString
    let sortedByDescending: InternedString
    let sortedDescending: InternedString
    let sortedWith: InternedString
    let step: InternedString
    let subList: InternedString
    let sum: InternedString
    let sumBy: InternedString
    let sumByDouble: InternedString
    let sumOf: InternedString
    let take: InternedString
    let toBooleanArray: InternedString
    let toByteArray: InternedString
    let toCharArray: InternedString
    let toCollection: InternedString
    let toDoubleArray: InternedString
    let toFloatArray: InternedString
    let toIntArray: InternedString
    let toList: InternedString
    let toLongArray: InternedString
    let toMutableList: InternedString
    let toShortArray: InternedString
    let toTypedArray: InternedString
    let toUByteArray: InternedString
    let toUIntArray: InternedString
    let toULongArray: InternedString
    let toUShortArray: InternedString
    let trimMargin: InternedString
    let typeOf: InternedString
    let unzip: InternedString
    let windowed: InternedString
    let withDefault: InternedString
    let withIndex: InternedString
    let zip: InternedString
    let zipWithNext: InternedString
    let filterTo: InternedString
    let filterNotTo: InternedString
    let filterIndexedTo: InternedString
    let mapTo: InternedString
    let flatMapTo: InternedString
    let mapNotNullTo: InternedString
    let mapIndexedTo: InternedString
    let mapIndexedNotNullTo: InternedString
    let flatMapIndexedTo: InternedString
    let associateTo: InternedString
    let mapKeysTo: InternedString
    let mapValuesTo: InternedString
    let onEachIndexed: InternedString
    let pair: InternedString
    let iterable: InternedString
    let comparator: InternedString
    let then: InternedString
    let thenDescending: InternedString
    let thenBy: InternedString
    let thenByDescending: InternedString
    let thenComparator: InternedString
    let kProperty0: InternedString
    let kMutableProperty0: InternedString
    let kProperty1: InternedString
    let kMutableProperty1: InternedString
    let javaInteger: InternedString
    let number: InternedString
    let sequenceScope: InternedString
    let closedRange: InternedString
    let closedFloatingPointRange: InternedString
    package let kotlin: InternedString
    let sequences: InternedString
    let initName: InternedString
    let invoke: InternedString
    let yield: InternedString
    let yieldAll: InternedString
    let comparisons: InternedString
    let catchName: InternedString
    let retryWhen: InternedString
    let mapMember: InternedString
    let retry: InternedString
    let cancel: InternedString
    let join: InternedString
    let awaitName: InternedString

    let start: InternedString
    let end: InternedString
    let endInclusive: InternedString
    let endExclusive: InternedString
    let random: InternedString
    let randomOrNull: InternedString
    let findLast: InternedString
    let anyMember: InternedString
    let allMember: InternedString
    let noneMember: InternedString
    let mapIndexed: InternedString
    let mapNotNull: InternedString
    let filterNot: InternedString
    let concatToString: InternedString
    let copyOf: InternedString
    let copyOfRange: InternedString
    let copyInto: InternedString
    let fill: InternedString
    let call: InternedString
    let name: InternedString
    let returnType: InternedString
    let isSuspend: InternedString
    let parameters: InternedString

    let receive: InternedString
    let callBy: InternedString
    let send: InternedString
    let returns: InternedString
    let returnsNotNull: InternedString
    let contract: InternedString
    let callsInPlace: InternedString
    let implies: InternedString
    let substring: InternedString
    let subSequence: InternedString
    let readValue: InternedString
    let alloc: InternedString
    let not: InternedString
    let equals: InternedString
    let hashCode: InternedString
    let mod: InternedString
    let floorDiv: InternedString
    let companion: InternedString
    let sizeBits: InternedString
    let sizeBytes: InternedString
    let minValue: InternedString
    let maxValue: InternedString
    let positiveInfinity: InternedString
    let negativeInfinity: InternedString
    let nan: InternedString
    let inv: InternedString
    let mutableListOf: InternedString
    let asFlow: InternedString
    let value: InternedString
    let openEndRange: InternedString
    let linkedHashMap: InternedString
    let invocationKind: InternedString
    let letKeyword: InternedString
    let annotationArrayLiteralMarker: InternedString
    let failure: InternedString
    let io: InternedString
    let file: InternedString
    let java: InternedString
    let initMember: InternedString
    let underscore: InternedString
    let bufferedReader: InternedString

    let kotlinCollectionsPackage: [InternedString]
    let kotlinSequencesPackage: [InternedString]
    let kotlinRangesPackage: [InternedString]
    let kotlinTextPackage: [InternedString]
    let kotlinTimePackage: [InternedString]
    let kotlinMathPackage: [InternedString]
    let kotlinReflectPackage: [InternedString]
    let kotlinReflectFullPackage: [InternedString]
    package let kotlinArrayFQName: [InternedString]
    let kotlinComparatorFQName: [InternedString]
    let kotlinIntArrayFQName: [InternedString]
    let kotlinLongArrayFQName: [InternedString]
    let kotlinShortArrayFQName: [InternedString]
    let kotlinByteArrayFQName: [InternedString]
    let kotlinUByteArrayFQName: [InternedString]
    let kotlinUShortArrayFQName: [InternedString]
    let kotlinUIntArrayFQName: [InternedString]
    let kotlinULongArrayFQName: [InternedString]
    let kotlinDoubleArrayFQName: [InternedString]
    let kotlinFloatArrayFQName: [InternedString]
    let kotlinBooleanArrayFQName: [InternedString]
    let kotlinCharArrayFQName: [InternedString]
    let kotlinCollectionsMutableIterableFQName: [InternedString]
    let kotlinCollectionsIndexedValueFQName: [InternedString]
    let kotlinCollectionsIteratorFQName: [InternedString]
    let kotlinCollectionsMutableIteratorFQName: [InternedString]
    let kotlinCollectionsMapEntryFQName: [InternedString]
    let kotlinRangesCharRangeFQName: [InternedString]
    let kotlinRangesClosedFloatingPointRangeFQName: [InternedString]
    let kotlinTimeInstantFQName: [InternedString]
    let kotlinAnyFQName: [InternedString]
    let kotlinUnitFQName: [InternedString]
    let kotlinNumberFQName: [InternedString]
    package let kotlinThrowableFQName: [InternedString]
    let kotlinCharSequenceFQName: [InternedString]
    package let kotlinEnumValuesFQName: [InternedString]
    let kotlinIsArrayOfFQName: [InternedString]
    let kotlinAssertFQName: [InternedString]
    let kotlinContextOfFQName: [InternedString]
    let kotlinToFQName: [InternedString]
    let kotlinContextFQName: [InternedString]
    let kotlinTextPlusFQName: [InternedString]
    package let kotlinTextCharsetFQName: [InternedString]
    let kotlinTextCharsetsFQName: [InternedString]
    let kotlinTextCodeFQName: [InternedString]
    package let kotlinCollectionsSizeGetFQName: [InternedString]
    package let kotlinLengthGetFQName: [InternedString]
    let kotlinTextRegexCompanionFQName: [InternedString]
    let kotlinTextRegexOptionFQName: [InternedString]
    let kotlinTextCharDirectionalityFQName: [InternedString]
    let kotlinTextMatchResultFQName: [InternedString]
    let kotlinCollectionsListIteratorFQName: [InternedString]
    let kotlinCollectionsFillFQName: [InternedString]
    package let kotlinCoroutinesContinuationInterceptorFQName: [InternedString]
    let kotlinCoroutinesContinuationInterceptorKeyFQName: [InternedString]
    let kotlinCoroutinesCoroutineContextElementFQName: [InternedString]
    let kotlinCoroutinesEmptyCoroutineContextFQName: [InternedString]
    let kotlinCoroutinesIntrinsicsCoroutineSuspendedFQName: [InternedString]
    package let kotlinxCoroutinesCoroutineDispatcherFQName: [InternedString]
    let kotlinxCoroutinesBroadcastChannelFQName: [InternedString]
    let kotlinxCoroutinesFlowPackageFQName: [InternedString]
    let kotlinNativeConcurrentWorkerFQName: [InternedString]
    let kotlinRangesOpenEndRangeFQName: [InternedString]
    let kotlinRangesClosedRangeFQName: [InternedString]
    let kotlinRangesULongRangeFQName: [InternedString]
    let kotlinRangesULongProgressionFQName: [InternedString]
    let kotlinSequencesSequenceScopeFQName: [InternedString]
    let kotlinSequencesBuilderIteratorFQName: [InternedString]
    let kotlinPropertiesDelegatesFQName: [InternedString]
    let kotlinTimeDurationFQName: [InternedString]
    let kotlinTimeDurationUnitFQName: [InternedString]
    let kotlinTimeAbstractDoubleTimeSourceFQName: [InternedString]
    let kotlinTimeAbstractLongTimeSourceFQName: [InternedString]
    let kotlinJsJsFileNameFQName: [InternedString]
    let kotlinJsExperimentalJsFileNameFQName: [InternedString]
    let kotlinJsJsStaticFQName: [InternedString]
    let kotlinJsJsExportFQName: [InternedString]
    let kotlinJvmJvmRecordFQName: [InternedString]
    let kotlinSuppressFQName: [InternedString]
    let kotlinOptInFQName: [InternedString]
    let javaUtilCollectionsPackageFQName: [InternedString]
    let javaUtilCollectionsNewSetFromMapFQName: [InternedString]
    let javaUtilCollectionsCheckedListFQName: [InternedString]
    let javaLangSystemCompanionArraycopyFQName: [InternedString]
    let javaLangThreadLocalFQName: [InternedString]
    let javaLangMathFQName: [InternedString]
    let kotlinReflectKClassFQName: [InternedString]
    let kotlinReflectKDeclarationContainerFQName: [InternedString]

    let collectionMembers: Set<InternedString>
    let listOnlyMembers: Set<InternedString>
    let collectionSpecificMembers: Set<InternedString>
    let mutableListOnlyMembers: Set<InternedString>
    let mutableCollectionMembers: Set<InternedString>
    let mapOnlyMembers: Set<InternedString>
    /// Names that resolve on a `Map` (or `MutableMap`) receiver. Map is not
    /// an Iterable in Kotlin, so Iterable/Collection-only members must not be
    /// admitted for a Map receiver.
    let mapMembers: Set<InternedString>
    let collectionReturningMembers: Set<InternedString>
    let intReturningMembers: Set<InternedString>
    let boolReturningMembers: Set<InternedString>
    let destinationCollectionReturningMembers: Set<InternedString>
    let listPreservingMembers: Set<InternedString>
    let boolOneParamMembers: Set<InternedString>
    let oneParamMembers: Set<InternedString>
    let bundledRangeSourceMemberNames: Set<InternedString>
    let progressionFirstLastMemberNames: Set<InternedString>
    let instantValueSemanticsMemberNames: Set<InternedString>
    let collectionHOFNames: Set<InternedString>
    let flowHOFNames: Set<InternedString>
    let mapCollectionHOFNames: Set<InternedString>
    let mapFilterFamilyHOFNames: Set<InternedString>
    let mutableListOnlyCollectionHOFNames: Set<InternedString>
    let sequenceExcludedCollectionHOFNames: Set<InternedString>
    let iterableMaxFamilyNames: Set<InternedString>
    let destinationCollectionHOFs: Set<InternedString>
    let sourceBackedListFilterNames: Set<InternedString>
    let iterableSourceHOFNames: Set<InternedString>
    let primitiveArraySourceMemberNames: Set<InternedString>
    let arraySourceBackedNames: Set<InternedString>
    let jvmSourceCollectionCalls: Set<InternedString>
    let sourceBackedCollectionMemberNames: Set<InternedString>
    let sourceBackedTrailingLambdaMemberNames: Set<InternedString>
    let coroutineBuilderNames: Set<InternedString>
    let knownJvmPropertyNames: Set<InternedString>
    let inheritedOperatorNames: Set<InternedString>
    let coroutineHandleBoolProperties: Set<InternedString>

    let builtinFlowMemberNames: Set<InternedString>
    let flowChainMemberNames: Set<InternedString>
    let resultMemberNames: Set<InternedString>
    let use: InternedString
    let usePinned: InternedString
    let useContents: InternedString
    let onSuccess: InternedString
    let onFailure: InternedString
    let recover: InternedString
    let forEachBlock: InternedString
    let forEachLine: InternedString
    let useLines: InternedString
    let arrayFallbackMemberNames: Set<InternedString>
    let workerExtensionMemberNames: Set<InternedString>
    let rangeTypeNames: Set<InternedString>
    let stdlibCollectionFactoryNames: Set<InternedString>
    /// The subset of `stdlibCollectionFactoryNames` that produce
    /// `Array`/primitive-array literals rather than `List`/`Set`/`Map`/
    /// `Sequence` ones. Excluded from `markCollectionExpr` call sites: an
    /// `Array` receiver's runtime representation (RuntimeArrayBox) is not
    /// interchangeable with the List/Sequence-shaped box that collection
    /// member-call fallback resolution assumes.
    let arrayFactoryFunctionNames: Set<InternedString>

    let kotlinRegexFQName: [InternedString]
    let kotlinSequenceFQName: [InternedString]
    let kotlinContinuationFQName: [InternedString]
    let kotlinSuspendCoroutineFQName: [InternedString]
    let kotlinCollectionsArrayListFQName: [InternedString]
    package let kotlinCollectionsListFQName: [InternedString]
    let kotlinCollectionsMutableListFQName: [InternedString]
    let kotlinCollectionsSetFQName: [InternedString]
    package let kotlinCollectionsMutableSetFQName: [InternedString]
    let kotlinCollectionsHashSetFQName: [InternedString]
    let kotlinCollectionsLinkedHashSetFQName: [InternedString]
    let kotlinCollectionsMapFQName: [InternedString]
    package let kotlinCollectionsMutableMapFQName: [InternedString]
    let kotlinCollectionsHashMapFQName: [InternedString]
    let kotlinCollectionsLinkedHashMapFQName: [InternedString]
    let kotlinCollectionsCollectionFQName: [InternedString]
    let kotlinCollectionsMutableCollectionFQName: [InternedString]
    let kotlinCollectionsIterableFQName: [InternedString]
    let javaUtilSortedSetFQName: [InternedString]
    let javaUtilNavigableSetFQName: [InternedString]
    let javaUtilTreeSetFQName: [InternedString]
    let javaUtilSortedMapFQName: [InternedString]
    let javaUtilNavigableMapFQName: [InternedString]
    let javaUtilTreeMapFQName: [InternedString]
    let kotlinEnumsEnumEntriesFQName: [InternedString]
    let kotlinCoroutinesCoroutineContextFQName: [InternedString]
    let kotlinCoroutinesFQName: [InternedString]
    let kotlinCoroutinesIntrinsicsFQName: [InternedString]
    let kotlinxCoroutinesJobFQName: [InternedString]
    let kotlinxCoroutinesDeferredFQName: [InternedString]
    let kotlinxCoroutinesChannelFQName: [InternedString]
    let kotlinxCoroutinesProduceFQName: [InternedString]
    let kotlinxCoroutinesRunBlockingFQName: [InternedString]
    let kotlinxCoroutinesLaunchFQName: [InternedString]
    let kotlinxCoroutinesAsyncFQName: [InternedString]
    let kotlinRangesPackageFQName: [InternedString]
    package let kotlinResultFQName: [InternedString]
    let sourceBackedArrayCopyFQNames: Set<[InternedString]>
    let atomicScalarFactoryFQNames: Set<[InternedString]>
    let atomicMigrationReceiverFQNames: Set<[InternedString]>
    let mutableMapLikeFQNames: Set<[InternedString]>
    let mutableSetLikeFQNames: Set<[InternedString]>
    let reusableSyntheticSourceBackedFQNames: Set<[InternedString]>

    package init(interner: StringInterner) {
        self = interner.cachedCompilerNames {
            Self(uncachedInterner: interner)
        }
    }

    private init(uncachedInterner interner: StringInterner) {
        byte = interner.intern("Byte")
        int = interner.intern("Int")
        string = interner.intern("String")

        map = interner.intern("Map")
        mutableMap = interner.intern("MutableMap")
        list = interner.intern("List")
        mutableList = interner.intern("MutableList")
        set = interner.intern("Set")
        mutableSet = interner.intern("MutableSet")
        hashSet = interner.intern("HashSet")
        linkedHashSet = interner.intern("LinkedHashSet")
        collection = interner.intern("Collection")
        mutableCollection = interner.intern("MutableCollection")
        array = interner.intern("Array")
        intArray = interner.intern("IntArray")
        longArray = interner.intern("LongArray")
        shortArray = interner.intern("ShortArray")
        byteArray = interner.intern("ByteArray")
        ubyteArray = interner.intern("UByteArray")
        ushortArray = interner.intern("UShortArray")
        ulongArray = interner.intern("ULongArray")
        doubleArray = interner.intern("DoubleArray")
        floatArray = interner.intern("FloatArray")
        booleanArray = interner.intern("BooleanArray")
        charArray = interner.intern("CharArray")
        uintArray = interner.intern("UIntArray")

        intRange = interner.intern("IntRange")
        longRange = interner.intern("LongRange")
        charRange = interner.intern("CharRange")
        uintRange = interner.intern("UIntRange")
        ulongRange = interner.intern("ULongRange")
        intProgression = interner.intern("IntProgression")
        longProgression = interner.intern("LongProgression")
        charProgression = interner.intern("CharProgression")
        uintProgression = interner.intern("UIntProgression")
        ulongProgression = interner.intern("ULongProgression")

        regex = interner.intern("Regex")
        sequence = interner.intern("Sequence")
        continuation = interner.intern("Continuation")
        suspendCoroutine = interner.intern("suspendCoroutine")
        resume = interner.intern("resume")
        resumeWith = interner.intern("resumeWith")
        resumeWithException = interner.intern("resumeWithException")
        channel = interner.intern("Channel")
        job = interner.intern("Job")
        deferred = interner.intern("Deferred")
        charsets = interner.intern("Charsets")
        throwable = interner.intern("Throwable")
        cancellationException = interner.intern("CancellationException")

        null = interner.intern("null")
        field = interner.intern("field")
        thisName = interner.intern("this")
        main = interner.intern("main")
        run = interner.intern("run")
        withContext = interner.intern("withContext")
        withTimeout = interner.intern("withTimeout")
        withTimeoutOrNull = interner.intern("withTimeoutOrNull")
        suspendCoroutineUninterceptedOrReturn = interner.intern("suspendCoroutineUninterceptedOrReturn")
        flow = interner.intern("flow")
        emit = interner.intern("emit")
        emptyListFn = interner.intern("emptyList")
        className = interner.intern("class")
        isInitialized = interner.intern("isInitialized")
        propertiesName = interner.intern("properties")
        findAssociatedObjectName = interner.intern("findAssociatedObject")
        size = interner.intern("size")
        isEmpty = interner.intern("isEmpty")
        getValue = interner.intern("getValue")
        getOrDefault = interner.intern("getOrDefault")
        getOrElse = interner.intern("getOrElse")
        getOrPut = interner.intern("getOrPut")
        putAll = interner.intern("putAll")
        runBlocking = interner.intern("runBlocking")
        launch = interner.intern("launch")
        async = interner.intern("async")
        produce = interner.intern("produce")
        coroutineScope = interner.intern("coroutineScope")
        supervisorScope = interner.intern("supervisorScope")

        contextOf = interner.intern("contextOf")
        sequenceFn = interner.intern("sequence")
        compareBy = interner.intern("compareBy")
        compareByDescending = interner.intern("compareByDescending")
        compareValuesBy = interner.intern("compareValuesBy")
        delay = interner.intern("delay")
        atomicIntArray = interner.intern("AtomicIntArray")
        atomicLongArray = interner.intern("AtomicLongArray")
        collections = interner.intern("collections")
        enumValues = interner.intern("enumValues")
        enumValueOf = interner.intern("enumValueOf")
        enumEntries = interner.intern("enumEntries")
        enumEntriesIntrinsic = interner.intern("enumEntriesIntrinsic")

        get = interner.intern("get")
        sbSet = interner.intern("set")
        toString = interner.intern("toString")
        clear = interner.intern("clear")
        replace = interner.intern("replace")

        let kotlin = interner.intern("kotlin")
        let kotlinCoroutines = interner.intern("coroutines")
        let kotlinText = interner.intern("text")
        let kotlinCollections = interner.intern("collections")
        let kotlinSequences = interner.intern("sequences")
        let kotlinx = interner.intern("kotlinx")
        let coroutines = interner.intern("coroutines")
        let channels = interner.intern("channels")
        let coroutinesIntrinsics = interner.intern("intrinsics")

        kotlinRegexFQName = [kotlin, kotlinText, regex]
        kotlinSequenceFQName = [kotlin, kotlinSequences, sequence]
        kotlinContinuationFQName = [kotlin, kotlinCoroutines, continuation]
        kotlinSuspendCoroutineFQName = [kotlin, kotlinCoroutines, suspendCoroutine]
        kotlinCollectionsArrayListFQName = [kotlin, collections, interner.intern("ArrayList")]
        sizeBits = interner.intern("SIZE_BITS")
        sizeBytes = interner.intern("SIZE_BYTES")
        minValue = interner.intern("MIN_VALUE")
        maxValue = interner.intern("MAX_VALUE")
        positiveInfinity = interner.intern("POSITIVE_INFINITY")
        negativeInfinity = interner.intern("NEGATIVE_INFINITY")
        nan = interner.intern("NaN")
        kotlinCollectionsListFQName = [kotlin, collections, list]
        kotlinCollectionsMutableListFQName = [kotlin, collections, mutableList]
        kotlinCollectionsSetFQName = [kotlin, collections, set]
        kotlinCollectionsMutableSetFQName = [kotlin, collections, mutableSet]
        kotlinCollectionsHashSetFQName = [kotlin, collections, hashSet]
        kotlinCollectionsLinkedHashSetFQName = [kotlin, collections, linkedHashSet]
        kotlinCollectionsMapFQName = [kotlin, collections, map]
        kotlinCollectionsMutableMapFQName = [kotlin, collections, mutableMap]
        kotlinCollectionsHashMapFQName = [kotlin, collections, interner.intern("HashMap")]
        kotlinCollectionsLinkedHashMapFQName = [kotlin, collections, interner.intern("LinkedHashMap")]
        kotlinCollectionsCollectionFQName = [kotlin, collections, collection]
        kotlinCollectionsMutableCollectionFQName = [kotlin, collections, mutableCollection]
        kotlinCollectionsIterableFQName = [kotlin, collections, interner.intern("Iterable")]
        kotlinCoroutinesCoroutineContextFQName = [kotlin, kotlinCoroutines, interner.intern("CoroutineContext")]
        sourceBackedArrayCopyFQNames = [
            [kotlin, collections, interner.intern("copyOf")],
            [kotlin, collections, interner.intern("copyOfRange")],
        ]
        kotlinEnumsEnumEntriesFQName = [kotlin, interner.intern("enums"), interner.intern("EnumEntries")]
        kotlinxCoroutinesJobFQName = [kotlinx, coroutines, job]
        kotlinxCoroutinesDeferredFQName = [kotlinx, coroutines, deferred]
        kotlinxCoroutinesChannelFQName = [kotlinx, coroutines, channels, channel]
        kotlinxCoroutinesProduceFQName = [kotlinx, coroutines, channels, produce]
        kotlinxCoroutinesRunBlockingFQName = [kotlinx, coroutines, runBlocking]
        kotlinxCoroutinesLaunchFQName = [kotlinx, coroutines, launch]
        kotlinxCoroutinesAsyncFQName = [kotlinx, coroutines, async]
        kotlinRangesPackageFQName = [kotlin, interner.intern("ranges")]
        kotlinCoroutinesFQName = [kotlin, coroutines]
        kotlinCoroutinesIntrinsicsFQName = [kotlin, coroutines, coroutinesIntrinsics]

        let resultName = interner.intern("Result")
        kotlinResultFQName = [kotlin, resultName]

        let kotlinConcurrent = interner.intern("concurrent")
        let kotlinConcurrentAtomics = interner.intern("atomics")
        let atomicIntName = interner.intern("AtomicInt")
        let atomicLongName = interner.intern("AtomicLong")
        let atomicBooleanName = interner.intern("AtomicBoolean")
        let atomicReferenceName = interner.intern("AtomicReference")
        let atomicIntArrayName = interner.intern("AtomicIntArray")
        let atomicLongArrayName = interner.intern("AtomicLongArray")
        let atomicArrayName = interner.intern("AtomicArray")
        let javaAtomicIntegerName = interner.intern("AtomicInteger")
        let java = interner.intern("java")
        let util = interner.intern("util")
        javaUtilSortedSetFQName = [java, util, interner.intern("SortedSet")]
        javaUtilNavigableSetFQName = [java, util, interner.intern("NavigableSet")]
        javaUtilTreeSetFQName = [java, util, interner.intern("TreeSet")]
        javaUtilSortedMapFQName = [java, util, interner.intern("SortedMap")]
        javaUtilNavigableMapFQName = [java, util, interner.intern("NavigableMap")]
        javaUtilTreeMapFQName = [java, util, interner.intern("TreeMap")]
        let javaConcurrent = interner.intern("concurrent")
        let javaAtomic = interner.intern("atomic")
        atomicScalarFactoryFQNames = [
            [kotlin, kotlinConcurrent, atomicIntName],
            [kotlin, kotlinConcurrent, atomicLongName],
            [kotlin, kotlinConcurrent, atomicBooleanName],
            [kotlin, kotlinConcurrent, atomicReferenceName],
            [kotlin, kotlinConcurrent, atomicIntArrayName],
            [kotlin, kotlinConcurrent, atomicLongArrayName],
            [kotlin, kotlinConcurrent, atomicArrayName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicIntName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicLongName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicBooleanName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicReferenceName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicIntArrayName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicLongArrayName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicArrayName],
            [java, util, javaConcurrent, javaAtomic, javaAtomicIntegerName],
            [java, util, javaConcurrent, javaAtomic, atomicLongName],
            [java, util, javaConcurrent, javaAtomic, atomicBooleanName],
            [java, util, javaConcurrent, javaAtomic, atomicReferenceName],
            [java, util, javaConcurrent, javaAtomic, interner.intern("AtomicIntegerArray")],
            [java, util, javaConcurrent, javaAtomic, interner.intern("AtomicLongArray")],
            [java, util, javaConcurrent, javaAtomic, interner.intern("AtomicReferenceArray")],
        ]

        // The importless-migration policy excludes AtomicArray and includes
        // AtomicNativePtr, unlike the allocation/factory classifier.
        atomicMigrationReceiverFQNames = atomicScalarFactoryFQNames.subtracting([
            [kotlin, kotlinConcurrent, atomicArrayName],
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, atomicArrayName],
        ]).union([
            [kotlin, kotlinConcurrent, kotlinConcurrentAtomics, interner.intern("AtomicNativePtr")],
        ])

        // KUU-556: LinkedHashMap is a real HashMap subclass (its own symbol),
        // not a MutableMap typealias resolving straight through to MutableMap.
        // KUU-1361: the sorted java.util types are MutableMap/MutableSet
        // subtypes backed by a sorted RuntimeMapBox/RuntimeSetBox; calls
        // through any static receiver type must reach the __kk bridges.
        mutableMapLikeFQNames = [
            kotlinCollectionsMutableMapFQName,
            kotlinCollectionsHashMapFQName,
            kotlinCollectionsLinkedHashMapFQName,
            javaUtilSortedMapFQName,
            javaUtilNavigableMapFQName,
            javaUtilTreeMapFQName,
        ]
        mutableSetLikeFQNames = [
            kotlinCollectionsMutableSetFQName,
            kotlinCollectionsHashSetFQName,
            kotlinCollectionsLinkedHashSetFQName,
            javaUtilSortedSetFQName,
            javaUtilNavigableSetFQName,
            javaUtilTreeSetFQName,
        ]


        add = interner.intern("add")
        addAll = interner.intern("addAll")
        asIterable = interner.intern("asIterable")
        asReversed = interner.intern("asReversed")
        asSequence = interner.intern("asSequence")
        average = interner.intern("average")
        binarySearch = interner.intern("binarySearch")
        binarySearchBy = interner.intern("binarySearchBy")
        chunked = interner.intern("chunked")
        coerceAtLeast = interner.intern("coerceAtLeast")
        coerceAtMost = interner.intern("coerceAtMost")
        coerceIn = interner.intern("coerceIn")
        collect = interner.intern("collect")
        compareTo = interner.intern("compareTo")
        contains = interner.intern("contains")
        containsAll = interner.intern("containsAll")
        containsKey = interner.intern("containsKey")
        count = interner.intern("count")
        distinct = interner.intern("distinct")
        distinctBy = interner.intern("distinctBy")
        drop = interner.intern("drop")
        eachCount = interner.intern("eachCount")
        elementAt = interner.intern("elementAt")
        elementAtOrElse = interner.intern("elementAtOrElse")
        elementAtOrNull = interner.intern("elementAtOrNull")
        filter = interner.intern("filter")
        filterIndexed = interner.intern("filterIndexed")
        filterIsInstanceTo = interner.intern("filterIsInstanceTo")
        filterNotNull = interner.intern("filterNotNull")
        filterNotNullTo = interner.intern("filterNotNullTo")
        find = interner.intern("find")
        first = interner.intern("first")
        firstNotNullOf = interner.intern("firstNotNullOf")
        firstNotNullOfOrNull = interner.intern("firstNotNullOfOrNull")
        firstOrNull = interner.intern("firstOrNull")
        flatMapIndexed = interner.intern("flatMapIndexed")
        fold = interner.intern("fold")
        foldIndexed = interner.intern("foldIndexed")
        foldRight = interner.intern("foldRight")
        foldRightIndexed = interner.intern("foldRightIndexed")
        forEach = interner.intern("forEach")
        format = interner.intern("format")
        getOrNull = interner.intern("getOrNull")
        indexOf = interner.intern("indexOf")
        indexOfFirst = interner.intern("indexOfFirst")
        indexOfLast = interner.intern("indexOfLast")
        isNullOrEmpty = interner.intern("isNullOrEmpty")
        iterator = interner.intern("iterator")
        joinToString = interner.intern("joinToString")
        last = interner.intern("last")
        lastIndexOf = interner.intern("lastIndexOf")
        lastOrNull = interner.intern("lastOrNull")
        maxBy = interner.intern("maxBy")
        maxByOrNull = interner.intern("maxByOrNull")
        maxOf = interner.intern("maxOf")
        maxOfOrNull = interner.intern("maxOfOrNull")
        maxOfWith = interner.intern("maxOfWith")
        maxOfWithOrNull = interner.intern("maxOfWithOrNull")
        maxOrNull = interner.intern("maxOrNull")
        maxWith = interner.intern("maxWith")
        maxWithOrNull = interner.intern("maxWithOrNull")
        min = interner.intern("min")
        minBy = interner.intern("minBy")
        minByOrNull = interner.intern("minByOrNull")
        minOf = interner.intern("minOf")
        minOfOrNull = interner.intern("minOfOrNull")
        minOfWith = interner.intern("minOfWith")
        minOfWithOrNull = interner.intern("minOfWithOrNull")
        minOrNull = interner.intern("minOrNull")
        minWith = interner.intern("minWith")
        minWithOrNull = interner.intern("minWithOrNull")
        minus = interner.intern("minus")
        minusElement = interner.intern("minusElement")
        plus = interner.intern("plus")
        reduce = interner.intern("reduce")
        reduceIndexed = interner.intern("reduceIndexed")
        reduceIndexedOrNull = interner.intern("reduceIndexedOrNull")
        reduceOrNull = interner.intern("reduceOrNull")
        reduceRight = interner.intern("reduceRight")
        reduceRightIndexed = interner.intern("reduceRightIndexed")
        reduceRightIndexedOrNull = interner.intern("reduceRightIndexedOrNull")
        reduceRightOrNull = interner.intern("reduceRightOrNull")
        reduceTo = interner.intern("reduceTo")
        remove = interner.intern("remove")
        removeAll = interner.intern("removeAll")
        requireNoNulls = interner.intern("requireNoNulls")
        retainAll = interner.intern("retainAll")
        reversed = interner.intern("reversed")
        runningFold = interner.intern("runningFold")
        runningFoldIndexed = interner.intern("runningFoldIndexed")
        runningReduce = interner.intern("runningReduce")
        runningReduceIndexed = interner.intern("runningReduceIndexed")
        scan = interner.intern("scan")
        scanIndexed = interner.intern("scanIndexed")
        shuffled = interner.intern("shuffled")
        single = interner.intern("single")
        singleOrNull = interner.intern("singleOrNull")
        slice = interner.intern("slice")
        sort = interner.intern("sort")
        sortBy = interner.intern("sortBy")
        sortByDescending = interner.intern("sortByDescending")
        sorted = interner.intern("sorted")
        sortedBy = interner.intern("sortedBy")
        sortedByDescending = interner.intern("sortedByDescending")
        sortedDescending = interner.intern("sortedDescending")
        sortedWith = interner.intern("sortedWith")
        step = interner.intern("step")
        subList = interner.intern("subList")
        sum = interner.intern("sum")
        sumBy = interner.intern("sumBy")
        sumByDouble = interner.intern("sumByDouble")
        sumOf = interner.intern("sumOf")
        take = interner.intern("take")
        toBooleanArray = interner.intern("toBooleanArray")
        toByteArray = interner.intern("toByteArray")
        toCharArray = interner.intern("toCharArray")
        toCollection = interner.intern("toCollection")
        toDoubleArray = interner.intern("toDoubleArray")
        toFloatArray = interner.intern("toFloatArray")
        toIntArray = interner.intern("toIntArray")
        toList = interner.intern("toList")
        toLongArray = interner.intern("toLongArray")
        toMutableList = interner.intern("toMutableList")
        toShortArray = interner.intern("toShortArray")
        toTypedArray = interner.intern("toTypedArray")
        toUByteArray = interner.intern("toUByteArray")
        toUIntArray = interner.intern("toUIntArray")
        toULongArray = interner.intern("toULongArray")
        toUShortArray = interner.intern("toUShortArray")
        trimMargin = interner.intern("trimMargin")
        typeOf = interner.intern("typeOf")
        unzip = interner.intern("unzip")
        windowed = interner.intern("windowed")
        withDefault = interner.intern("withDefault")
        withIndex = interner.intern("withIndex")
        zip = interner.intern("zip")
        zipWithNext = interner.intern("zipWithNext")
        pair = interner.intern("Pair")
        iterable = interner.intern("Iterable")
        comparator = interner.intern("Comparator")
        sequenceScope = interner.intern("SequenceScope")
        closedFloatingPointRange = interner.intern("ClosedFloatingPointRange")
        self.kotlin = kotlin
        removeFirst = interner.intern("removeFirst")
        removeLast = interner.intern("removeLast")
        removeFirstOrNull = interner.intern("removeFirstOrNull")
        removeLastOrNull = interner.intern("removeLastOrNull")
        reverse = interner.intern("reverse")
        shuffle = interner.intern("shuffle")
        enumIntrinsicFQNames = Set(WellKnownEnumIntrinsic.allCases.map {
            $0.fqNameParts.map(interner.intern)
        })
        sequences = interner.intern("sequences")
        initName = interner.intern("<init>")
        invoke = interner.intern("invoke")
        yield = interner.intern("yield")
        yieldAll = interner.intern("yieldAll")
        comparisons = interner.intern("comparisons")
        receive = interner.intern("receive")
        callBy = interner.intern("callBy")
        send = interner.intern("send")
        returns = interner.intern("returns")
        returnsNotNull = interner.intern("returnsNotNull")
        contract = interner.intern("contract")
        callsInPlace = interner.intern("callsInPlace")
        implies = interner.intern("implies")
        substring = interner.intern("substring")
        subSequence = interner.intern("subSequence")
        readValue = interner.intern("readValue")
        alloc = interner.intern("alloc")
        not = interner.intern("not")
        equals = interner.intern("equals")
        hashCode = interner.intern("hashCode")
        mod = interner.intern("mod")
        floorDiv = interner.intern("floorDiv")
        companion = interner.intern("Companion")
        inv = interner.intern("inv")
        mutableListOf = interner.intern("mutableListOf")
        asFlow = interner.intern("asFlow")
        value = interner.intern("value")
        openEndRange = interner.intern("OpenEndRange")
        linkedHashMap = interner.intern("LinkedHashMap")
        invocationKind = interner.intern("InvocationKind")
        letKeyword = interner.intern("let")
        annotationArrayLiteralMarker = interner.intern("$annotationArrayLiteral")
        failure = interner.intern("failure")
        io = interner.intern("io")
        file = interner.intern("File")
        self.java = interner.intern("java")
        initMember = interner.intern("init")
        underscore = interner.intern("_")
        bufferedReader = interner.intern("BufferedReader")
        catchName = interner.intern("catch")
        retryWhen = interner.intern("retryWhen")
        mapMember = interner.intern("map")
        retry = interner.intern("retry")
        cancel = interner.intern("cancel")
        join = interner.intern("join")
        awaitName = interner.intern("await")

        start = interner.intern("start")
        end = interner.intern("end")
        endInclusive = interner.intern("endInclusive")
        endExclusive = interner.intern("endExclusive")
        random = interner.intern("random")
        randomOrNull = interner.intern("randomOrNull")
        findLast = interner.intern("findLast")
        anyMember = interner.intern("any")
        allMember = interner.intern("all")
        noneMember = interner.intern("none")
        mapIndexed = interner.intern("mapIndexed")
        mapNotNull = interner.intern("mapNotNull")
        filterNot = interner.intern("filterNot")
        concatToString = interner.intern("concatToString")
        copyOf = interner.intern("copyOf")
        copyOfRange = interner.intern("copyOfRange")
        copyInto = interner.intern("copyInto")
        fill = interner.intern("fill")
        call = interner.intern("call")
        name = interner.intern("name")
        returnType = interner.intern("returnType")
        isSuspend = interner.intern("isSuspend")
        parameters = interner.intern("parameters")

        let kotlinRanges = interner.intern("ranges")
        let kotlinTime = interner.intern("time")
        let kotlinMath = interner.intern("math")
        kotlinCollectionsPackage = [kotlin, kotlinCollections]
        kotlinSequencesPackage = [kotlin, kotlinSequences]
        kotlinRangesPackage = [kotlin, kotlinRanges]
        kotlinTextPackage = [kotlin, kotlinText]
        kotlinTimePackage = [kotlin, kotlinTime]
        kotlinMathPackage = [kotlin, kotlinMath]
        kotlinReflectPackage = [kotlin, interner.intern("reflect")]
        kotlinReflectFullPackage = kotlinReflectPackage + [interner.intern("full")]
        kotlinArrayFQName = [kotlin, array]
        kotlinComparatorFQName = [kotlin, comparator]
        kotlinIntArrayFQName = [kotlin, intArray]
        kotlinLongArrayFQName = [kotlin, longArray]
        kotlinShortArrayFQName = [kotlin, shortArray]
        kotlinByteArrayFQName = [kotlin, byteArray]
        kotlinUByteArrayFQName = [kotlin, ubyteArray]
        kotlinUShortArrayFQName = [kotlin, ushortArray]
        kotlinUIntArrayFQName = [kotlin, uintArray]
        kotlinULongArrayFQName = [kotlin, ulongArray]
        kotlinDoubleArrayFQName = [kotlin, doubleArray]
        kotlinFloatArrayFQName = [kotlin, floatArray]
        kotlinBooleanArrayFQName = [kotlin, booleanArray]
        kotlinCharArrayFQName = [kotlin, charArray]
        kotlinCollectionsMutableIterableFQName = [kotlin, kotlinCollections, interner.intern("MutableIterable")]
        kotlinCollectionsIndexedValueFQName = [kotlin, kotlinCollections, interner.intern("IndexedValue")]
        kotlinCollectionsIteratorFQName = [kotlin, kotlinCollections, interner.intern("Iterator")]
        kotlinCollectionsMutableIteratorFQName = [kotlin, kotlinCollections, interner.intern("MutableIterator")]
        kotlinCollectionsMapEntryFQName = [kotlin, kotlinCollections, map, interner.intern("Entry")]
        kotlinRangesCharRangeFQName = [kotlin, kotlinRanges, charRange]
        kotlinRangesClosedFloatingPointRangeFQName = [kotlin, kotlinRanges, closedFloatingPointRange]
        kotlinTimeInstantFQName = [kotlin, kotlinTime, interner.intern("Instant")]
        kotlinAnyFQName = ["kotlin", "Any"].map(interner.intern)
        kotlinUnitFQName = ["kotlin", "Unit"].map(interner.intern)
        kotlinNumberFQName = ["kotlin", "Number"].map(interner.intern)
        kotlinThrowableFQName = ["kotlin", "Throwable"].map(interner.intern)
        kotlinCharSequenceFQName = ["kotlin", "CharSequence"].map(interner.intern)
        kotlinEnumValuesFQName = ["kotlin", "enumValues"].map(interner.intern)
        kotlinIsArrayOfFQName = ["kotlin", "isArrayOf"].map(interner.intern)
        kotlinAssertFQName = ["kotlin", "assert"].map(interner.intern)
        kotlinContextOfFQName = ["kotlin", "contextOf"].map(interner.intern)
        kotlinToFQName = ["kotlin", "to"].map(interner.intern)
        kotlinContextFQName = ["kotlin", "context"].map(interner.intern)
        kotlinTextPlusFQName = ["kotlin", "text", "plus"].map(interner.intern)
        kotlinTextCharsetFQName = ["kotlin", "text", "Charset"].map(interner.intern)
        kotlinTextCharsetsFQName = ["kotlin", "text", "Charsets"].map(interner.intern)
        lastIndex = interner.intern("lastIndex")
        indices = interner.intern("indices")
        code = interner.intern("code")
        category = interner.intern("category")
        directionality = interner.intern("directionality")
        kotlinTextCodeFQName = kotlinTextPackage + [code]
        kotlinCollectionsSizeGetFQName = ["kotlin", "collections", "size", "$get"].map(interner.intern)
        kotlinLengthGetFQName = ["kotlin", "length", "$get"].map(interner.intern)
        findAll = interner.intern("findAll")
        pattern = interner.intern("pattern")
        groupValues = interner.intern("groupValues")
        component1 = interner.intern("component1")
        component2 = interner.intern("component2")
        next = interner.intern("next")
        toRegex = interner.intern("toRegex")
        lines = interner.intern("lines")
        lineSequence = interner.intern("lineSequence")
        trim = interner.intern("trim")
        trimStart = interner.intern("trimStart")
        trimEnd = interner.intern("trimEnd")
        ifBlank = interner.intern("ifBlank")
        ifEmpty = interner.intern("ifEmpty")
        matches = interner.intern("matches")
        split = interner.intern("split")
        replaceFirst = interner.intern("replaceFirst")
        appendText = interner.intern("appendText")
        kotlinTextRegexCompanionFQName = [kotlin, kotlinText, regex, interner.intern("Companion")]
        kotlinTextRegexOptionFQName = [kotlin, kotlinText, interner.intern("RegexOption")]
        kotlinTextCharDirectionalityFQName = [kotlin, kotlinText, interner.intern("CharDirectionality")]
        kotlinTextMatchResultFQName = [kotlin, kotlinText, interner.intern("MatchResult")]
        kotlinCollectionsListIteratorFQName = [kotlin, kotlinCollections, interner.intern("ListIterator")]
        kotlinCollectionsFillFQName = [kotlin, kotlinCollections, interner.intern("fill")]
        kotlinCoroutinesContinuationInterceptorFQName = ["kotlin", "coroutines", "ContinuationInterceptor"].map(interner.intern)
        kotlinCoroutinesContinuationInterceptorKeyFQName = ["kotlin", "coroutines", "ContinuationInterceptor", "Key"].map(interner.intern)
        kotlinCoroutinesCoroutineContextElementFQName = ["kotlin", "coroutines", "CoroutineContext", "Element"].map(interner.intern)
        kotlinCoroutinesEmptyCoroutineContextFQName = ["kotlin", "coroutines", "EmptyCoroutineContext"].map(interner.intern)
        kotlinCoroutinesIntrinsicsCoroutineSuspendedFQName = ["kotlin", "coroutines", "intrinsics", "COROUTINE_SUSPENDED"].map(interner.intern)
        kotlinxCoroutinesCoroutineDispatcherFQName = ["kotlinx", "coroutines", "CoroutineDispatcher"].map(interner.intern)
        kotlinxCoroutinesBroadcastChannelFQName = ["kotlinx", "coroutines", "channels", "BroadcastChannel"].map(interner.intern)
        kotlinxCoroutinesFlowPackageFQName = ["kotlinx", "coroutines", "flow"].map(interner.intern)
        kotlinNativeConcurrentWorkerFQName = ["kotlin", "native", "concurrent", "Worker"].map(interner.intern)
        kotlinRangesOpenEndRangeFQName = [kotlin, kotlinRanges, openEndRange]
        closedRange = interner.intern("ClosedRange")
        kotlinRangesClosedRangeFQName = [kotlin, kotlinRanges, closedRange]
        kotlinRangesULongRangeFQName = [kotlin, kotlinRanges, ulongRange]
        kotlinRangesULongProgressionFQName = [kotlin, kotlinRanges, ulongProgression]
        indexLabel = interner.intern("index")
        kotlinSequencesSequenceScopeFQName = [kotlin, kotlinSequences, sequenceScope]
        then = interner.intern("then")
        thenDescending = interner.intern("thenDescending")
        thenBy = interner.intern("thenBy")
        thenByDescending = interner.intern("thenByDescending")
        thenComparator = interner.intern("thenComparator")
        kProperty0 = interner.intern("KProperty0")
        kMutableProperty0 = interner.intern("KMutableProperty0")
        kProperty1 = interner.intern("KProperty1")
        kMutableProperty1 = interner.intern("KMutableProperty1")
        javaInteger = interner.intern("Integer")
        number = interner.intern("Number")
        kotlinSequencesBuilderIteratorFQName = [kotlin, kotlinSequences, interner.intern("BuilderIterator")]
        kotlinPropertiesDelegatesFQName = ["kotlin", "properties", "Delegates"].map(interner.intern)
        kotlinTimeDurationFQName = [kotlin, kotlinTime, interner.intern("Duration")]
        kotlinTimeDurationUnitFQName = [kotlin, kotlinTime, interner.intern("DurationUnit")]
        kotlinTimeAbstractDoubleTimeSourceFQName = [kotlin, kotlinTime, interner.intern("AbstractDoubleTimeSource")]
        kotlinTimeAbstractLongTimeSourceFQName = [kotlin, kotlinTime, interner.intern("AbstractLongTimeSource")]
        kotlinJsJsFileNameFQName = ["kotlin", "js", "JsFileName"].map(interner.intern)
        kotlinJsExperimentalJsFileNameFQName = ["kotlin", "js", "ExperimentalJsFileName"].map(interner.intern)
        kotlinJsJsStaticFQName = ["kotlin", "js", "JsStatic"].map(interner.intern)
        kotlinJsJsExportFQName = ["kotlin", "js", "JsExport"].map(interner.intern)
        kotlinJvmJvmRecordFQName = ["kotlin", "jvm", "JvmRecord"].map(interner.intern)
        kotlinSuppressFQName = ["kotlin", "Suppress"].map(interner.intern)
        kotlinOptInFQName = ["kotlin", "OptIn"].map(interner.intern)
        javaUtilCollectionsPackageFQName = ["java", "util", "Collections"].map(interner.intern)
        javaUtilCollectionsNewSetFromMapFQName = ["java", "util", "Collections", "newSetFromMap"].map(interner.intern)
        javaUtilCollectionsCheckedListFQName = ["java", "util", "Collections", "checkedList"].map(interner.intern)
        javaLangSystemCompanionArraycopyFQName = ["java", "lang", "System", "Companion", "arraycopy"].map(interner.intern)
        javaLangThreadLocalFQName = ["java", "lang", "ThreadLocal"].map(interner.intern)
        javaLangMathFQName = ["java", "lang", "Math"].map(interner.intern)
        kotlinReflectKClassFQName = [kotlin, interner.intern("reflect"), interner.intern("KClass")]
        kotlinReflectKDeclarationContainerFQName = [kotlin, interner.intern("reflect"), interner.intern("KDeclarationContainer")]
        reusableSyntheticSourceBackedFQNames = Set([
            ["kotlinx", "coroutines", "CoroutineName"],
            ["java", "io", "BufferedReader"],
            ["kotlin", "collections", "Iterator"],
            ["kotlin", "collections", "Map", "Entry"],
            ["kotlin", "collections", "MutableMap", "MutableEntry"],
            ["kotlin", "native", "ref", "WeakReference"],
            ["kotlin", "native", "runtime", "RootSetStatistics"],
            ["kotlin", "native", "runtime", "Debugging"],
            ["kotlin", "ranges", "IntProgression"],
            ["kotlin", "ranges", "LongProgression"],
            ["kotlin", "ranges", "UIntProgression"],
            ["kotlin", "ranges", "CharProgression"],
            ["kotlin", "time", "Duration"],
            ["kotlin", "time", "DurationUnit"],
            ["kotlin", "time", "AbstractDoubleTimeSource"],
            ["kotlin", "time", "AbstractLongTimeSource"],
            ["kotlin", "time", "Clock"],
            ["kotlin", "time", "ComparableTimeMark"],
            ["kotlin", "time", "ExperimentalTime"],
            ["kotlin", "time", "Instant"],
            ["kotlin", "time", "TestTimeSource"],
            ["kotlin", "time", "TimeMark"],
            ["kotlin", "time", "TimeSource"],
            ["kotlin", "time", "TimedValue"],
            ["kotlin", "native", "concurrent", "Future"],
            ["kotlin", "native", "concurrent", "Worker"],
            ["kotlin", "text", "CharCategory"],
            ["kotlin", "text", "CharDirectionality"],
            ["kotlinx", "coroutines", "CoroutineStart"],
            ["kotlin", "native", "concurrent", "TransferMode"],
            ["kotlin", "native", "concurrent", "InvalidMutabilityException"],
            ["kotlin", "sequences", "SequenceScope"],
            ["kotlin", "concurrent", "atomics", "AtomicNativePtr"],
            ["kotlin", "concurrent", "AtomicArray"],
            ["kotlin", "concurrent", "AtomicInt"],
            ["kotlin", "concurrent", "AtomicIntArray"],
            ["kotlin", "concurrent", "AtomicLong"],
            ["kotlin", "concurrent", "AtomicLongArray"],
            ["kotlin", "concurrent", "AtomicNativePtr"],
            ["kotlin", "concurrent", "AtomicReference"],
        ].map { $0.map(interner.intern) })

        collectionMembers = Set([
            "contains",
            "containsAll",
            "indexOf",
            "lastIndexOf",
            "indexOfFirst",
            "indexOfLast",
            "count",
            "iterator",
            "filterIsInstanceTo",
            "filterNotNullTo",
            "foldRight",
            "foldIndexed",
            "foldRightIndexed",
            "reduce",
            "reduceRight",
            "reduceRightIndexed",
            "reduceRightIndexedOrNull",
            "reduceRightOrNull",
            "reduceOrNull",
            "reduceIndexed",
            "reduceIndexedOrNull",
            "scan",
            "scanIndexed",
            "runningFold",
            "runningFoldIndexed",
            "runningReduce",
            "runningReduceIndexed",
            "sortedBy",
            "unzip",
            "withIndex",
            "min",
            "maxOrNull",
            "minOrNull",
            "asSequence",
            "asIterable",
            "toList",
            "toCollection",
            "toTypedArray",
            "toCharArray",
            "toBooleanArray",
            "toShortArray",
            "toDoubleArray",
            "toFloatArray",
            "toIntArray",
            "toLongArray",
            "toByteArray",
            "toUByteArray",
            "toUShortArray",
            "toUIntArray",
            "toULongArray",
            "take",
            "drop",
            "reversed",
            "asReversed",
            "sorted",
            "shuffled",
            "distinct",
            "distinctBy",
            "chunked",
            "windowed",
            "firstNotNullOf",
            "firstNotNullOfOrNull",
            "sortedDescending",
            "sortedByDescending",
            "sortedWith",
            "joinToString",
            "toMutableList",
            "sum",
            "average",
            "minusElement",
        ].map { interner.intern($0) })
        listOnlyMembers = Set([
            "get",
            "subList",
            "slice",
            "getOrNull",
            "binarySearch",
            "binarySearchBy",
        ].map { interner.intern($0) })
        collectionSpecificMembers = Set([
            "firstOrNull",
            "lastOrNull",
        ].map { interner.intern($0) })
        mutableListOnlyMembers = Set([
            "sort",
            "sortBy",
            "sortByDescending",
        ].map { interner.intern($0) })
        mutableCollectionMembers = Set([
            "add",
            "addAll",
            "remove",
            "removeAll",
            "retainAll",
            "clear",
        ].map { interner.intern($0) })
        mapOnlyMembers = Set([
            "containsKey",
            "containsValue",
            "getValue",
            "getOrDefault",
            "plus",
        ].map { interner.intern($0) })
        // KUU-1362: names that may be admitted on a `Map`/`MutableMap` receiver
        // by the legacy collection-member fallback. This is `collectionMembers`
        // intersected with the real Map surface (Map is not an Iterable in
        // Kotlin, so Iterable-only names like filterNotNull/fold/first must be
        // declined and rejected as SEMA-0024), plus the Map names admitted by
        // dedicated branches above so the arity check accepts them too.
        // Everything else — including source-backed Map members like toMap or
        // forEach — stays on regular overload resolution, which binds the
        // bundled declarations and their exact result types.
        mapMembers = Set([
            "contains",
            "count",
            "iterator",
            "filter",
            "firstNotNullOf",
            "firstNotNullOfOrNull",
            "asSequence",
            "asIterable",
            "toList",
            "plus",
            "minus",
            "getOrElse",
            "containsKey",
            "containsValue",
            "getValue",
            "getOrDefault",
            "getOrPut",
            "putAll",
        ].map { interner.intern($0) })
        collectionReturningMembers = Set([
            "asSequence",
            "asIterable",
            "requireNoNulls",
            "filterIsInstanceTo",
            "reduceTo",
            "zip",
            "toList",
            "toTypedArray",
            "take",
            "drop",
            "reversed",
            "asReversed",
            "sorted",
            "distinct",
            "distinctBy",
            "chunked",
            "windowed",
            "withIndex",
            "shuffled",
            "sortedDescending",
            "sortedByDescending",
            "sortedWith",
            "toCollection",
            "subList",
            "slice",
            "scan",
            "scanIndexed",
            "runningFold",
            "runningFoldIndexed",
            "runningReduce",
            "runningReduceIndexed",
            "toMutableList",
            "minusElement",
        ].map { interner.intern($0) })
        intReturningMembers = Set([
            "indexOf",
            "lastIndexOf",
            "indexOfFirst",
            "indexOfLast",
            "count",
            "binarySearch",
            "binarySearchBy",
        ].map { interner.intern($0) })
        boolReturningMembers = Set([
            "contains",
            "containsAll",
            "containsKey",
            "containsValue",
            "add",
            "addAll",
            "remove",
            "removeAll",
            "retainAll",
        ].map { interner.intern($0) })
        destinationCollectionReturningMembers = Set([
            "filterIsInstanceTo",
            "filterNotNullTo",
            "reduceTo",
            "toCollection",
        ].map { interner.intern($0) })
        listPreservingMembers = Set([
            "sorted",
            "sortedDescending",
            "sortedWith",
            "shuffled",
            "reversed",
            "asReversed",
            "distinct",
            "distinctBy",
        ].map { interner.intern($0) })
        boolOneParamMembers = Set([
            "count",
            "indexOfFirst",
            "indexOfLast",
        ].map { interner.intern($0) })
        oneParamMembers = Set([
            "sortedBy",
            "count",
            "sortedByDescending",
            "sortBy",
            "sortByDescending",
            "maxByOrNull",
            "minByOrNull",
            "maxOfOrNull",
            "minOfOrNull",
            "maxOf",
            "minOf",
        ].map { interner.intern($0) })
        bundledRangeSourceMemberNames = Set([
            "contains",
            "isEmpty",
            "iterator",
            "toList",
            "forEach",
            "map",
            "mapIndexed",
            "mapNotNull",
            "filter",
            "filterIndexed",
            "filterNot",
            "take",
            "drop",
            "chunked",
            "windowed",
            "sorted",
            "average",
            "random",
            "randomOrNull",
            "step",
            "plus",
            "minus",
        ].map { interner.intern($0) })
        progressionFirstLastMemberNames = Set([
            "first",
            "firstOrNull",
            "last",
            "lastOrNull",
        ].map { interner.intern($0) })
        instantValueSemanticsMemberNames = Set([
            "equals",
            "hashCode",
            "toString",
        ].map { interner.intern($0) })
        collectionHOFNames = Set([
            "map",
            "mapNotNull",
            "forEach",
            "flatMap",
            "flatMapIndexed",
            "foldRight",
            "reduce",
            "reduceOrNull",
            "reduceRight",
            "reduceRightOrNull",
            "reduceRightIndexed",
            "reduceRightIndexedOrNull",
            "foldIndexed",
            "foldRightIndexed",
            "reduceIndexed",
            "reduceIndexedOrNull",
            "scan",
            "scanIndexed",
            "runningFold",
            "runningFoldIndexed",
            "runningReduce",
            "runningReduceIndexed",
            "sortedBy",
            "count",
            "associateBy",
            "associateWith",
            "associate",
            "associateTo",
            "associateByTo",
            "associateWithTo",
            "groupByTo",
            "filterTo",
            "filterNotTo",
            "mapTo",
            "flatMapTo",
            "mapNotNullTo",
            "mapIndexedTo",
            "flatMapIndexedTo",
            "mapIndexedNotNullTo",
            "filterIndexedTo",
            "filterNotNullTo",
            "mapKeysTo",
            "mapValuesTo",
            "onEach",
            "onEachIndexed",
            "withIndex",
            "requireNoNulls",
            "sumOf",
            "sumBy",
            "sumByDouble",
            "binarySearch",
            "binarySearchBy",
            "maxWith",
            "maxWithOrNull",
            "minWith",
            "minWithOrNull",
            "maxOfWith",
            "maxOfWithOrNull",
            "minOfWith",
            "minOfWithOrNull",
            "sorted",
            "sortedDescending",
            "sortedByDescending",
            "sortedWith",
            "sortedArrayWith",
            "takeWhile",
            "takeLastWhile",
            "dropWhile",
            "dropLastWhile",
            "distinctBy",
            "zip",
            "zipWithNext",
            "asSequence",
            "sum",
            "average",
            "reversed",
            "asReversed",
            "sort",
            "sortBy",
            "sortByDescending",
            "sortWith",
        ].map { interner.intern($0) })
        flowHOFNames = Set([
            "map",
            "filter",
            "collect",
        ].map { interner.intern($0) })
        mapCollectionHOFNames = Set([
            "map",
            "mapNotNull",
            "mapKeys",
            "mapValues",
            "mapTo",
            "mapNotNullTo",
            "mapKeysTo",
            "mapValuesTo",
            "filterKeys",
            "filterValues",
            "filterTo",
            "filterNotTo",
            "flatMap",
            "count",
            "contains",
            "asSequence",
            "onEach",
            "onEachIndexed",
            "maxBy",
            "minBy",
            "maxByOrNull",
            "minByOrNull",
            "maxOf",
            "minOf",
            "maxOfOrNull",
            "minOfOrNull",
            "maxWith",
            "minWith",
            "maxWithOrNull",
            "minWithOrNull",
            "maxOfWith",
            "minOfWith",
            "maxOfWithOrNull",
            "minOfWithOrNull",
        ].map { interner.intern($0) })
        mapFilterFamilyHOFNames = Set([
            "filterTo",
            "filterNotTo",
        ].map { interner.intern($0) })
        mutableListOnlyCollectionHOFNames = Set([
            "sort",
            "sortBy",
            "sortByDescending",
            "sortWith",
        ].map { interner.intern($0) })
        sequenceExcludedCollectionHOFNames = Set([
            "dropLastWhile",
            "intersect",
            "union",
            "subtract",
            "takeLastWhile",
            "reversed",
            "reduceRight",
            "reduceRightIndexed",
            "reduceRightOrNull",
            "reduceRightIndexedOrNull",
            "maxOfWith",
            "maxOfWithOrNull",
            "minOfWith",
            "minOfWithOrNull",
        ].map { interner.intern($0) })
        iterableMaxFamilyNames = Set([
            "max",
            "maxBy",
            "maxByOrNull",
            "maxOf",
            "maxOfOrNull",
            "maxOfWith",
            "maxOfWithOrNull",
            "maxOrNull",
            "maxWith",
            "maxWithOrNull",
        ].map { interner.intern($0) })
        destinationCollectionHOFs = Set([
            "filterTo",
            "filterNotTo",
            "mapTo",
            "flatMapTo",
            "mapNotNullTo",
            "mapIndexedTo",
            "mapIndexedNotNullTo",
            "flatMapIndexedTo",
            "associateTo",
            "filterIndexedTo",
            "mapKeysTo",
            "mapValuesTo",
        ].map { interner.intern($0) })
        sourceBackedListFilterNames = []
        iterableSourceHOFNames = Set([
            "reduce",
            "reduceIndexed",
            "reduceRight",
            "reduceRightIndexed",
            "reduceRightOrNull",
            "reduceRightIndexedOrNull",
            "sumBy",
            "sumByDouble",
        ].map { interner.intern($0) })
        primitiveArraySourceMemberNames = Set([
            "map",
            "mapIndexed",
            "mapNotNull",
            "flatMap",
            "forEach",
            "filter",
            "filterIndexed",
            "filterNot",
            "reduce",
            "reduceIndexed",
            "reduceOrNull",
            "fold",
            "foldIndexed",
            "find",
            "findLast",
            "first",
            "firstOrNull",
            "last",
            "lastOrNull",
            "any",
            "all",
            "none",
            "count",
            "joinToString",
            "contentEquals",
            "contentHashCode",
            "contentToString",
            "copyOf",
            "copyOfRange",
            "copyInto",
            "indices",
            "lastIndex",
            "iterator",
            "withIndex",
            "sort",
            "average",
            "min",
            "max",
            "minOrNull",
            "maxOrNull",
            "slice",
            "zip",
            "drop",
            "dropLast",
            "take",
            "takeLast",
            "elementAtOrNull",
            "getOrElse",
            "indexOf",
            "lastIndexOf",
            "fill",
            "foldRight",
            "reduceRight",
            "forEachIndexed",
            "mapTo",
            "filterTo",
            "toCollection",
            "toHashSet",
            "toMutableSet",
            "sortedBy",
            "sortedByDescending",
            "sortedWith",
            "partition",
            "groupBy",
            "associate",
            "associateBy",
            "elementAt",
            "elementAtOrElse",
            "getOrNull",
            "single",
            "singleOrNull",
            "indexOfFirst",
            "indexOfLast",
            "toSet",
            "scan",
            "scanIndexed",
            "runningFold",
            "runningFoldIndexed",
            "runningReduce",
            "runningReduceIndexed",
            "reduceIndexedOrNull",
            "takeWhile",
            "dropWhile",
            "intersect",
            "union",
            "subtract",
            "maxOf",
            "minByOrNull",
            "joinTo",
        ].map { interner.intern($0) })
        arraySourceBackedNames = Set([
            "sliceArray", "reversedArray", "asList", "toTypedArray",
            "asIterable", "sumOf", "joinToString", "firstNotNullOfOrNull",
            "take", "takeLast", "takeWhile", "drop", "dropLast", "dropWhile", "slice",
            "elementAt", "elementAtOrNull", "elementAtOrElse", "getOrElse",
            "single", "singleOrNull", "random",
            "sum", "average", "min", "max", "minOrNull", "maxOrNull",
            "foldRight", "reduceRight", "scan", "scanIndexed", "runningFold", "runningFoldIndexed",
            "runningReduce", "runningReduceIndexed",
            // Array reductions declare independent accumulator S and element T : S.
            // Give the declared overload the same precedence as reduceIndexedOrNull,
            // rather than the collection HOF fallback's single element type.
            "reduce", "reduceIndexed", "reduceOrNull", "reduceIndexedOrNull",
            "distinct", "toSet", "toHashSet", "toMutableSet", "toCollection",
            "mapIndexedNotNull", "mapTo", "filterTo", "flatMapTo", "partition", "groupBy", "forEachIndexed", "zip",
            "associate", "associateBy", "associateWith",
            "associateTo", "associateByTo", "associateWithTo",
            "indexOf", "lastIndexOf", "indexOfFirst", "indexOfLast", "fill", "getOrNull",
            "sortedBy", "sortedByDescending", "sortedWith", "sortBy", "sortWith", "joinTo",
            "distinctBy", "minByOrNull", "maxByOrNull", "intersect", "union", "subtract",
            // copyOf/copyOfRange/copyInto/contains have bundled kotlin.collections
            // declarations for every array-like receiver. Leaving them out let the
            // raw fallback accept argument-type mismatches that normal resolution
            // rejected, emitting an unresolved `_name` symbol that only failed at
            // link time (KUU-4453).
            "copyOf", "copyOfRange", "copyInto", "contains",
        ].map { interner.intern($0) })
        jvmSourceCollectionCalls = Set([
            "groupBy",
            "associate",
            "associateBy",
            "associateWith",
            "partition",
            "zip",
            "zipWithNext",
            "joinToString",
            "map",
            "mapIndexed",
            "mapNotNull",
            "mapIndexedNotNull",
            "filter",
            "filterNot",
            "filterIndexed",
            "filterNotNull",
            "flatMap",
            "flatten",
            "forEach",
            "fold",
            "any",
            "all",
            "none",
            "count",
            "first",
            "firstOrNull",
            "asSequence",
            "asIterable",
            "constrainOnce",
            "onEach",
            "onEachIndexed",
            "take",
            "takeLast",
            "takeWhile",
            "drop",
            "dropWhile",
            "dropLastWhile",
            "distinct",
            "distinctBy",
            "sorted",
            "sortedDescending",
            "sortedBy",
            "sortedByDescending",
            "toMap",
            "toList",
            "toMutableList",
            "toSet",
            "toMutableSet",
            "chunked",
            "windowed",
            "reversed",
            "elementAt",
            "elementAtOrNull",
            "minOrNull",
            "maxOrNull",
            "last",
            "lastOrNull",
            "single",
            "singleOrNull",
        ].map { interner.intern($0) })
        containsValue = interner.intern("containsValue")
        keyLabel = interner.intern("key")
        defaultValueLabel = interner.intern("defaultValue")
        fromLabel = interner.intern("from")
        keysLabel = interner.intern("keys")
        pairLabel = interner.intern("pair")
        pairsLabel = interner.intern("pairs")
        sourceBackedCollectionMemberNames = Set([
            "take",
            "drop",
            "chunked",
            "windowed",
            "asSequence",
            "constrainOnce",
            "orEmpty",
            "distinct",
            "filterNotNull",
            "withIndex",
            "toList",
            "toMutableList",
            "toSet",
            "toMutableSet",
            "toHashSet",
            "toSortedSet",
            "toSortedMap",
            "toCollection",
            "toMap",
            "unzip",
            "union",
            "intersect",
            "subtract",
            "plus",
            "plusElement",
            "minus",
            "minusElement",
            "average",
            "sliceArray",
            "reversedArray",
            "asList",
            "toTypedArray",
            "putAll",
            "remove",
            "clear",
            "containsKey",
            "indexOf",
            "lastIndexOf",
            "containsAll",
            "max",
            "min",
            "maxOrNull",
            "minOrNull",
        ].map { interner.intern($0) })
        sourceBackedTrailingLambdaMemberNames = Set([
            "map",
            "filter",
            "indexOfFirst",
            "indexOfLast",
            "maxBy",
            "minBy",
            "maxByOrNull",
            "minByOrNull",
            "maxOf",
            "minOf",
            "maxOfOrNull",
            "minOfOrNull",
            "filterNot",
            "mapIndexed",
            "mapNotNull",
            "filterIndexed",
            "onEach",
            "onEachIndexed",
            "ifEmpty",
            "flatMap",
            "flatMapIndexed",
            "joinTo",
            "joinToString",
            "isNotEmpty",
            "forEach",
            "count",
        ].map { interner.intern($0) })
        coroutineBuilderNames = Set([
            "runBlocking",
            "async",
            "withContext",
            "withTimeout",
            "withTimeoutOrNull",
        ].map { interner.intern($0) })
        buffer = interner.intern("buffer")
        debounce = interner.intern("debounce")
        flowOn = interner.intern("flowOn")
        conflate = interner.intern("conflate")
        collectLatest = interner.intern("collectLatest")
        transform = interner.intern("transform")
        flatMapConcat = interner.intern("flatMapConcat")
        flatMapMerge = interner.intern("flatMapMerge")
        flatMapLatest = interner.intern("flatMapLatest")
        sample = interner.intern("sample")
        combine = interner.intern("combine")
        merge = interner.intern("merge")
        builtinFlowMemberNames = Set([
            "map",
            "filter",
            "take",
            "collect",
            "collectLatest",
            "toList",
            "first",
            "single",
            "transform",
            "takeWhile",
            "dropWhile",
            "flatMapConcat",
            "flatMapMerge",
            "flatMapLatest",
            "buffer",
            "conflate",
            "flowOn",
            "debounce",
            "catch",
            "retry",
            "retryWhen",
        ].map { interner.intern($0) })
        flowChainMemberNames = Set([
            "map",
            "filter",
            "take",
            "collect",
            "single",
            "catch",
            "retry",
            "retryWhen",
        ].map { interner.intern($0) })
        use = interner.intern("use")
        usePinned = interner.intern("usePinned")
        useContents = interner.intern("useContents")
        onSuccess = interner.intern("onSuccess")
        onFailure = interner.intern("onFailure")
        recover = interner.intern("recover")
        forEachBlock = interner.intern("forEachBlock")
        forEachLine = interner.intern("forEachLine")
        useLines = interner.intern("useLines")
        resultMemberNames = Set([
            "onSuccess",
            "onFailure",
            "getOrElse",
            "getOrDefault",
            "map",
            "fold",
            "recover",
        ].map { interner.intern($0) })
        arrayFallbackMemberNames = Set([
            "toList",
            "toMutableList",
            "copyOf",
            "copyOfRange",
            "copyInto",
            "fill",
            "size",
            "get",
            "contains",
            "isEmpty",
            "concatToString",
        ].map { interner.intern($0) })
        knownJvmPropertyNames = Set([
            "java",
            "javaObjectType",
            "javaPrimitiveType",
            "kotlin",
            "declaringJavaClass",
        ].map { interner.intern($0) })
        inheritedOperatorNames = Set([
            "equals",
            "compareTo",
        ].map { interner.intern($0) })
        listOf = interner.intern("listOf")
        listOfNotNull = interner.intern("listOfNotNull")
        arrayListOf = interner.intern("arrayListOf")
        emptySet = interner.intern("emptySet")
        setOf = interner.intern("setOf")
        setOfNotNull = interner.intern("setOfNotNull")
        mutableSetOf = interner.intern("mutableSetOf")
        hashSetOf = interner.intern("hashSetOf")
        linkedSetOf = interner.intern("linkedSetOf")
        emptyMap = interner.intern("emptyMap")
        mapOf = interner.intern("mapOf")
        mutableMapOf = interner.intern("mutableMapOf")
        hashMapOf = interner.intern("hashMapOf")
        linkedMapOf = interner.intern("linkedMapOf")
        arrayList = interner.intern("ArrayList")
        hashMap = interner.intern("HashMap")
        emptyArray = interner.intern("emptyArray")
        workerExtensionMemberNames = Set([
            "asCPointer",
            "execute",
            "executeAfter",
            "park",
            "processQueue",
            "requestTermination",
        ].map { interner.intern($0) })
        times = interner.intern("times")
        div = interner.intern("div")
        rem = interner.intern("rem")
        and = interner.intern("and")
        or = interner.intern("or")
        xor = interner.intern("xor")
        shl = interner.intern("shl")
        shr = interner.intern("shr")
        ushr = interner.intern("ushr")
        toInt = interner.intern("toInt")
        toUInt = interner.intern("toUInt")
        toLong = interner.intern("toLong")
        toULong = interner.intern("toULong")
        toFloat = interner.intern("toFloat")
        toDouble = interner.intern("toDouble")
        toByte = interner.intern("toByte")
        toShort = interner.intern("toShort")
        toUByte = interner.intern("toUByte")
        toUShort = interner.intern("toUShort")
        toChar = interner.intern("toChar")
        downTo = interner.intern("downTo")
        rangeTo = interner.intern("rangeTo")
        rangeUntil = interner.intern("rangeUntil")
        unaryPlus = interner.intern("unaryPlus")
        unaryMinus = interner.intern("unaryMinus")
        rangeTypeNames = Set([
            "OpenEndRange",
            "IntRange",
            "IntProgression",
            "LongRange",
            "LongProgression",
            "UIntRange",
            "UIntProgression",
            "ULongRange",
            "ULongProgression",
            "CharRange",
            "CharProgression",
        ].map { interner.intern($0) })
        associateByTo = interner.intern("associateByTo")
        associateWithTo = interner.intern("associateWithTo")
        groupByTo = interner.intern("groupByTo")
        sortedArrayWith = interner.intern("sortedArrayWith")
        sortWith = interner.intern("sortWith")
        stdlibCollectionFactoryNames = Set([
            "listOf",
            "mutableListOf",
            "arrayListOf",
            "emptyList",
            "arrayOf",
            "emptyArray",
            "intArrayOf",
            "longArrayOf",
            "shortArrayOf",
            "byteArrayOf",
            "ubyteArrayOf",
            "ushortArrayOf",
            "uintArrayOf",
            "ulongArrayOf",
            "doubleArrayOf",
            "floatArrayOf",
            "booleanArrayOf",
            "charArrayOf",
            "mapOf",
            "mutableMapOf",
            "hashMapOf",
            "linkedMapOf",
            "emptyMap",
            "setOf",
            "setOfNotNull",
            "mutableSetOf",
            "hashSetOf",
            "linkedSetOf",
            "emptySet",
            "listOfNotNull",
            "sequenceOf",
            "generateSequence",
            "ArrayList",
            "HashMap",
            "LinkedHashMap",
            "HashSet",
            "LinkedHashSet",
        ].map { interner.intern($0) })
        filterTo = interner.intern("filterTo")
        filterNotTo = interner.intern("filterNotTo")
        filterIndexedTo = interner.intern("filterIndexedTo")
        mapTo = interner.intern("mapTo")
        flatMapTo = interner.intern("flatMapTo")
        mapNotNullTo = interner.intern("mapNotNullTo")
        mapIndexedTo = interner.intern("mapIndexedTo")
        mapIndexedNotNullTo = interner.intern("mapIndexedNotNullTo")
        flatMapIndexedTo = interner.intern("flatMapIndexedTo")
        associateTo = interner.intern("associateTo")
        mapKeysTo = interner.intern("mapKeysTo")
        mapValuesTo = interner.intern("mapValuesTo")
        onEachIndexed = interner.intern("onEachIndexed")
        arrayFactoryFunctionNames = Set([
            "arrayOf",
            "emptyArray",
            "intArrayOf",
            "longArrayOf",
            "shortArrayOf",
            "byteArrayOf",
            "ubyteArrayOf",
            "ushortArrayOf",
            "uintArrayOf",
            "ulongArrayOf",
            "doubleArrayOf",
            "floatArrayOf",
            "booleanArrayOf",
            "charArrayOf",
        ].map { interner.intern($0) })
        filterKeys = interner.intern("filterKeys")
        filterValues = interner.intern("filterValues")
        flatMap = interner.intern("flatMap")
        associateBy = interner.intern("associateBy")
        associateWith = interner.intern("associateWith")
        associate = interner.intern("associate")
        mapValues = interner.intern("mapValues")
        mapKeys = interner.intern("mapKeys")
        takeWhile = interner.intern("takeWhile")
        takeLastWhile = interner.intern("takeLastWhile")
        dropWhile = interner.intern("dropWhile")
        dropLastWhile = interner.intern("dropLastWhile")
        onEach = interner.intern("onEach")
        coroutineHandleBoolProperties = Set([
            "isActive",
            "isCompleted",
            "isCancelled",
            "isClosedForReceive",
            "isClosedForSend",
        ].map { interner.intern($0) })
        js = interner.intern("js")
        javaClass = interner.intern("javaClass")
        objectInstance = interner.intern("objectInstance")
        sealedSubclasses = interner.intern("sealedSubclasses")
        constructors = interner.intern("constructors")
        isInstance = interner.intern("isInstance")
    }


    func symbolMatches(_ symbol: SemanticSymbol, fqName: [InternedString]) -> Bool {
        symbol.fqName == fqName
    }

    func isRegexSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.name == regex || symbolMatches(symbol, fqName: kotlinRegexFQName)
    }

    /// True for runtime-backed atomic box classes whose constructors are
    /// factory functions (e.g. `kk_atomic_int_create`, `kk_atomic_int_array_create`)
    /// rather than `(this, value)` initializers. These classes must not allocate
    /// a generic `kk_object_new` instance before calling the constructor.
    ///
    /// Includes the source-backed `kotlin.concurrent` shells: claiming the
    /// synthetic class drops `.synthetic`, so constructor lowering has to
    /// recognize them by FQN rather than by the old special-call path.
    func isAtomicScalarFactorySymbol(_ symbol: SemanticSymbol) -> Bool {
        atomicScalarFactoryFQNames.contains(symbol.fqName)
    }

    func isSequenceSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.name == sequence || symbolMatches(symbol, fqName: kotlinSequenceFQName)
    }

    func isCoroutineHandleSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.name == job || symbol.name == deferred
            || symbolMatches(symbol, fqName: kotlinxCoroutinesJobFQName)
            || symbolMatches(symbol, fqName: kotlinxCoroutinesDeferredFQName)
    }

    func isChannelSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.name == channel || symbolMatches(symbol, fqName: kotlinxCoroutinesChannelFQName)
    }

    /// Only `Throwable` catches everything: `catch (e: Exception)` must still
    /// let `Error` subclasses (`NotImplementedError`, `AssertionError`, user
    /// `Error()` subclasses) propagate, so it needs the runtime type check.
    func isThrowableCatchAllSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.name == throwable
    }

    func isCancellationExceptionSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.name == cancellationException
    }

    func isRangeLikeClassName(_ name: InternedString) -> Bool {
        isSignedRangeLikeClassName(name)
            || name == uintRange || name == ulongRange
            || name == uintProgression || name == ulongProgression
    }

    func isSignedRangeLikeClassName(_ name: InternedString) -> Bool {
        name == intRange || name == longRange || name == charRange
            || name == intProgression || name == longProgression
            || name == charProgression
    }

    func isRangeLikeSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.fqName.starts(with: kotlinRangesPackageFQName)
            && (symbol.fqName.last.map { isRangeLikeClassName($0) } ?? false)
    }

    func isConcreteKPropertyReferenceName(_ name: InternedString) -> Bool {
        // Kotlin identifiers are exact UTF-16 spellings. In particular, a
        // user-defined KProperty0 must not match the built-in KProperty0.
        switch name {
        case kProperty0, kMutableProperty0, kProperty1, kMutableProperty1:
            return true
        default:
            return false
        }
    }

    func isArrayLikeName(_ name: InternedString) -> Bool {
        name == array
            || name == intArray
            || name == longArray
            || name == shortArray
            || name == byteArray
            || name == ubyteArray
            || name == ushortArray
            || name == ulongArray
            || name == doubleArray
            || name == floatArray
            || name == booleanArray
            || name == charArray
            || name == uintArray
    }


    func isConcreteListLikeSymbol(_ symbol: SemanticSymbol) -> Bool {
        (symbol.fqName.isEmpty && (symbol.name == list || symbol.name == mutableList))
            || symbolMatches(symbol, fqName: kotlinCollectionsArrayListFQName)
            || symbolMatches(symbol, fqName: kotlinCollectionsListFQName)
            || symbolMatches(symbol, fqName: kotlinCollectionsMutableListFQName)
            || symbolMatches(symbol, fqName: kotlinEnumsEnumEntriesFQName)
    }

    func isMapLikeSymbol(_ symbol: SemanticSymbol) -> Bool {
        symbol.name == map
            || symbolMatches(symbol, fqName: kotlinCollectionsMapFQName)
            || isMutableMapSymbol(symbol)
    }

    func isMutableMapSymbol(_ symbol: SemanticSymbol) -> Bool {
        (symbol.fqName.isEmpty && symbol.name == mutableMap)
            || mutableMapLikeFQNames.contains(symbol.fqName)
    }

    func isMutableSetSymbol(_ symbol: SemanticSymbol) -> Bool {
        (symbol.fqName.isEmpty
            && (symbol.name == mutableSet || symbol.name == hashSet || symbol.name == linkedHashSet))
            || mutableSetLikeFQNames.contains(symbol.fqName)
    }

    func isSetLikeSymbol(_ symbol: SemanticSymbol) -> Bool {
        if symbolMatches(symbol, fqName: kotlinCollectionsSetFQName)
            || mutableSetLikeFQNames.contains(symbol.fqName)
        {
            return true
        }
        return (symbol.name == set
            || symbol.name == mutableSet
            || symbol.name == hashSet
            || symbol.name == linkedHashSet)
            && symbol.fqName.isEmpty
    }

    func isCollectionLikeSymbol(_ symbol: SemanticSymbol) -> Bool {
        isConcreteListLikeSymbol(symbol)
            || symbol.name == collection
            || symbol.name == mutableCollection
            || isSetLikeSymbol(symbol)
            || symbolMatches(symbol, fqName: kotlinCollectionsCollectionFQName)
            || symbolMatches(symbol, fqName: kotlinCollectionsMutableCollectionFQName)
            || isMapLikeSymbol(symbol)
            || isSequenceSymbol(symbol)
    }

    func collectionKind(of symbol: SemanticSymbol) -> KnownCollectionKind? {
        if isMapLikeSymbol(symbol) {
            return .map
        }
        if isSetLikeSymbol(symbol) {
            return .set
        }
        // Only the bundled kotlin.<Name> arrays (and fqName-less synthetic
        // stubs) have array semantics; a user class that shadows the
        // default-imported name is an ordinary nominal (KUU-3615).
        if isArrayLikeName(symbol.name),
           symbol.fqName.isEmpty || symbol.fqName.first == kotlin
        {
            return .array
        }
        if isConcreteListLikeSymbol(symbol) {
            return .list
        }
        if symbol.name == collection || symbolMatches(symbol, fqName: kotlinCollectionsCollectionFQName) {
            return .collection
        }
        if isSequenceSymbol(symbol) {
            return .sequence
        }
        return nil
    }
}
