package kotlin.jvm.internal
fun <T> __jvmReinterpret(value: Any?): T = null!!

fun __jvmSuppressedExceptions(throwable: Throwable): Array<Throwable> = null!!

fun __jvmFileName(file: java.io.File): String = null!!

fun __jvmCloseResource(resource: java.io.Closeable) {}
fun __jvmCloseAutoCloseable(resource: java.lang.AutoCloseable) {}
fun __jvmByteArrayOutputStream(size: Int): Any = null!!
fun __jvmInputStreamAvailable(stream: java.io.InputStream): Int = 0
fun __jvmInputStreamRead(stream: java.io.InputStream, buffer: ByteArray): Int = 0
fun __jvmInputStreamReader(stream: java.io.InputStream, charset: java.nio.charset.Charset): java.io.InputStreamReader = null!!
fun __jvmReaderRead(reader: java.io.Reader, buffer: CharArray): Int = 0
fun __jvmOutputStreamWrite(stream: Any, buffer: ByteArray, offset: Int, length: Int) {}
fun __jvmOutputStreamToBytes(stream: Any): ByteArray = null!!
fun __jvmCharDigit(character: Char, radix: Int): Int = 0

fun __jvmStringWriter(): Any = null!!
fun __jvmPrintWriter(writer: Any): Any = null!!
fun __jvmPrintStackTrace(error: Throwable, writer: Any) {}
fun __jvmThreadLocalRandom(): Any = null!!
fun __jvmThreadLocalRandomNextInt(random: Any): Int = 0

fun <T> __jvmNewList(): kotlin.collections.MutableList<T> = null!!
fun <T> __jvmNewSet(): kotlin.collections.MutableSet<T> = null!!
fun <K, V> __jvmNewMap(): kotlin.collections.MutableMap<K, V> = null!!
fun <K, V> __jvmCopyMap(map: kotlin.collections.Map<out K, V>): kotlin.collections.MutableMap<K, V> = null!!
fun __jvmMapEntries(map: kotlin.collections.Map<*, *>): kotlin.collections.Set<Any> = null!!
fun __jvmMapEntryKey(entry: Any): Any? = null
fun __jvmMapEntryValue(entry: Any): Any? = null
fun <K, V> __jvmPutAllMap(destination: kotlin.collections.MutableMap<K, V>, source: kotlin.collections.Map<out K, V>) {}
fun <T> __jvmEmptyList(): kotlin.collections.List<T> = null!!
fun <T> __jvmEmptySet(): kotlin.collections.Set<T> = null!!
fun <K, V> __jvmEmptyMap(): kotlin.collections.Map<K, V> = null!!
fun <T> __jvmSingletonList(element: T): kotlin.collections.List<T> = null!!
fun <T> __jvmSingletonSet(element: T): kotlin.collections.Set<T> = null!!
fun <K, V> __jvmSingletonMap(key: K, value: V): kotlin.collections.Map<K, V> = null!!
fun <T> __jvmArrayList(elements: kotlin.Array<out T>): kotlin.collections.List<T> = null!!
fun __jvmPrint(value: Any?) {}
fun __jvmPrintln(value: Any?) {}
fun __jvmNewline() {}

fun __jvmWhitespace(value: Char): Boolean = false
fun __jvmSpaceChar(value: Char): Boolean = false
fun __jvmIsDigit(value: Char): Boolean = false
fun __jvmIsDefined(value: Char): Boolean = false
fun __jvmIsLetter(value: Char): Boolean = false
fun __jvmDirectionality(value: Char): Int = 0
fun __jvmIsUpperCase(value: Char): Boolean = false
fun __jvmIsLowerCase(value: Char): Boolean = false
fun __jvmSubstring(value: String, start: Int, end: Int): String = null!!
fun __jvmRootLocale(): Any = null!!
fun __jvmUppercase(value: String, locale: Any): String = null!!
fun __jvmLowercase(value: String, locale: Any): String = null!!
fun __jvmStringFormat(format: String, args: Array<out Any?>): String = null!!
fun __jvmStringFormatLocale(locale: java.util.Locale?, format: String, args: Array<out Any?>): String = null!!
fun __jvmEqualsIgnoreCase(value: String, other: String?): Boolean = false
fun __jvmCompareToIgnoreCase(value: String, other: String): Int = 0
fun __jvmParseByte(value: String, radix: Int): Byte = null!!
fun __jvmParseShort(value: String, radix: Int): Short = null!!
fun __jvmParseInt(value: String, radix: Int): Int = null!!
fun __jvmParseLong(value: String, radix: Int): Long = null!!
fun __jvmParseFloat(value: String): Float = null!!
fun __jvmParseDouble(value: String): Double = null!!
fun __jvmUpperChar(value: Char): Char = null!!
fun __jvmLowerChar(value: Char): Char = null!!
fun __jvmIsLowerChar(value: Char): Boolean = false
fun __jvmTitleChar(value: Char): Char = null!!
fun __jvmIndexOf(value: String, needle: String, start: Int): Int = 0
fun __jvmLastIndexOf(value: String, needle: String, start: Int): Int = 0
fun __jvmStringRegionMatches(value: String, ignoreCase: Boolean, thisOffset: Int, other: String, otherOffset: Int, length: Int): Boolean = false
fun <T> __jvmSortList(list: kotlin.collections.MutableList<T>) {}
fun __jvmReverseOrder(): Any = null!!
fun <T> __jvmSortListWithComparator(list: kotlin.collections.MutableList<T>, comparator: Any) {}
fun <T> __jvmCopyList(collection: kotlin.collections.Collection<T>): kotlin.collections.MutableList<T> = null!!
fun __jvmAtomicFlag(): Any = null!!
fun __jvmCompareFlag(flag: Any, expected: Boolean, value: Boolean): Boolean = false
fun __jvmMinDouble(first: Double, second: Double): Double = 0.0
fun __jvmMaxDouble(first: Double, second: Double): Double = 0.0
fun __jvmMinFloat(first: Float, second: Float): Float = 0.0f
fun __jvmMaxFloat(first: Float, second: Float): Float = 0.0f
fun __jvmMathAbsDouble(value: Double): Double = 0.0
fun __jvmMathAbsFloat(value: Float): Float = 0.0f
fun __jvmMathAbsInt(value: Int): Int = 0
fun __jvmMathAbsLong(value: Long): Long = 0L
fun __jvmMathAcos(value: Double): Double = 0.0
fun __jvmMathAsin(value: Double): Double = 0.0
fun __jvmMathAtan(value: Double): Double = 0.0
fun __jvmMathAtan2(y: Double, x: Double): Double = 0.0
fun __jvmMathCbrt(value: Double): Double = 0.0
fun __jvmMathCeil(value: Double): Double = 0.0
fun __jvmMathCopySignDouble(value: Double, sign: Double): Double = 0.0
fun __jvmMathCopySignFloat(value: Float, sign: Float): Float = 0.0f
fun __jvmMathCos(value: Double): Double = 0.0
fun __jvmMathCosh(value: Double): Double = 0.0
fun __jvmMathExp(value: Double): Double = 0.0
fun __jvmMathExpm1(value: Double): Double = 0.0
fun __jvmMathFloor(value: Double): Double = 0.0
fun __jvmMathHypot(x: Double, y: Double): Double = 0.0
fun __jvmMathIeeeRemainder(value: Double, divisor: Double): Double = 0.0
fun __jvmMathLog(value: Double): Double = 0.0
fun __jvmMathLog10(value: Double): Double = 0.0
fun __jvmMathLog1p(value: Double): Double = 0.0
fun __jvmMathNextAfter(value: Double, direction: Double): Double = 0.0
fun __jvmMathNextAfterFloat(value: Float, direction: Double): Float = 0.0f
fun __jvmMathNextDownDouble(value: Double): Double = 0.0
fun __jvmMathNextDownFloat(value: Float): Float = 0.0f
fun __jvmMathNextUpDouble(value: Double): Double = 0.0
fun __jvmMathNextUpFloat(value: Float): Float = 0.0f
fun __jvmMathRoundLong(value: Double): Long = 0L
fun __jvmMathRint(value: Double): Double = 0.0
fun __jvmMathSin(value: Double): Double = 0.0
fun __jvmMathSinh(value: Double): Double = 0.0
fun __jvmMathSqrt(value: Double): Double = 0.0
fun __jvmMathTan(value: Double): Double = 0.0
fun __jvmMathTanh(value: Double): Double = 0.0
fun __jvmMathUlpDouble(value: Double): Double = 0.0
fun __jvmMathUlpFloat(value: Float): Float = 0.0f
fun __jvmClassOf(value: Any): Any = null!!
fun __jvmGenericInterfaces(type: Any): Array<Any> = null!!
fun __jvmAtomicReference(value: Any?): Any = null!!
fun __jvmAtomicGet(state: Any): Any? = null
fun __jvmAtomicCAS(state: Any, expected: Any?, value: Any?): Boolean = false
fun __jvmResume(continuation: kotlin.coroutines.Continuation<*>, value: Any?) {}
suspend fun <T> __jvmSuspendCoroutineUninterceptedOrReturn(block: (kotlin.coroutines.Continuation<T>) -> Any?): T = null!!
fun __jvmLatch(count: Int = 1): Any = null!!
fun __jvmCountDown(latch: Any) {}
fun __jvmAwait(latch: Any) {}
fun <T> __jvmResultValue(result: kotlin.Result<T>): Any? = null
fun __jvmLock(): Any = null!!
fun __jvmLockAcquire(lock: Any) {}
fun __jvmLockRelease(lock: Any) {}
fun __jvmAtomicSet(state: Any, value: Any?) {}
fun __jvmPattern(pattern: String, flags: Int): Any = null!!
fun __jvmPatternQuote(text: String): String = null!!
fun __jvmMatcherQuote(text: String): String = null!!
fun __jvmPatternText(pattern: Any): String = null!!
fun __jvmPatternFlags(pattern: Any): Int = 0
fun __jvmMatcher(pattern: Any, input: CharSequence): Any = null!!
fun __jvmMatcherMatches(matcher: Any): Boolean = false
fun __jvmMatcherFind(matcher: Any): Boolean = false
fun __jvmMatcherFindAt(matcher: Any,index: Int): Boolean = false
fun __jvmMatcherLookingAt(matcher: Any): Boolean = false
fun __jvmMatcherRegion(matcher: Any,start: Int, end: Int): Any = null!!
fun __jvmMatcherTransparent(matcher: Any,value: Boolean): Any = null!!
fun __jvmMatcherAnchoring(matcher: Any,value: Boolean): Any = null!!
fun __jvmMatcherReplaceAll(matcher: Any,replacement: String): String = null!!
fun __jvmMatcherReplaceFirst(matcher: Any,replacement: String): String = null!!
fun __jvmMatcherGroupCount(matcher: Any): Int = 0
fun __jvmMatcherGroup(matcher: Any,index: Int): String? = null
fun __jvmMatcherStart(matcher: Any,index: Int): Int = 0
fun __jvmMatcherEnd(matcher: Any,index: Int): Int = 0
fun __jvmMatcherGroupNamed(matcher: Any,name: String): String? = null
fun __jvmMatcherStartNamed(matcher: Any,name: String): Int = 0
fun __jvmMatcherEndNamed(matcher: Any,name: String): Int = 0
fun __jvmUIntString(value: Int): String = null!!
fun __jvmULongString(value: Long): String = null!!
fun __jvmUIntCompare(first: Int, second: Int): Int = 0
fun __jvmULongCompare(first: Long, second: Long): Int = 0
fun __jvmMonitorEnter(lock: Any) {}
fun __jvmMonitorExit(lock: Any) {}
fun __jvmClassName(type: Any): String = null!!
fun __jvmClassSimpleName(type: Any): String = null!!
fun __jvmClassModifiers(type: Any): Int = 0
fun __jvmDeclaredMethods(type: Any): Array<Any> = null!!
fun __jvmPublicMethods(type: Any): Array<Any> = null!!
fun __jvmDeclaredConstructors(type: Any): Array<Any> = null!!
fun __jvmDeclaredClasses(type: Any): Array<Any> = null!!
fun __jvmDeclaredFields(type: Any): Array<Any> = null!!
fun __jvmClassLoader(type: Any): Any? = null
fun __jvmClassSuperclass(type: Any): Any? = null
fun __jvmClassGenericSuperclass(type: Any): Any? = null
fun __jvmClassInterfaces(type: Any): Array<Any> = null!!
fun __jvmClassIsInterface(type: Any): Boolean = false
fun __jvmClassIsAnnotation(type: Any): Boolean = false
fun __jvmClassIsPrimitive(type: Any): Boolean = false
fun __jvmClassIsArray(type: Any): Boolean = false
fun __jvmClassIsLocal(type: Any): Boolean = false
fun __jvmClassIsAnonymous(type: Any): Boolean = false
fun __jvmClassInstance(type: Any, value: Any?): Boolean = false
fun __jvmParameterizedTypeRawType(type: Any): Any = null!!
fun __jvmParameterizedTypeArguments(type: Any): Array<Any> = null!!
fun __jvmTypeVariableName(type: Any): String = ""
fun __jvmTypeVariableBounds(type: Any): Array<Any> = null!!
fun __jvmWildcardUpperBounds(type: Any): Array<Any> = null!!
fun __jvmWildcardLowerBounds(type: Any): Array<Any> = null!!
fun __jvmGenericArrayComponentType(type: Any): Any = null!!
fun __jvmLoadClass(name: String, initialize: Boolean, loader: Any?): Any = null!!
fun __jvmClassAnnotation(type: Any, annotationType: Any): Annotation? = null
fun __jvmAnnotations(element: Any): Array<Annotation> = null!!
fun __jvmAnnotationsByType(element: Any, type: Any): Array<Annotation> = null!!
fun __jvmMethodName(method: Any): String = null!!
fun __jvmMethodReturn(method: Any): Any = null!!
fun __jvmMethodDefault(method: Any): Any? = null
fun __jvmMethodInvoke(method: Any, receiver: Any?, arguments: Array<Any?>): Any? = null
fun __jvmExecutableParams(method: Any): Array<Any> = null!!
fun __jvmExecutableParamAnnotations(method: Any): Array<Array<Annotation>> = null!!
fun __jvmExecutableModifiers(method: Any): Int = 0
fun __jvmExecutableSynthetic(method: Any): Boolean = false
fun __jvmConstructorInvoke(constructor: Any, arguments: Array<Any?>): Any = null!!
fun __jvmSetAccessible(element: Any, accessible: Boolean): Unit {}
fun __jvmInvocationCause(exception: Any): Throwable? = null
fun __jvmFieldName(field: Any): String = null!!
fun __jvmFieldGet(field: Any, receiver: Any?): Any? = null
fun __jvmFieldSet(field: Any, receiver: Any?, value: Any?): Unit {}
fun __jvmFieldModifiers(field: Any): Int = 0
fun __jvmRepeatableContainer(annotation: Any): Any = null!!
fun __jvmAnnotationType(annotation: Annotation): Any = null!!
fun __jvmComponentType(type: Any): Any = null!!
fun __jvmNewStackTraceElement(type: String, method: String, file: String, line: Int): java.lang.StackTraceElement = null!!
fun __jvmProxy(loader: Any?, types: Array<java.lang.Class<*>>, handler: java.lang.reflect.InvocationHandler): Any = null!!
fun __jvmDeepEquals(first: Any?, second: Any?): Boolean = false
fun __jvmDeepHash(values: Array<Any?>): Int = 0
fun __jvmDeepString(values: Array<Any?>): String = null!!
fun <T> __jvmCopyArray(array: Array<T>, size: Int): Array<T> = null!!
fun __jvmUtf8String(bytes: ByteArray, charset: String): String = null!!
fun __jvmUtf8Bytes(value: String, charset: String): ByteArray = null!!
fun __jvmMalformedInputException(inputLength: Int): Throwable = null!!
fun <T> __jvmUnmodifiableSet(value: Set<T>): Set<T> = null!!
fun __jvmUIntDivide(first: Int, second: Int): Int = 0
fun __jvmUIntRemainder(first: Int, second: Int): Int = 0
fun __jvmULongDivide(first: Long, second: Long): Long = 0
fun __jvmULongRemainder(first: Long, second: Long): Long = 0
fun __jvmULongStringRadix(value: Long, radix: Int): String = null!!
fun <E: Enum<E>> __jvmEnumEntries(entries: Array<E>): kotlin.enums.EnumEntries<E> = null!!
fun __jvmArrayCopy(source: Any?, sourceIndex: Int, target: Any?, targetIndex: Int, count: Int) {}

fun <T> __jvmNewArrayList(): java.util.ArrayList<T> = null!!

fun <T> __jvmAddAllCollection(destination: kotlin.collections.MutableCollection<in T>, source: kotlin.collections.Collection<T>): Boolean = null!!
fun __jvmRemoveAllCollection(destination: kotlin.collections.Collection<*>, source: kotlin.collections.Collection<*>): Boolean = null!!
fun __jvmListModified(list: java.util.AbstractList<*>) {}
fun <T> __jvmCopySet(collection: kotlin.collections.Collection<T>): kotlin.collections.MutableSet<T> = null!!
fun __jvmArrayCapacityError(): Throwable = null!!

fun __jvmPowDouble(base: Double, exponent: Double): Double = 0.0
fun <T> __jvmNewListCapacity(capacity: Int): MutableList<T> = null!!
fun <T> __jvmNewSetCapacity(capacity: Int): MutableSet<T> = null!!
fun <K, V> __jvmNewMapCapacity(capacity: Int): MutableMap<K, V> = null!!
fun <K, V> __jvmNewHashMapCapacity(capacity: Int): java.util.HashMap<K, V> = null!!
fun <T> __jvmListAdd(list: MutableList<T>, index: Int, element: T) {}
fun <T> __jvmListAddAll(list: MutableList<T>, index: Int, elements: Collection<T>): Boolean = false
fun <T> __jvmListIterator(list: MutableList<T>, index: Int): java.util.ListIterator<T> = null!!
fun <T> __jvmListSubList(list: MutableList<T>, fromIndex: Int, toIndex: Int): MutableList<T> = null!!
fun <T> __jvmCollectionRemove(collection: Collection<T>, element: T): Boolean = false
fun <T> __jvmCollectionClear(collection: Collection<T>) {}
fun <T> __jvmCollectionAddAll(collection: Collection<T>, elements: Collection<T>): Boolean = false
fun <T> __jvmCollectionRemoveAll(collection: Collection<T>, elements: Collection<T>): Boolean = false
fun <T> __jvmCollectionRetainAll(collection: Collection<T>, elements: Collection<T>): Boolean = false
fun <K, V> __jvmMapPutAll(map: MutableMap<K, V>, values: Map<out K, V>) {}
fun __jvmBuilderSerializationFailure(message: String): Throwable = null!!
fun __jvmBuilderConcurrentModificationFailure(message: String?): Throwable = null!!
