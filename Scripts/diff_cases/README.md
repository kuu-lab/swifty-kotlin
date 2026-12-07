# diff_kotlinc regression cases

Run all cases:

```bash
bash Scripts/diff_kotlinc.sh Scripts/diff_cases
```

Run with additional kotlinx classpath (for `Flow`-related cases).  
`diff_kotlinc.sh` now auto-downloads `kotlinx-coroutines-core-jvm` when it detects coroutine imports and no `--kotlinc-classpath` is provided.

```bash
bash Scripts/diff_kotlinc.sh \
  --kotlinc-classpath "/path/to/kotlinx-coroutines-core-jvm.jar" \
  Scripts/diff_cases/flow_cold.kt
```

Cases whose stdout oracle is a sidecar file use
`// DIFF_CANDIDATE_ONLY_EXPECTED_OUTPUT: <name>.expected.stdout` and run in
the regular `diff_kotlinc.sh` lane without a JVM reference.

Cases marked `// CANDIDATE-ONLY` pin candidate compile diagnostics via a
`<name>.expected.stderr` sidecar instead; the `diff_kotlinc.sh` lane has no
compile-failure oracle and excludes them. Run them with
`bash Scripts/run_candidate_only.sh <file-or-dir>` (`.expected.stdout`
sidecars are also accepted there).

Cases:

The list below is representative rather than exhaustive. The runner discovers
all `*.kt` files under `Scripts/diff_cases` automatically.

Internal stdlib cases that require bundled Kotlin sources use
`// DIFF_CANDIDATE_ONLY_FROM_SOURCE: <reason>` with a `<name>.expected` sidecar
or ordered `// EXPECT-STDOUT: <line>` directives. `diff_kotlinc.sh` executes
these cases automatically in serial or parallel file and directory runs, with
`--stdlib-from-source`. Source-only selections skip JVM discovery, reference
warm-up, and precompiled artifact setup. A single case can also be run with
`bash Scripts/diff_kotlinc.sh --candidate-only path/to/case.kt`. Failure reports
retain the stdout diff, KIR, crash diagnostics, and a reproduction script.

### Swift execution-matrix cases

A plain executable regression that only needs to compile and run through the
SwiftPM test driver can opt into `DiffCaseExecutionTests` with one header line:

```kotlin
// KSWIFTK_EXECUTION_TEST: module=MyRegression artifact=shared
```

The runner reads the sibling `<name>.swift-test.expected` file, then
`<name>.expected` (or a file named by `expected=<relative-path>`; ordered
`EXPECT-STDOUT:` / `DIFF_EXPECT_STDOUT:` lines are a fallback) and compares
exact stdout. Prefer `.swift-test.expected` for new cases: a plain `.expected`
file also enrolls the case in `run_candidate_only.sh` directory sweeps. By
default the runner covers the bundled-source and precompiled-artifact stdlib
surfaces at O0 and O2. Keys:

- `module=<name>`: module name (default: sanitized case basename)
- `surfaces=source,artifact` and `opt=O0,O2`: Cartesian matrix
- `configs=source:O0,artifact:O2`: explicit matrix, instead of `surfaces`/`opt`
- `artifact=shared|fresh`: shared test cache or freshly built in-process `.kklib` (default `shared`)
- `timeout=<seconds>`: executable timeout (default `10`)
- `stderr=any`: allow nonempty stderr (default: stderr must be empty)

For local iteration, select a subset with comma-separated environment variables:
`KSWIFTK_EXECUTION_TEST_CASES` (case-path substrings),
`KSWIFTK_EXECUTION_TEST_SURFACES=source,artifact`, and
`KSWIFTK_EXECUTION_TEST_OPTIMIZATIONS=O0,O2`. Bundled-source invocations are
distributed deterministically across eight `DiffCaseExecutionTests<N>` suites
so the existing CI suite sharding still spreads that execution matrix across
jobs. Precompiled-artifact invocations stay on `StdlibArtifactRegressionTests`,
preserving the existing single CI shard owner and avoiding one shared/fresh
`.kklib` build per SwiftPM shard.

- `hello.kt`: minimal executable smoke case
- `control_when.kt`: `when` with value subject (`Int`)
- `boolean_when.kt`: `when` with `Boolean` subject
- `when_statement_no_else.kt`: subject-less `when` used as a statement (value discarded) without an `else` branch — exhaustiveness is not required in statement position
- `if_expr.kt`: expression-body `if` function
- `named_default.kt`: named argument + default parameter補完
- `extension_receiver.kt`: extension receiver 呼び出しと `this` 束縛
- `context_receivers.kt`: context receiver 宣言と implicit receiver 解決
- `nullable_receiver_ext.kt`: nullable receiver 拡張（`fun T?.foo()`）の直接呼び出しと優先順位 parity（出力は `1/0` 比較）
- `local_var.kt`: block 内 local `val` 宣言と参照
- `local_assign.kt`: block 内 local `var` 再代入
- `kuu_2437_uninitialized_local_block.kt`: 未初期化 `var` の次行にある単独ブロックと trailing lambda の境界 parity（KUU-2437）
- `loop_basic.kt`: `while` / `do-while` の制御フローと `break` の基本実行
- `array_index.kt`: `IntArray` の index read/write と算術
- `overload.kt`: overload resolution by parameter type
- `string_concat.kt`: string `+` lowering via runtime concat helper
- `val_reassign_error.kt`: local `val` 再代入の compile-error parity
- `zero_null_print.kt`: `println(0)` と `println(null)` の表示分離
- `type_error.kt`: compile-error parity case
- `type_constraints.kt`: type parameter upper bounds and `where` clause parity
- `elvis_generic_call_expected_type.kt`: generic member-call inference on the Elvis left, covering the pinned JetBrains reproducer plus explicit-type-argument and direct-return controls (KUU-2406)
- `invoke_operator.kt`: `operator fun invoke` による `obj(args)` 呼び出し（top-level property / object / 式結果）
- `char_escape.kt`: Char escape / Unicode escape の runtime parity（`'\n'`, `'\t'`, `'\\'`, `'\u0041'`）
- `char_get_error.kt`: `Char.get(Int)` 呼び出しの compile-error parity（kotlinc では未解決参照）
- `nothing_return_throw.kt`: `Nothing` 分岐の parity（`if` 内 `throw` / `return` による分岐合流）
- `intersection_definitely_non_null.kt`: `T & Any`（definitely non-null）での通常呼び出しと safe-call の parity
- `star_projection.kt`: use-site star projection（`Box<*>`）の型解決 parity
- `generic_typealias.kt`: 循環 typealias（`A = B`, `B = A`）の compile-error parity
- `cast_operators.kt`: `as` / `as?` キャストと null 結果の parity
- `reified_generics.kt`: `reified` inline 関数の `is` / `as` / `as?` / `T::class` と bounded type parameter の parity
- `enum_values_reified_noinline_lambda.kt`: inline `Choice<T>` factory の noinline lambda 内 `enumValues<T>()` の materialization parity
- `enum_values_for_in_constructor_property.kt`: `values()` を for-in 反復した enum のコンストラクタプロパティ取得 parity（KUU-2336）
- `is_type_check.kt`: `is` / `!is` と `&&` / `||` の smart-cast 伝播 parity
- `is_type_check_non_reified_error.kt`: non-reified 型パラメータへの `is` チェック compile-error parity
- `try_expression.kt`: `try` 式（multi-catch / partial catch / `finally` 実行順）の parity
- `interface_default_method.kt`: interface default method（body あり fun）の default 実装呼び出しと concrete override の共存 parity
- `abstract_class.kt`: abstract class / abstract member の制約と override 強制（abstract fun, multi-level inheritance chain）
- `tailrec_fun.kt`: `tailrec` 関数の再帰実行 parity
- `tailrec_wrapped_calls.kt`: inline `run`、括弧、infix / extension 呼び出し、ローカル関数内の末尾再帰を 100 万回実行する parity（KUU-2900）
- `kuu_3686_tailrec_extension_stack_safety.kt`: 関数型引数を持つジェネリック拡張関数の末尾再帰を 20 万回実行する parity（KUU-3686）
- `collection_builders.kt`: `buildString` / `buildList` / `buildSet` / `buildMap` DSL builder の正常系 parity
- `ksp950_build_family.kt`: KSP-950 の capacity、重複排除・キー上書き、負capacity、read-only返却、例外伝播 parity
- `builder_dsl_invalid_arg.kt`: builder への不正引数（非 lambda）を compile error として扱う parity
- `builder_dsl_shadowing.kt`: user-defined `buildString` / `buildList` / `buildMap` が DSL 特別扱いに奪われないことの parity
- `value_classes.kt`: `@JvmInline` / `inline class` / `value class` の value class 基本動作 parity
- `mock_objects.kt`: mock / spy パターン（stubbing, verification, any/eq matcher）の parity
- `comparator_basic.kt`: Comparator 合成（compareBy / compareByDescending / thenBy / thenByDescending / thenComparator / nullsFirst / nullsLast / naturalOrder / reverseOrder / reversed）の parity
- `comparator_comparing_int.kt`: `Comparator.comparingInt` のコンパイル、整数境界を含む比較結果、同値キー、selector の評価回数の JVM parity（KUU-2226）
- `java_util_collections_sort_list_parameter.kt`: `Collections.sort` が read-only 宣言の `List<T>` を受け取り、可変 backing をソートし、read-only 実体では `UnsupportedOperationException` を保つ parity（KUU-3422）
- `java_util_stream_single_use.kt`: `IntStream.boxed()` / `mapToObj()` から generic `Stream` を一度だけ使えること、中間・終端処理後の再使用で `IllegalStateException` になることの parity（KUU-3644）
- `sequence_lazy.kt`: `Sequence<T>` lazy evaluation chain（`asSequence` → `map` → `filter` → `toList`）の parity
- `stdlib_collection_hof.kt`: collection HOF（map/filter/flatMap/fold/reduce/any/all/none/groupBy/groupingBy.fold/sortedBy/find/count/first/last）と capture lambda の parity
- `stdlib_kotlin_collections_n_check.kt`: `@PublishedApi internal` collection overflow checks; candidate-only expected-output coverage for negative, zero, positive, and boundary `Int` values
- `array_require_no_nulls.kt`: `Array<T?>.requireNoNulls()` の parity
- `kuu_3627_unsigned_array_hofs.kt`: `ULongArray` / `UByteArray` / `UShortArray` の `max` / `min` / `maxOrNull` / `minOrNull` / `indexOf` / `forEachIndexed` parity（KUU-3627）
- `list_binary_search_by.kt`: `List.binarySearchBy(key, fromIndex, toIndex, selector)` の parity
- `stdlib_string_ops.kt`: String stdlib parity（`trim/split/replace/startsWith/endsWith/contains/toInt/toDouble/format/substring/lowercase/uppercase/toIntOrNull/toDoubleOrNull/indexOf/lastIndexOf/padStart/padEnd/repeat/reversed/toList/toCharArray/drop/take/dropLast/takeLast`）
- `string_decode_to_string.kt`: `ByteArray.decodeToString` UTF-8, range, strict malformed input, and bounds parity
- `string_decode_to_string_jvm.kt`: JVM `ByteArray.decodeToString()` parity for ASCII, multibyte UTF-8, empty arrays, and malformed-input replacement
- `symmetric_crypto.kt`: `Cipher` / `SecretKeySpec` / `IvParameterSpec` parity across AES/DES/3DES, ECB/CBC/CFB/OFB/CTR, PKCS5Padding/NoPadding
- `digital_signature.kt`: `Signature` / `CertificateFactory` / `CertPathValidator` parity for signing and certificate validation
- `parallel_processing.kt`: `Dispatchers.Default` 上での並列 `async` / `awaitAll` を使った並列処理 parity
- `flow_cold.kt`: `Flow<T>` cold stream chain（`flow { emit(...) }.map { ... }.collect { ... }`）の parity（kotlinx classpath 必須）
- `stdlib_kotlin_concurrent_AtomicIntArray_n_n.kt`: Kotlin/Native-only `AtomicIntArray` constructor and copied-array behavior, checked by the candidate-only runner against its `.expected` output
- `native_pointer_array_accessors.kt`: Kotlin/Native `ByteArray` signed, unsigned, and primitive `get*At` / `set*At` APIs, checked against exact candidate-only stdout
- `state_flow_kotlin.kt`: `MutableStateFlow` / `StateFlow` / `Flow.stateIn` / `Flow.shareIn` の bundled Kotlin source 実行 parity（JVM の `stateIn` / `shareIn` シグネチャと意図的に異なるため、`DIFF_CANDIDATE_ONLY_EXPECTED_OUTPUT` で `.expected.stdout` と照合）
- `jdbc_basic.kt`: SQLite in-memory JDBC の基本操作を `jdbc_basic.expected` と照合する candidate-only output coverage（JVM kotlinc を起動しない）
- `connection_validation.kt`: JDBC façade が提供する API を除き、残る JVM `Thread` API の未実装について kswiftc の compile diagnostics を `connection_validation.expected.stderr` と照合する candidate-only coverage（JVM kotlinc を起動しない）
- `transaction_management.kt`: JDBC façade に未実装のトランザクション API 呼び出しが出す `kswiftc` compile diagnostics を `transaction_management.expected.stderr` と照合する candidate-only coverage（JVM kotlinc を起動しない）
- `resultset_complete.kt`: JDBC façade に未実装の `ResultSet` / `ResultSetMetaData` 呼び出しに対する candidate-only コンパイル診断を `resultset_complete.expected.stderr` と比較する（JVM kotlinc を起動しない）
- `mutex_basic.kt`: `Mutex` の基本ロック、`tryLock`、`withLock` の parity（kotlinx classpath 必須）
- `semaphore_basic.kt`: `Semaphore` の permit 管理、`tryAcquire`、`acquire` / `release` の parity（kotlinx classpath 必須）
- `deprecated_error.kt`: `@Deprecated(level = DeprecationLevel.ERROR)` 呼び出しの compile-error parity
- `property_based_test.kt`: seeded samples, shrinking, statistics report を持つ property-based style parity
- `assertions.kt`: stdlib `assert(...)` / `assert(...) { ... }` の基本 parity
- `assert_disabled_default.kt`: `kotlin.assert` が既定無効（JVM `-ea` 無し既定）でも条件式は評価されるが lazyMessage と throw は走らない parity（KUU-2751）
- `uuid_put_uuid.kt`: `java.nio.ByteBuffer.putUuid(index, uuid)` / `ByteBuffer.getUuid(index)` の round-trip と offset 書き込み parity（STDLIB-UUID-FN-002）
- `java_nio_files.kt`: 管理下 fixture の `Files.readAllBytes`、`Paths.get` の相対パス・複数セグメント、IOException 捕捉の parity（KUU-2015）。空・バイナリ file と source / fresh `.kklib` × O0/O2 は `testJavaNioFilesAcrossSourceAndFreshLibrary` がカバーする。
- `java_nio_bytebuffer_typed.kt`: `ByteBuffer` の型付き相対・絶対 get/put、BIG_ENDIAN/LITTLE_ENDIAN、型付き値の round-trip parity（KUU-3064）。source / fresh `.kklib` × O0/O2 は `testJavaNioByteBufferTypedAccessorsAcrossSourceAndFreshLibrary` がカバーする。
- `member_compound_assign.kt`: 明示的レシーバ経由のフィールド複合代入・インクリメント/デクリメント（`obj.field += x` / `obj.field++` / `obj.field--`、暗黙 `this` 経由・ネストレシーバ・関数引数レシーバ・レシーバ式の単一評価）の parity
- `member_compound_assign_evaluation_order.kt`: 明示レシーバのプロパティ複合代入が RHS より前に更新前の値を読み、RHS による同一プロパティ変更を受けないこと（通常フィールド・custom accessor・virtual accessor の順序）を確認
- `val_member_compound_assign_error.kt`: 明示的レシーバ経由の `val` フィールドへの複合代入（`obj.field += x`）が compile error になる parity
- `custom_getter_setter_var.kt`: KUU-595 の `var` に custom getter と setter を同居させた場合も、読み取りが getter を呼び、setter と対称な計算値を返す parity
- `custom_getter_field_access.kt`: カスタム getter のみを持つプロパティ（`set(value) {}` ブロック無し）の通常初期化子、および getter 本体内での `field = ...` 書き込み（lazy caching パターン）が実インスタンスストレージに反映される parity
- `class_body_property_init.kt`: クラス本体で宣言されたストアドプロパティのインライン初期化子（`var a: Int = 10` の形）が実際に per-instance field へ書き込まれ、読み出せることの parity。primary constructor パラメータ併存クラス・型無注釈プロパティ・`object` singleton・`init` ブロックと交互配置された複数プロパティの組み合わせをカバー
- `unreachable_uninitialized_property.kt`: `TODO()` / `throw` で初期化列が正常終了しない場合に、到達不能な未初期化 property が構築要件として誤拒否されないことを検証（KUU-2439 / KT-44496）
- `class_property_compound_assign.kt`: クラスインスタンスの自プロパティに対する複合代入（`+=`/`-=`/`*=`/後置`++`）が implicit `this` 経由でメソッド・`init` ブロックから正しくインスタンスフィールドを更新する parity
- `array_for_loop.kt`: `for (x in array)` による ByteArray / IntArray / `Array<String>` の直接イテレーション（DEBT-KIR-005）、空配列での 0 回実行、`continue`/`break` との組み合わせの parity
- `class_and_function_same_name.kt`: クラスと同名のトップレベル関数の共存（`class Point` + `fun Point(value: Int)` / `fun Point(pair: Pair<Int, Int>)`、kotlin-stdlib の `Random(seed)` ファクトリ関数と同型パターン）と、コンストラクタ・関数オーバーロードを跨いだ引数型による呼び出し解決の parity（KSP-CAP-006）
- `random_xorwow_parity.kt`: `Random(seed)` の Int/Long factory、XorWow の warm-up、`nextInt`/`nextInt(until)`/`nextLong`/`nextBits`/`nextDouble` の固定 seed ビット列 parity（KSP-685）
- `object_literal_local_capture.kt`: object 式のメンバ関数本体からの外側ローカル変数/パラメータキャプチャ（KSP-CAP-001）。`val` パラメータ・`var` local の複数回呼び出しをまたぐミューテーション・自プロパティによる同名 outer local の shadowing・関数型パラメータ（`() -> Int`）キャプチャの parity
- `object_literal_nested_inner_class.kt`: object 式内の `inner class` を前方宣言の前後どちらでも使い、その primary-constructor property を読み取る parity。通常の object property と named class の対照ケースも含む（KUU-2230）
- `local_class_inherited_capture.kt`: local base の captured outer local を local subclass の生成時に初期化し、複数段継承・derived 自身の capture・同名 property の shadowing でも保持する KUU-2272 parity。継承なし local class と top-level base の対照も含む
- `object_literal_primary_constructor_property_capture.kt`: object 式のメンバ関数本体から、外側クラスの primary constructor の immutable property を読むキャプチャ（BUG-243）の parity
- `contextual_keyword_parameter_names.kt`: コンストラクタ/関数パラメータ名が `inner`/`sealed`/`operator`/`override`/`vararg` 等の modifier keyword と一致する場合の parity。これらは modifier 位置以外では通常の識別子として有効だが、パーサーがパラメータごと無条件に drop していたバグの回帰
- `vararg_explicit_type_arg_upcast.kt`: 明示的型引数（`mapOf<Any?, Number?>(...)` 等）を伴う vararg 呼び出しで、各要素の実際の型が型引数への upcast を要する場合の parity。型変数の等価制約（明示的型引数由来）を他の下限/上限境界と同じ lub/glb プールに混在させていたため、`Int`/`Nothing?` 等の下限が絡むと lub が `Any?` に暴走し `Conflicting bounds` を誤検出していたバグの回帰

- `callsinplace_definite_assignment.kt`: `contract { callsInPlace(block, InvocationKind.EXACTLY_ONCE / AT_LEAST_ONCE) }` を持つ呼び出し（自作関数、および `run`/`with`/`let`/`apply`/`also`）のラムダ引数内で行う outer `var` への代入を、呼び出し元の definite assignment 解析が初期化済みとして扱う parity
- `stdlib_kotlin_concurrent_AtomicInt_AtomicInt_n.kt`: Kotlin/Native 専用 `kotlin.concurrent.AtomicInt` の candidate-only runtime parity。`DIFF_CANDIDATE_ONLY` 指定ケースは sibling `.expected` と stdout を照合し、通常の diff harness でも JVM reference を呼ばずに実行する
- `stdlib_kotlin_concurrent_AtomicLong_AtomicLong_n.kt`: Kotlin/Native 専用 `kotlin.concurrent.AtomicLong` の compare-and-exchange、算術更新、value 読み書き、文字列表現を candidate-only stdout と sibling `.expected` で検証する
- `stdlib_kotlin_native_IncorrectDereferenceException_n_n.kt`: Kotlin/Native 専用 `IncorrectDereferenceException` のコンストラクタ、message、例外階層判定、throw/catch 順序を candidate-only の stdout と sibling sidecar で検証する
- `stdlib_kotlin_concurrent_AtomicReference_AtomicReference_n.kt`: Kotlin/Native 専用 `kotlin.concurrent.AtomicReference` の compare-and-exchange、get-and-set、value access、`toString()` を candidate-only stdout sidecar と照合する
- `stdlib_kotlin_native_Platform_Platform_n.kt`: Kotlin/Native 専用 `kotlin.native.Platform` API の candidate-only runtime coverage。各プロパティの読出し、enum の安定性、2 つの mutable property の書き戻し、available processor 数を `.expected.stdout` と照合する

The set intentionally includes both successful programs and compile-error cases.

Run a candidate-only case directly, without kotlinc or Java:

```bash
bash Scripts/diff_kotlinc.sh --candidate-only Scripts/diff_cases/stdlib_kotlin_concurrent_AtomicInt_AtomicInt_n.kt
```

The expected stdout is stored beside the case as `.expected`. In a regular diff run, `// DIFF_CANDIDATE_ONLY` automatically selects this path.
