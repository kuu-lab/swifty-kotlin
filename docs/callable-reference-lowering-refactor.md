# Callable reference lowering refactor ledger

`Sources/CompilerCore/KIR/LambdaLowerer+CallableReference.swift`（2,524 行）の `lowerCallableRefExpr`（533〜1759 行、約 1,230 行）を、次の 2 段階で分解するための台帳。

1. **ThunkBuilder**：ラッパー関数（`KIRFunction`）の合成をまとめる。挙動は変えず、KIR の完全一致で確かめる。
2. **`CallableRefLoweringPlan`**：判定を enum にまとめ、本体を `switch` にする。

調査時点は master `cf9d0b7cf1`（2026-12-19）。行番号はこのコミット時点のもの。

> 進め方のルール
> - 全 PR が同じファイルを触る。そのため **1 本ずつ直列に進め、前の PR のブランチを base にした stacked PR として次の PR のセッションを起動する**（PR1a→PR1b→PR1c→PR2→…。各 PR の base は直前の PR のブランチ。PR1a だけは master が base）。
> - §7 のバグ B1〜B5 は、refactor の stack の上に、修正用の別 PR として積む。
> - リファクタの途中で見つけたバグは、同じ PR では直さない。§7 に書き足し、別の PR にする。直すときは、修正前に落ちて修正後に通るテストを付ける。
> - `CallTypeChecker+CollectionMemberFallbackBinding.swift` と `Driver/JVMClasspathIndex.swift` は別の取り組みが扱っているので触らない。

---

## 1. 関数全体の構造（フェーズ）

| フェーズ | 行 | 内容 | 副作用 |
|---|---|---|---|
| A 早期分岐 | 546–607 | funInterface コンストラクタ参照、primitive の単項演算子、primitive の二項演算子、`Any.toString` | A1 は **if 条件の中で** lowering する（失敗すれば次へ進む） |
| B 判定材料 | 608–712 | `isUnbound`、`targetSymbol`、binding の合成、各種 Bool | なし（純粋） |
| C キャプチャ | 713–911 | receiver キャプチャを決める 7 段の else-if、ローカル関数キャプチャの前置、context パラメータのキャプチャ | **あり**：`driver.lowerExpr`、`captureValueExpr`、`resolveOuterChainValue`、`emitObjectLazyInitGuardIfNeeded`、`materializeFunctionValueArgument` |
| D KProperty | 913–939 | KProperty ラッパーのオブジェクト（`lowerPropertyReferenceWrapperValue`）。nil なら次へ進む | あり |
| E 呼び出し先 | 941–1011 | 仮想関数参照の thunk、reified thunk（**`&captureArguments` を書き換える**）、property accessor を呼び出し先にする | あり |
| F SAM | 1013–1059 | SAM 変換。adapter を作るか直接呼ぶかを選び、`lowerCallableRefSamWrapperValue` を呼ぶ。nil なら次へ進む | あり |
| G ラッパー判定 | 1061–1132 | `needsHOFWrapper`、string-return 系 2 つ、`needsInlineWrapper`、`isConstructorTarget` | なし（純粋。ただし AST を走査する） |
| H ラッパー合成 | 1134–1549 | 7 種類の else-if（§3） | あり（KIRFunction を作る） |
| I 後処理 | 1551–1758 | `registerCallableValue`、HOF なら型タグを付けて return、`materializeEscapingCallableValue`、adapter の identity か、型タグと reflection の登録 | あり |

**Plan を純粋関数 1 つにまとめられない理由**：G の判定は C と E の結果に依存している。`needsHOFWrapper` は `reifiedThunk == nil` に、string-return 系は `captureArguments.isEmpty` に依存する。一方、C と E は命令を出し、arena に式を足す。したがって Plan は **2 段**に分ける（§4）。

## 2. 判定に使っているフラグの一覧

区分：**S** は Sema の bindings をそのまま読むもの。**L** は lowering 側で判定し直しているもの。**D** は前の結果から導いているもの。

| フラグ／値 | 行 | 条件 | 区分 | 備考 |
|---|---|---|---|---|
| funInterfaceCtor | 546 | `!isSamConversion` かつ識別子が `fun interface` かつ `samInterfaceType`／`samUnderlyingFunctionType` がある | S＋L | 条件の中で lowering する |
| `primitiveUnaryOperatorCallableRef` | 571 | binding がある | S | |
| `primitiveOperatorCallableRef` | 584 | binding がある | S | |
| `isAnyToStringCallableRef` | 597 | binding がある | S | |
| `isUnbound` | 608 | `isUnboundCallableRef` | S | |
| `targetSymbol` | 609 | `resolveCallableRefTargetSymbol` | L | |
| `referenceFunctionType` | 616 | `(samUnderlyingFunctionType ?? boundType)` を FunctionType として取り出す | D | **同じ式が 969 行（`reifiedFunctionType`）と 1139 行にもある** |
| `receiverType` | 621 | unbound なら fnType の receiver か先頭パラメータ、bound なら receiver 式の型 | D | `needsPrimitiveToStringAdapter` でしか使っていない |
| `needsPrimitiveToStringAdapter` | 624 | target の externalLinkName が `kk_any_member_to_string`、かつ receiver が Boolean／Char／Float／Double／Long／ULong | **L** | binding を `isCallableReferenceAdapter=true` に作り直している（636–651）。PR3 で Sema に移す候補 |
| `callableReferenceBinding` | 636 | 上の条件なら作り直した binding、そうでなければ Sema の binding | D | |
| `isAdaptedCallableReference` | 663 | adapter であり、context なしで mapping がパラメータと 1 対 1 ではない | **L** | 1622 行で `hidesKCallable` と OR している。Sema が 1 つの値として記録すべき |
| `requiresCallableReferenceAdapter` | 676 | `binding.isCallableReferenceAdapter` | S/D | 1019 行と 1138 行でも同じ判定を書き直している |
| `isInnerConstructorTarget` | 677 | target がコンストラクタで、親クラスが inner | L | `lowerCallableReferenceAdapter` の 82 行でも同じ計算をしている |
| `isSingletonOwnedPropertyRef` | 705 | propertyRef で、親が `.object` | L | KSP-505 |
| `extensionPropertyFunctionType` | 728 | propertyRef で、拡張プロパティの receiver が関数型 | L | |
| `captureArguments` | 713–911 | §2.1 | L（副作用あり） | |
| `callTargetSymbol`／`Name` | 950–1011 | virtual thunk → accessor → reified の順に上書きする | L（副作用あり） | |
| `reifiedThunk` | 976 | adapter ではなく、target に reified 型引数がある | L（副作用あり） | `captures` を書き換える |
| `isCollectionHOFReference` | 1066 | `isCollectionHOFLambdaExpr` | S | |
| `needsHOFWrapper` | 1067 | 上の値が true で、かつ `reifiedThunk == nil` | D | |
| `needsFunctionValueStringReturnWrapper` | 1072 | functionRef で、captures が空で、戻り値が `stringStruct` | D | |
| `needsTopLevelStringReturnWrapper` | 1083 | **上の条件に「top-level プロパティの初期化子である」を足しただけ** | D | §2.2 |
| `needsInlineWrapper` | 1095 | imported inline であるか、**AST の funDecl を `declSymbols.first(where:)` で O(n) 走査して** auto-inline かどうかを判定する | **L（AST）** | PR3 で Sema に移す候補 |
| `isConstructorTarget` | 1132 | `callTargetSymbol` がコンストラクタ | L | |
| `callableRefKind(for:)` | 13 か所 | | S | 先頭で 1 回だけ読めばよい |

### 2.1 receiver キャプチャを決める 7 段の else-if（714–876）

| # | 条件 | キャプチャするもの |
|---|---|---|
| C1 | `receiverExpr` があり、bound で、target がコンストラクタではない（adapter か inner コンストラクタなら例外的に可） | 構文上の receiver を lowering した値。拡張プロパティの receiver が関数型なら関数値に実体化する。singleton なら追加しない |
| C2 | bound で inner コンストラクタ | outer クラスの値 |
| C3 | bound で、singleton ではなく、`implicitReceiverOuterReceiver` がある | その値 |
| C4 | bound で、singleton ではなく、propertyRef で、親が capture 可能なクラスで、暗黙 receiver が一致する | 暗黙 receiver（KSP-496） |
| C5 | bound で、singleton ではなく、propertyRef で、`implicitReceiverMemberReceiverType` がある | outer チェーンをたどった値 |
| C6 | `implicitReceiverMemberNames` があり、暗黙 receiver の型が宣言された receiver のサブタイプ | 暗黙 receiver（**`!isUnbound` を見ていない**） |
| C7 | bound で、dispatchReceiver が `.object` | object のインスタンス（KUU-4364。lazy init のガードを出す） |

この後、ローカル関数のキャプチャを**前に**足し（888 行）、context パラメータのキャプチャを**後ろに**足す（894 行）。

### 2.2 統合できる重複フラグ（KIR は変わらない）

`needsTopLevelStringReturnWrapper` が成り立つなら、必ず `needsFunctionValueStringReturnWrapper` も成り立つ（条件が厳密に包含されている）。そのため 1339 行の `needsHOF || needsInline || needsTopLevel || needsFunctionValueString` の中で、`needsTopLevel` は冗長になる。残る効果は、1343 行で callable の名前を `kk_top_level_string_callable_ref_<N>` にすることだけ。**2 つを統合し、名前の選び方を `isTopLevelPropertyInitializer` という 1 つの Bool で表しても、KIR は変わらない。**

## 3. ラッパー合成の重複マップ

対象ブロック：H1 adapter（`lowerCallableReferenceAdapter`、2–253 行）、H2 コンストラクタ（1163–1267 行）、H3 暗黙 receiver の仮想ディスパッチ（1268–1337 行）、H4 転送（HOF／inline／string、1338–1450 行）、H5 vararg のパック（1451–1491 行）、H6 直接（ラッパーなし、1492 行）、H7 fallback スタブ（1496–1548 行）。ほかに、F で使う SAM thunk（`lowerCallableRefSamWrapperValue`、255–441 行）、A で使う anyToString（1761 行〜）、二項演算子（1860 行〜）、単項演算子（2006 行〜）。

| ブロック | パラメータ列 | closure パラメータ | キャプチャの読み方 | 値の normalize | 呼び出し | vararg のパック | canThrow | isSuspend | 戻り値 | 式 ID を確保する順番 |
|---|---|---|---|---|---|---|---|---|---|---|
| H1 adapter | (closure か captures)＋ctx＋recv＋params | HOF のとき | HOF なら `appendCallableCaptureLoads`、そうでなければ capture パラメータを参照 | なし（Any／typeParam の slot は box する） | `lowerResolvedCallBody`（`withContextReceiverValues` の中） | `CallArgument(isSpread:)` | (lowerResolvedCallBody による) | fnType のもの | 戻り値の型が違えば box して、unit／nothing の switch | closureRef → capture loads → 全 value ref |
| H2 コンストラクタ | (closure か captures)＋params | HOF のとき | **closure パラメータそのものを参照** | HOF なら normalize | `lowerResolvedCallBody`（outerReceiverOverride） | `packOrdinaryCallableVarargValues` | — | **false 固定** | **常に `returnValue`** | capture ref を一括 → value ref と normalize を交互に |
| H3 仮想ディスパッチ | receiver 1 つ（HOF なら closure の Int）＋params | HOF のとき receiver の代わり | **closure パラメータそのものを receiver にする** | **なし** | `.virtualCall` | なし | **false** | fnType のもの | unit／nothing の switch | recvRef → value ref → result temp |
| H4 転送 | (closure か captures)＋(ctx＋recv＋params) | HOF のとき | **closure パラメータそのものを参照** | HOF なら normalize | `.call`（ctx／recv を並べ替える） | `packOrdinaryCallableVarargValues`（**result temp の後**） | `!HOF` | fnType のもの | unit／nothing の switch | capture ref → value ref と normalize を交互に → **result temp → pack** |
| H5 vararg | captures＋recv＋params。**すべて `syntheticLambdaParamSymbol`**（キャプチャにも ParamSymbol を使う） | なし | パラメータとして一括 | なし | `.call` | `packOrdinaryCallableVarargValues`（**result temp の前**） | **true** | **false 固定** | unit／nothing の switch | 全 ref → **pack → result temp** |
| H7 fallback | captures＋params | なし | 参照しない | なし | 呼ばない | なし | — | fnType のもの | unit なら `returnUnit`、`Nothing?` なら null、それ以外は intLiteral(0) | 戻り値の定数だけ |
| SAM thunk | captures＋(ctx＋recv＋params)。シンボルは **`sema.symbols.define`** で作る | なし | 一括 | なし | `.virtualCall`（暗黙メンバ）か `.call`。ctx／recv は target 基準で並べ替える | なし | `isReifiedThunk` | samFnType のもの | unit／nothing の switch | capture ref → value ref → result temp |
| anyToString | (closure)＋1 つ | HOF のとき | なし | HOF なら normalize | `emitAnyToStringWithNullGuard` | なし | — | false | `returnValue` | |
| 二項・単項演算子 | (closure)＋2 つ／1 つ | HOF のとき | なし | HOF なら normalize | intrinsic の `.call` | なし | false | false | | |

**全ブロックに共通する部分**（ThunkBuilder にまとめる）
1. `syntheticLambdaSymbol(for:)` と `syntheticLambdaName` でシンボルと名前を決める（H4 は top-level string のとき別の名前、SAM は `define` で作る）。
2. パラメータを作る：closure（Int）、capture（`CaptureParamSymbol`、型は `arena.exprType(capture) ?? anyType`）、value（`ParamSymbol(index)`）。
3. `body = [.beginBlock]`、パラメータごとに `appendExpr(.symbolRef)` と `.constValue(symbolRef)` を出す。
4. 戻り値の switch（unit／`nothing(.nonNull)` なら `returnUnit`、それ以外は `returnValue`）と `.endBlock`。
5. `arena.appendDecl(.function(KIRFunction(...)))` と `driver.ctx.appendGeneratedCallableDecl`。

**ブロックごとに違う部分**（ビルダーは決めつけず、呼び出し側が渡す）
- 呼び出し部分は**クロージャで受け取る**（`.call`／`.virtualCall`／`lowerResolvedCallBody`、canThrow、パックするか、temp を確保するタイミング）。
- 式 ID を確保する順番は**ブロックごとに違い、そのまま KIR の番号になる**。ビルダーは次の 2 つの方式を提供し、どちらを使うかは呼び出し側が選ぶ。
  - `refs` を一括で作る方式
  - value ref を作るたびに normalize フックを呼ぶ方式
- パラメータのシンボル規約（H5 は ParamSymbol だけを使う）、isSuspend を固定するか、戻り値の方式（H2 は常に value、H7 はスタブ）。

## 4. `CallableRefLoweringPlan` のケース案（2 段）

### 4.1 第 1 段：キャプチャを決める前の早期分岐（Sema の bindings だけで決まる）

```swift
enum CallableRefEarlyPlan {
    case funInterfaceConstructor        // A1: lowering に失敗したら .general に進む
    case primitiveUnaryOperator(op)     // A2
    case primitiveBinaryOperator(op)    // A3
    case anyToString                    // A4
    case general                        // C 以降へ
}
```

A1 は lowering の結果が nil なら次へ進む。そのため `plan` が `.funInterfaceConstructor` を返しても、`switch` の中で nil になったら `.general` に進む形にする。

### 4.2 第 2 段：キャプチャと呼び出し先を解決した後のラッパーの形

第 2 段は次の順番で決める。
1. `CaptureResolution`（フェーズ C）を返す関数を呼ぶ。評価の順番も副作用の順番も変えない。
2. KProperty ラッパー（D）を試す。
3. `CallTargetResolution`（E）を作る。ここで `callTargetSymbol`、`callTargetName`、`reifiedThunk` が決まる。
4. 次の純粋関数でラッパーの形を決める。

```swift
enum CallableRefWrapperShape {
    case samWrapper(adapter: Bool)               // F（作れなければ以下へ進む）
    case adapter                                 // H1
    case constructor(innerOuterReceiver: Bool)   // H2
    case boundVirtualDispatch                    // H3
    case forwarding(name: ForwardingName)        // H4: .synthetic | .topLevelString。理由は inline、HOF、string-return のいずれか
    case varargPacking                           // H5
    case direct                                  // H6
    case missingTargetStub                       // H7
}
enum CallableRefThunkABI { case captures, hofClosure }   // needsHOFWrapper。形とは別の軸
```

- HOF の ABI は H1、H2、H3、H4 と組み合わせて使われるので、形とは**別の軸**にする（ケースの数が掛け算で増えないように）。
- `plan(for:)` はタグだけを持つ純粋なデータにし、arena に何も足さない。そうしておけば、`LeanStdlibComparisonPlanner`（#16858）と同じ形で、後から Lean へ移せる。
- 起こりうる組み合わせ（コードから読み取ったもの。**実際に通るかどうかは PR1a の Step 0 で測る**）

  | 形 | `.captures` | `.hofClosure` | 備考 |
  |---|---|---|---|
  | samWrapper | ○ | — | SAM の位置は HOF の位置ではないので、両立しないはず |
  | adapter | ○ | ○ | |
  | constructor | ○ | ○ | |
  | boundVirtualDispatch | ○ | △ | HOF のときは closure を receiver にしている（§7 B2） |
  | forwarding | ○ | ○ | |
  | varargPacking | ○ | ✕ | 条件の上では HOF が先に H4 で取られる |
  | direct | ○ | ✕ | HOF なら H4 になる |
  | missingTargetStub | ○ | ✕ | `callTargetSymbol == nil` だけで決まる |

- reifiedThunk があり、かつ HOF の位置にある場合は `needsHOFWrapper=false` になる。そのため direct か forwarding になり、1565 行で HOF として return する（§7 B3）。

### 4.3 PR2 で静的に統合するもの

- string-return 系の 2 フラグ（§2.2）
- `(samUnderlyingFunctionType ?? boundType)` を FunctionType として取り出す 3 か所と、`boundType` を FunctionType として取り出す 5 か所
- `callableRefKind` を 13 回読んでいるところを、ローカル定数 1 つにする
- `isInnerConstructorTarget` の二重計算（adapter の中でも計算している）
- `requiresCallableReferenceAdapter` を書き直している 3 か所

## 5. 守っているテスト

### 5.1 実行するスイート（`bash Scripts/swift_test.sh --filter ...`）

- KIR lowering
  - `CompilerCoreKIRLoweringTests.KIRCallableReferenceTests`
  - `BuildKIRRegressionTests+ExpressionAndAdvancedScenarios+LambdaAndCallableReferenceLowering` の中のスイート
  - `CallableRefTypeIdentityTests`
  - `CallableReflectionParameterPlanTests`
  - `CallableReflectionTypeDisplayTests`
  - `CallableReferenceDescriptionLeanTests`
  - `PropertyReferenceInterfaceRegistrationLeanTests`
  - `PropertyReferenceGetterRoutePlannerTests`
- CompilerCoreTests：`CompilerCoreTests+CallableReferenceAndDriverOutputs`、`DelegatedObjectMemberPropertyReferenceTests`
- Backend（実行系。LLVM が必要）
  - `CallableReferenceConversionTests`
  - `CallableReferenceAdaptationExecutionTests`
  - `CallableReferenceExplicitInvokeExecutionTests`
  - `WhenCallableReferenceInvocationExecutionTests`
  - `VirtualFunctionReferenceDispatchTests`
  - `ReifiedCallableReferenceExecutionTests`
  - `InheritedGenericPropertyReferenceArtifactTests`
  - `BundledStdlibExecutionTests+{CallableReferenceEquality,PrimitiveToStringCallableReference,CallableReflection,TopLevelStringCallableReferences}`
  - `StdlibArtifactRegressionTests+{BoundCallableReferenceReceiver,EnumCallableReferences}`
  - JVMOwnStdlib の fixture（`callableReference*`、`*CallableReferenceAdapters`、`mutablePropertyReferenceABI`、`m11AliasesAndCallableReflection`）
- Sema（PR3 で Sema を触るとき）：`Tests/CompilerCoreSemaTests/Sema/CallableReference*Tests`、`PropertyReference*Tests`、`CompanionCallableReferenceTests`、`GenericCallableReferenceInferenceTests`
- diff_kotlinc
  - `Scripts/diff_cases/callable_references.kt`
  - `Scripts/diff_cases/callable_reflection_parameters.kt`
  - `bug_regressions.kt`
  - `compile_fail/reject_generic_callable_reference_uninferred.kt`

### 5.2 KIR 比較のコーパス（`::class` を除いた callable reference を含む .kt）

| 場所 | 件数 |
|---|---|
| `Tests/CompilerBackendTests/Fixtures` | 51 |
| `Tests/SharedFixtures/Kotlin` | 48 |
| `Tests/CompilerCoreTests/GoldenCases/Sema` | 9 |
| `Scripts/diff_cases` | 8 |

抽出コマンド：`grep -rlP '::(?!class\b)[a-zA-Z_]' <dir> --include='*.kt'`

**このほかに、Swift のテストに埋め込まれた Kotlin ソースが 202 ファイルある。** これらは .kt を grep しても見つからない。Step 0 でヒットが 0 の分岐があれば、ここからケースを抜き出して `$SCRATCH/corpus/` に .kt として置く。

Sema の Golden は Sema の出力しか見ないので、KIR を変えないリファクタは Golden を変えない。Golden が動いたら、それ自体が異常のサイン。

## 6. 挙動不変の検証手順（KIR の完全一致）

過去の記録：配線リファクタを正規化 diff と KIR のバイト比較で検証した例がある。

### Step 0：分岐が実際に通るかを測る（PR1a で必須。結果は §8 に書き戻す）

1. 編集を始める**前に** `swift build` し、`.build/debug/kswiftc` を `$SCRATCH/kswiftc.base` にコピーする。
2. scratch の中だけで使う計測用のパッチを当てる。H1〜H7、SAM、A1〜A4、D、それぞれの HOF／captures の区別の入口に、`FileHandle.standardError.write("CRL-BRANCH <name> hof=<b> caps=<n>\n")` を入れる。**コミットしない。** ビルド後は `git checkout` で元に戻す。
3. §5.2 のコーパスを流し、「分岐×組み合わせ」ごとにヒットしたファイル数を数える。
4. ヒットが 0 の分岐には、`$SCRATCH/corpus/` に最小の .kt を足す（埋め込みソースから抜き出すか、新しく書く）。特に疑わしいのは H3、H5、H7、HOF×キャプチャ非空。
5. その結果を、PR の説明と本台帳の §8 に表として書く（実際に使われている組み合わせと、使われていない組み合わせの証拠になる）。

### Step 1：比較を実行する

- `.kklib` は **base バイナリに合わせて解決し直す**（同じコンパイラとリソースで `"$SCRATCH/kswiftc.base" --stdlib-only --emit library -o "$SCRATCH/base-stdlib.kklib"` を一度実行し、比較時にそのパスを明示する）。古い `.kklib` を使うと、全ケースが同じエラーになって「全件一致」に見えてしまう。**base 側で生成された `.kir` の件数を必ず表示する。**
- コマンドの形
  ```bash
  SWIFT_DETERMINISTIC_HASHING=1 "$BIN" --emit kir --stdlib-library "$KKLIB" -o "$OUT/$name" "$src"
  ```
  - `.kir` は stdout ではなく、`<-o>.kir` というファイルに書かれる。
  - sandbox の中では書き込みが拒否されることがある。そのときは sandbox の外で実行する。
- BSD の `xargs -I{}` には 255 バイトの制限がある。1 ケース分を処理するヘルパースクリプトを作り、`xargs -P 6 -n 1` で回す。
- **source-injection モード**（`--stdlib-library` を付けない）でも、5〜10 ケースを比べる。stdlib の中の callable reference も比較対象に入れるため。1 ケースに 1 分以上かかる。
- 既知の非決定的なケース（`java_util_linked_list_deque`、`kproperty_interface_name_dispatch`、`kuu_2441_secondary_constructor_inline_nonlocal_return`）と、itable bridge の番号が揺れるものは、数値を正規化して sort してから比べる。

### 合格条件

- **PR1（ThunkBuilder）**：base と new の `.kir` が全ケースで **raw の `cmp` で一致**すること。正規化した差分は、一致しなかったときの調査に使う。
- **PR2（Plan）**：raw で一致するのが理想。差が出る場合は、その差を説明できること（PR の説明に書く）。
- PR3 で挙動が変わる場合は、差を個別に列挙し、それぞれに対応するテストを付ける。
- 正規化 diff（Swift のソース）も添える。配線だけを機械的に取り除いた diff に残るのが、意図した構造の変更だけであることを示す。

## 7. バグ候補（再現は未確認。直す場合は別の PR）

| ID | 内容 | 場所 |
|---|---|---|
| B1 | HOF モードでキャプチャが空でないとき、H2 と H4 はすべてのキャプチャ参照に **closure パラメータそのもの**を使っている。H1 は `appendCallableCaptureLoads` で正しく読み出している。キャプチャが 2 つ以上あると値を取り違えるおそれがある | 1193、1387 行 |
| B2 | H3 は HOF モードで closure（Int）をそのまま receiver に使い、値を `normalizeHOFPrimitiveParameter` に通していない（H2 と H4 は通している） | 1288–1310 行 |
| B3 | reifiedThunk があり、かつ collection HOF の位置にある場合、`needsHOFWrapper=false` になり、HOF ABI のラッパーを作らないまま 1565 行で HOF として return している | 1067、1565 行 |
| B4 | F で adapter を生成した後に `lowerCallableRefSamWrapperValue` が nil を返すと、H1 が同じ `syntheticLambdaSymbol(for: exprID)` でもう一度 adapter を作り、宣言が重複するおそれがある（`samInterfaceType` が欠けたとき） | 1025、1146 行 |
| B5 | C6 は `!isUnbound` を確認していない（ほかの段はすべて確認している） | 841 行 |
| B8 | `val f: (Boolean) -> Unit = Boolean::toString` を `is KFunction<*>` で調べると `true` になる（kotlinc では `false`）。`BundledStdlibExecutionTests.adaptedPrimitiveToStringReferenceIsNotKFunction` が落ちる。base でも同じ出力で、KIR も一致する。経路は H1（adapter）（PR1a で見つけた） | H1、1622 行の `hidesKCallable` |
| B9 | `BundledStdlibExecutionTests.callableReferenceParametersExposeExtensionSetterAndVarargMetadata` は `Tests/SharedFixtures/Kotlin/callable_reflection_parameters.kt` を開くが、そのファイルは `Scripts/diff_cases/` にしかない（テストのパスの問題）。`callableReferencesExposeGenericTypeParameters` は `val ref = ::identity` が SEMA-INFER で拒否されて落ちる（`compile_fail/reject_generic_callable_reference_uninferred.kt` と同じ挙動。テストの方が古い疑い）。`CallableReferenceExplicitInvokeExecutionTests.explicitReferenceInvocationMatchesJVM` は `Tests/SharedFixtures/Kotlin/callable_reference_explicit_invoke.expected` を開くが、このファイルはリポジトリにない（PR1a で見つけた） | テスト |
| P1 | `needsInlineWrapper` は callable reference が出てくるたびに `sema.bindings.declSymbols.first(where:)` を O(n) で走査している（性能の問題） | 1103 行 |
| B6 | `CallableRefTypeIdentityTests` の 10 本（`testExplicitTypeReceiverIsUnboundAndRetainsArguments` の 4 引数、`testSemaBinds*RefKind*` の 4 本、`testSignatureAdaptedCallableReferenceHidesKCallable` など）が PR1a のブランチで落ちる。どれも Sema の bindings（`isUnboundCallableRef`、`callableRefKind`、`exprType`）を確かめるアサーションで、lowering より前の段階で落ちている。テストは `firstExprID(in: ast)` で arena 全体から最初の `.callableRef` を拾うため、`includeStdlib: true` で注入された stdlib 側の callable reference を拾っている可能性が高い。`CompilerCoreTests+CallableReferenceAndDriverOutputs` の 15 本も、同じ形（`identifierSymbols`／`callableTargets`／`captureSymbolsByExpr`／lambda の `exprTypes` のアサーション）で落ちる。`CompilerTestSupport/KIRAndLLVM.swift` の `firstExprID` は `ast.arena.exprs` を先頭から走査するので、先に注入された stdlib の式が一致する（テスト側の問題の疑い。base では実行していない） | `CallableRefTypeIdentityTests`、`CompilerCoreTests+CallableReferenceAndDriverOutputs`、`firstExprID` |
| B7 | native の `--emit kir` で `Tests/CompilerBackendTests/Fixtures/JVMOwnStdlib/localFunctionEnvironmentContracts.kt` を通すと、BuildKIR が `missing local function capture` で落ちる（exit 133）。base でも new でも同じ。JVM 専用の fixture なので、native で扱えなくてよいのかは未確認（PR1a で見つけた） | BuildKIR |

## 8. PR 案と依存の順番

| PR | 範囲 | 合格条件 | 依存 | 状態 |
|---|---|---|---|---|
| **PR1a** | Step 0 の計測。`CallableRefThunkBuilder`（パラメータ、プロローグ、戻り値、decl の登録。呼び出し部分はクロージャ）を導入し、**H2 と H4** を移す。§2.2 の統合はしない | KIR の raw 一致、§5.1 の KIR と Backend の callable 系テスト、diff_kotlinc の callable 系 2 ケース | なし（master から） | draft PR [kuu-lab/swifty-kotlin#18053](https://github.com/kuu-lab/swifty-kotlin/pull/18053)（ブランチ `claude/callable-ref-thunk-builder-1a-be0032`） |
| PR1b | **H3、H5、H7**、anyToString、二項・単項演算子を移す | 同上 | PR1a のブランチの上に stacked PR | 起動待ち |
| PR1c | **H1 adapter と SAM thunk** を移す（`withContextReceiverValues` と `define` によるシンボルを扱う） | 同上 | PR1b のブランチの上に stacked PR | 起動待ち |
| PR2 | 2 段の Plan（§4）。`CaptureResolution` と `CallTargetResolution` を抽出し、`plan(for:)` と `switch` を導入する。§4.3 の統合 | KIR の raw 一致が理想。差があれば説明する | PR1c のブランチの上に stacked PR | 起動待ち |
| PR3（任意） | 再判定をなくす。`needsPrimitiveToStringAdapter` と `isAdaptedCallableReference`／`hidesKCallable` を Sema の記録にする。`needsInlineWrapper` の AST 走査を symbol flag か Sema の記録に置き換える（P1）。Plan を Sema が記録する形に寄せる | 挙動が変わるなら差を列挙する | PR2 のブランチの上に stacked PR | 起動待ち |
| PR4（任意） | Plan の判定を Lean に移す（`LeanStdlibComparisonPlanner` と同じ形） | Lean の oracle テスト | PR2 か PR3 のブランチの上に stacked PR | 起動待ち |
| 別 PR | §7 のバグ候補を 1 件ずつ。修正前に落ちるテストを必須とする | | refactor の stack の上に修正用の PR として積む | 未着手 |

スコープ外（後で同じビルダーに寄せる候補）
- `LambdaLowerer+PropertyReferenceLowering.swift` の KIRFunction 9 個
- `LambdaLowerer+CallableReflection.swift` の 3 個
- `VirtualFunctionReference`／`FunInterfaceConstructorReference`／`CallableValueMaterialization`／`KIRLambdaClosureSupport` の各 1 個

### Step 0 の計測結果（PR1a がここに書き込む）

計測日：2026-12-19（base は `e321892e83`）。

**KIR ダンプに式 ID が出るか**：出る。`--emit kir` の出力は `const r676=symbolRef(s-2000768)`、`call kk_lambda_4 symbol=_ args=[r1657] ret=r1658` のように、式 ID（`rN`）とシンボル ID（`sN`、`#-6000000N`）をそのまま書く。そのため、arena に式を足す順番やシンボルを確保する順番が変われば、raw の `cmp` で差として出る。§3 の「式 ID を確保する順番」は、KIR を完全一致させるための条件そのものである。

**計測の方法**：§6 の手順どおり、各分岐の入口に `CRL-BRANCH <name> hof=<needsHOFWrapper> caps=<captureArguments.count>` を stderr に書く一時パッチを当ててビルドし、パッチは `git checkout` で戻した（コミットしていない）。`--stdlib-library` に base で解決した `.kklib` を渡したので、数えたのは利用者コードの callable reference だけで、stdlib の分は入っていない。A2〜A4、D、SAM の `hof` は `isCollectionHOFLambdaExpr` の値。

**コーパス**：§5.2 の 116 本（`C` 列）と、scratch に足した 6 本（`S` 列）。116 本のうち 15 本はコンパイルが通らない（複数ファイル前提の `CallByOmittedVararg/*/consumer.kt` 9 本、`JVMOwnStdlib(Interop)` の SEMA-UNRESOLVED 4 本、compile_fail 1 本、`localFunctionEnvironmentContracts` の BuildKIR クラッシュ 1 本）。base でも new でも同じ終了コードになる。scratch に足したのは次の 6 本。
- `h2_ctor_variants.kt`：通常、vararg、inner（bound／unbound／`o::In`）のコンストラクタ参照
- `h4_forward_variants.kt`：inline、top-level の String、関数値の String、vararg、context receiver＋明示 receiver
- `h3_h5_h7_variants.kt`：暗黙 receiver の `::member`、vararg（top-level／bound）
- `hof_compareby_variants.kt`：`compareBy`／`sortedBy`／`maxByOrNull` に渡す `::f`、`obj::m`、`::W`
- `hof_deferred_ctor_variants.kt`：`firstNotNullOf(OrNull)`／`takeLastWhile`／`Regex.replace` に渡すコンストラクタ参照と bound 参照（HOF の位置）
- `misc_zero_branch_variants.kt`：`::FunInterface`、`Any::toString`、デフォルト引数つき関数を HOF に渡すもの、interface の中の `::member`

ヒットした数（ファイル数／回数）。`hof=true` と `caps>0` の行は、どちらかが 1 回でもヒットしたものだけを載せる。

| 分岐 | hof | caps | C ファイル | C 回数 | S ファイル | S 回数 |
|---|---|---|---|---|---|---|
| A1 funInterface ctor | false | 0 | 0 | 0 | 1 | 1 |
| A2 単項演算子 | false | 0 | 2 | 4 | 0 | 0 |
| A3 二項演算子 | false | 0 | 3 | 26 | 0 | 0 |
| A4 anyToString | — | — | 0 | 0 | 0 | 0 |
| D KProperty | false | 0 | 21 | 39 | 0 | 0 |
| D KProperty | false | >0 | 2 | 2 | 0 | 0 |
| SAM | false | 0 | 6 | 15 | 0 | 0 |
| SAM | false | >0 | 4 | 5 | 0 | 0 |
| H1 adapter | false | 0 | 21 | 78 | 0 | 0 |
| H1 adapter | false | >0 | 8 | 27 | 0 | 0 |
| H1 adapter | true | 0 | 0 | 0 | 1 | 1 |
| H2 コンストラクタ | false | 0 | 4 | 4 | 2 | 5 |
| H2 コンストラクタ | false | >0 | 0 | 0 | 1 | 3 |
| H2 コンストラクタ | true | 0 | 0 | 0 | 1 | 2 |
| H2 コンストラクタ | true | >0 | 0 | 0 | 1 | 1 |
| H3 仮想ディスパッチ | — | — | 0 | 0 | 0 | 0 |
| H4 転送 | false | 0 | 22 | 47 | 3 | 4 |
| H4 転送 | false | >0 | 1 | 1 | 0 | 0 |
| H4 転送 | true | 0 | 1 | 2 | 1 | 2 |
| H4 転送 | true | >0 | 0 | 0 | 2 | 4 |
| H5 vararg | false | 0 | 6 | 15 | 1 | 1 |
| H5 vararg | false | >0 | 0 | 0 | 1 | 1 |
| H6 直接 | false | 0 | 39 | 95 | 3 | 6 |
| H6 直接 | false | >0 | 23 | 78 | 4 | 10 |
| H7 fallback | — | — | 0 | 0 | 0 | 0 |

H4 に入った理由の内訳（C と S の合計、回数）：関数値の String-return だけ 43、top-level の String-return（関数値の String-return も同時に成り立つ）1、inline 8、HOF 8。H2 の内訳：通常 8、inner かつ bound 3、inner かつ unbound 1、HOF（通常 2、inner かつ bound 1）3。

読み取れること
- **HOF の位置にある callable reference は少ない。** 当時の 116 本では、データクラスを `compareBy` で比較する旧フィクスチャ（`kuu_1209_compareby_data_class.kt`、現在は [`collections.kt`](../Scripts/diff_cases/collections.kt) の `caseCompareByDataClassDirectCompare` に統合）で H4 の 2 回だけだった。`map`／`filter` などは Kotlin ソースの stdlib に移ったため、`isCollectionHOFLambdaExpr` が付くのは `compareBy`／`sortedBy` 系、`firstNotNullOf(OrNull)`、`takeLastWhile`、`Regex.replace`、`usePinned` などに限られる。HOF×キャプチャ非空（§7 B1 の経路）は、scratch の `compareBy<P>(keyer::key)` と `firstNotNullOfOrNull(k::pick)`、`firstNotNullOfOrNull(o::In)` で初めて通った。
- **H3 は一度も通らなかった。** 暗黙 receiver の `::member` は、先に E の `virtualFunctionReferenceThunk` が呼び出し先を thunk に置き換えるので H6 に進む。H3 に入るには、thunk が作られず、かつ `resolveVirtualDispatch` が値を返す必要がある。`BuildKIRRegressionTests.testImplicitInterfaceCallableRefUsesVirtualDispatch` のソース（`fun Writer.flushLater(): () -> Int = ::flush`）も試したが、これも H6（`caps=1`）に進んだ。PR1b で H3 を移すときは、通るケースを先に見つけるか、到達しないことを確かめる。
- **H7 と A4 も一度も通らなかった。** `Any::toString` は A4 ではなく H4（関数値の String-return）に進んだ。
- `reifiedThunk` があり、かつ HOF の位置にある組み合わせ（§7 B3）は見つからなかった（H6 の `reified=true` 34 回はすべて `collHOF=false`）。

### PR1a の KIR 一致の確認（Step 1）

- `--stdlib-library`（base で解決した `.kklib`）：§5.2 の 116 本と scratch の 6 本、計 122 ケース。base で `.kir` ができたのは 107 件で、new の 107 件と **raw の `cmp` で全件一致**した。終了コード（0 が 107、1 が 14、133 が 1）と stderr も全件一致した。scratch の `h3_extension_implicit_receiver.kt` も一致した。
- `--stdlib-from-source`：H2／H4 の scratch 4 本、`callable_references.kt`、`callable_reflection_parameters.kt`、上記の旧 `compareBy` フィクスチャ、`callableReferenceToString.kt` の 8 本で、raw の `cmp` で全件一致した。
- `--stdlib-library` も `--stdlib-from-source` も付けないと、ホストの stdlib キャッシュを作り直そうとしてロック待ちになる。source-injection を比べるときは `--stdlib-from-source` を付ける。
- 非決定的として正規化が必要なケースは、今回のコーパスには出なかった（全件 raw で一致した）。

## 9. Sema 側（`ExprTypeChecker+CallableRefInference.swift`、3,083 行）の分解案（概略）

lowering 側の PR2 が落ち着いてから、別に調査する。今の時点での方針は次のとおり。
- lowering が判定し直している値（§2 の区分 L）を Sema の記録に移す。具体的には `needsPrimitiveToStringAdapter`、`isAdapted`、inline wrapper の要否、singleton owner、inner コンストラクタ。これは PR3 と同じ内容。
- 関数の中に定義されている約 1,000 行の関数を、推論の文脈（期待型／SAM／HOF／context receiver）ごとの enum と、ファイルスコープの関数に分ける。
- Sema が `CallableRefLoweringPlan` 相当の値（`CallableRefLoweringFacts`）を `sema.bindings` に記録し、lowering の第 1 段をそれで置き換える。
- 実装の子セッションは、lowering 側の PR2 がマージされた後に起動する。
