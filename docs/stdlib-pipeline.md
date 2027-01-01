# Stdlib ソースパイプライン設計 (RF-STDLIB-001)

Kotlin ソースで stdlib を実装するための設計メモ。TODO.md の Phase RF2（Stdlib ソースパイプライン基盤）
および M1–M17（モジュール別移行）の共通指針とする。

関連: [`docs/ARCHITECTURE.md`](ARCHITECTURE.md)

## 1. 目的とゴール

**ゴール**: stdlib の純ロジック（イテレーション・変換・比較・整形等）を Kotlin ソースとして実装し、
コンパイラ（Swift）側は「言語コア + ランタイムブリッジ」だけを持つ状態にする。

- `HeaderHelpers+Synthetic*`（2026-07-06 時点で 121 ファイル / 約8.2万行）を、(a) 削除・(b) Kotlin 移行・(c) 真の組込残留の
  3分類（§9）に沿って縮減する
- 挙動の正は **kotlinc 2.4.20**。`Scripts/diff_kotlinc.sh` を回帰 oracle とする
- ランタイム ABI 表面を「ユーザーコードから直接呼ばれる `kk_*`」から
  「stdlib Kotlin 層だけが呼ぶ `__kk_*` ブリッジ」へ縮小する

**非ゴール**:

- GC・メモリ管理・boxing・coroutine 機構・型メタデータ・プラットフォーム I/O の Kotlin 化（Swift ランタイムに残留）
- klib 相当のバイナリ配布形式の設計（§7 の測定結果が閾値を超えるまで着手しない）

## 2. 現状 (as-is)

stdlib 実装は 3 系統に分散している。

| 系統 | 場所 | 規模 | 状態 |
|---|---|---|---|
| 合成スタブ (Swift) | `Sources/CompilerCore/Sema/DataFlow/HeaderHelpers+Synthetic*.swift` | 121 ファイル / ~8.2万行 (2026-07-06) | 主力。Sema 時に宣言登録し `kk_*` へ直結 |
| バンドル Kotlin ソース | `Sources/CompilerCore/Stdlib/kotlin/**/*.kt` | 25 ファイル / ~2,500 行 (2026-07-06) | `LoadSourcesPhase` が `__bundled_*.kt` として注入（RF-STDLIB-002 済） |
| インライン Kotlin 文字列 | `Sources/CompilerCore/Driver/BundledKotlinStdlib.swift` | ~550 行 | residual。§6 で廃止対象 |

補足:

- 除外リスト機構（`BundledStdlib.excludedBundledStdlibFiles`）は「.kt は存在するが未配線」の
  暫定措置として存在していたが、エントリが 0 件になった時点で KSP-505 が機構ごと撤廃した。
  `Stdlib/kotlin/**/*.kt` 配下に置いた `.kt` は現在すべて無条件で配線される
- ルート `Stdlib/kotlin/` に死蔵 .kt が残っている（RF-HYG-003/004 参照）。§6 の単一ツリーへ統合する
- ランタイムは `@_cdecl` 関数 ~2,900 個（2026-07-06 実測。`grep -rhoE '@_cdecl\("kk_[a-zA-Z0-9_]+"\)' Sources/Runtime --include='*.swift' | sort -u | wc -l`）、署名は `RuntimeABISpec`（specVersion 管理）で宣言

## 3. あるべき姿 (to-be): 3層モデル

```
┌─────────────────────────────────────────────────────────┐
│ Layer 1: 純 Kotlin 層（stdlib の大半）                     │
│   HOF・String 操作・コレクションロジック・Range・Comparator 等│
│   Sources/CompilerCore/Stdlib/kotlin/**/*.kt              │
├─────────────────────────────────────────────────────────┤
│ Layer 2: ブリッジ宣言層（Kotlin で宣言・実体はランタイム）      │
│   @KsSymbolName("__kk_...") internal external fun ...     │
├─────────────────────────────────────────────────────────┤
│ Layer 3: Swift ランタイム層（最小コア）                      │
│   GC・alloc・boxing・coroutine 機構・型メタデータ・OS I/O     │
│   Sources/Runtime/ + RuntimeABISpec                       │
└─────────────────────────────────────────────────────────┘
```

責務の線引き（TODO.md「移行方針」を具体化）:

- **Kotlin のみ**: 他の stdlib API とブリッジ関数の組み合わせで書ける純ロジック全部
- **ブリッジ委譲**: OS/ハードウェアアクセス、メモリ表現に触る操作（文字列の生バイト、配列の生領域）、
  性能上ネイティブ実装が必須なホットパス（実測で判断）
- **Swift 残留（(c) 群）**: `Any`/プリミティブ型/`Nothing` など言語コアの組込宣言、GC・coroutine 機構

### Native の既定 Charset

`java.nio.charset.Charset.defaultCharset()` は `kotlin.text.Charsets.UTF_8` の
Charset オブジェクトを返す。native の既定値は UTF-8 とし、ホストの locale や JVM の
`file.encoding` による選択は行わない。既存の `String.toByteArray()`、
`InputStream.bufferedReader()`、`OutputStream.bufferedWriter()` の UTF-8 既定値と整合する。
codec の Int tag は引き続き private ブリッジ境界だけで使用する。
Java SE 17 の既定 charset は環境依存なので、JVM との出力一致は UTF-8 既定の参照条件で検証する。

## 4. 読み込みフェーズ

`LoadSourcesPhase`（実装済・RF-STDLIB-002）の仕様を確定する。

1. ユーザー入力 (`ctx.options.inputs`) の検証後、`injectBundledStdlib` が
   `Bundle.module/Stdlib/**/*.kt` を列挙し、**相対パスの辞書順**で `sourceManager` に登録する
2. 登録パスは `__bundled_{modulePath}.kt` 形式。ユーザー入力と診断上区別でき、
   fileID 順序が決定的になる（golden 安定性の前提。§8）
3. `Sources/KSwiftKCLI/CLIParser.swift` の `--no-stdlib` で `CompilerOptions.includeStdlib` を false にし、注入全体を opt-out できる（コンパイラ自身のデバッグ用）
4. ~~`excludedBundledStdlibFiles` は縦切り移行（§10）の完了ごとにエントリを削除し、最終的に撤廃する~~ **完了（KSP-505）**: エントリが 0 件になったため機構ごと撤廃済み
5. `Stdlib/**/*.kt.tmpl` は読み込み時に `BundledStdlibTemplate` が複数の `.kt` へ展開し、
   手書きの `.kt` と同じ経路（`__bundled_` 接頭辞・プロファイル絞り込み・パス順ソート）で注入される。
   要素型だけが違う同一スケルトン（プリミティブ配列など）を 1 箇所に書くための仕組みで、
   記法は `Sources/CompilerCore/Driver/BundledStdlibTemplate.swift` の doc comment が正。
   `.kt` 拡張子で走査する既存のスキャナ（`BundledStdlib` 列挙、`RuntimeABIExternalLinkValidationTests` の
   `@KsSymbolName` 字句走査など）にはテンプレートが見えない。**`@KsSymbolName` を含む宣言はテンプレート化しない**
   （スキャナが見落とす）。`manifestHash` は展開後のパスとバイトを入力にするため、展開結果が
   変わらない限りハッシュも `.kklib` も変わらない（テンプレート専用の疑似エントリは不要）。

**不変条件**: bundled ソースはユーザーソースより先に fileID を確保する。
ユーザーコードの有無で stdlib 側のシンボル ID・診断順序が変わってはならない。

## 5. 宣言の優先規則 (RF-STDLIB-003)

移行期間中は「Kotlin ソース由来の宣言」と「合成スタブ」が同一 API に対して共存しうる。
規則は一箇所（合成スタブ登録のエントリポイント）で実装する:

1. **Kotlin ソース > 合成スタブ**。bundled ソースに同シグネチャの宣言が存在する場合、
   合成スタブ登録をスキップする
2. スキップ判定は「レシーバ型 FQName + メンバ名 + アリティ」単位。オーバーロード集合の一部だけ
   Kotlin 化された状態を許容する（ただし縦切り PR では原則オーバーロード集合ごと移行する）
3. 双方が登録されてしまう二重定義はバグとして **warning 診断**（`KSWIFTK-SEMA-` 系コード採番）で検知する
4. スタブの存置は「Kotlin 版が配線されるまで」。配線 PR と同一 PR でスタブを削除する（§10）。
   長期共存させるフォールバックは作らない

`CallTypeChecker` / `CallLowerer` の名前文字列ベース特殊処理（RF4 系）も同じ優先規則に従う:
Kotlin ソースに実体がある呼び出しは通常の関数解決・KIR 展開に乗せ、専用 lowering を経由させない。

## 6. ソース配置とブリッジ宣言規約

### 配置

- **単一ツリー**: `Sources/CompilerCore/Stdlib/kotlin/`（`Bundle.module` で読める唯一の場所）。
  ルート `Stdlib/kotlin/` の死蔵ファイルは移行時にここへ統合し、ルート側は削除する
- **パッケージ構造は kotlin-stdlib 本家準拠**: `kotlin/text/`, `kotlin/collections/`,
  `kotlin/sequences/`, `kotlin/ranges/`, `kotlin/comparisons/`, ...
- **ファイル名も本家へ収斂させる**: 新規・移行時は本家のファイル名（例: `text/Strings.kt`,
  `collections/Collections.kt`）に寄せる。既存の機能スライス名（`ListFilterHOF.kt` 等)は
  当該モジュールの M フェーズ完了時に統合・リネームする
- **宣言ごとのディレクトリを作らない**: 本家は型ごとのディレクトリを持たない。
  `native/OsFamily/OsFamily.kt` や `runtime/MemoryUsage/Stdlib.kt` のような
  `<Type>/Stdlib.kt` / `<Type>/<Type>.kt` は逸脱なので、宣言を本家のオーナーファイル
  （`native/Platform.kt`, `native/runtime/GCInfo.kt` 等）へ統合する（KSP-1541）。
  Kotlin/Native 面の本家ツリーは `kotlin-native/runtime/src/main/kotlin/kotlin/native/`
  で、`libraries/stdlib/` ではない点に注意
- `BundledKotlinStdlib.swift` のインライン文字列 4 本は対応する .kt ファイルへ移設し、廃止する

### ブリッジ宣言（external + 注釈）

ランタイム依存点は Kotlin ソース内で宣言する。Kotlin/Native の `@SymbolName` に倣い、
KSwiftK 内部注釈 `@KsSymbolName` を導入する:

```kotlin
package kotlin.text

@KsSymbolName("__kk_string_from_utf8")
internal external fun __stringFromUtf8(bytes: ByteArray, offset: Int, length: Int): String

public fun ByteArray.decodeToString(): String = __stringFromUtf8(this, 0, size)
```

規約:

- 注釈は `kotlin.internal` パッケージに置き、**stdlib ソース外（ユーザーコード）での使用はエラー**とする
- ブリッジ関数は `internal external fun`。シンボル名は `__kk_` prefix、宣言側 Kotlin 関数名は
  `__` prefix（ユーザー補完・公開 API 面に出さない）
- パーサは `external` 修飾子を受理済み（`KotlinParser+Utilities.swift`）。Sema は
  `@KsSymbolName` を externalLinkName として記録し、KIR/Codegen は既存の外部呼び出し経路をそのまま使う
- **インターフェース型レシーバの `external fun` 拡張もそのまま宣言できる**:
  KSP-443 が owner+name 解決用に生成する合成メンバエイリアスには
  `.extensionMemberAlias` フラグが立ち、vtable/itable レイアウト
  （`LayoutSynthesis.orderedOwnMethods`）とクラスデリゲーションの forwarder 合成
  （`Inheritance.swift`）から除外される。実行時ディスパッチには影響しないため、
  「通常引数に取るトップレベル関数＋非 external ラッパー」の2段構成は不要（KUU-545）
- **ABI 突合を機械化する**: runtime bridge の `@KsSymbolName` (`kk_*` / `__kk_*`) は `RuntimeABISpec` に宣言され、
  型署名が一致することをテストで enforcing にする。`platform.posix` のような直接 C FFI 宣言は Runtime 実装を持たないため、
  pinned signature で別途検証する。これにより emit 名の検証は注釈⇔Spec の突合に一本化される

### `kk_*` → `__kk_*` の縮小

- 既存 `kk_*` 関数は、対応 API の Kotlin 移行時に (i) Kotlin 実装に置換して**削除**、または
  (ii) ブリッジとして**`__kk_*` へ改名・降格**（stdlib 内部からのみ参照）のどちらかにする
- `RuntimeABISpec` は最終的に「ブリッジ + 言語コア（GC/boxing/coroutine/メタデータ）」のみを宣言する。
  specVersion は縮小のたびに更新する

### ライセンス表記（本家移植部品）

`Sources/CompilerCore/Stdlib/kotlin/` 以下のうち、kotlin-stdlib 本家
（`https://github.com/JetBrains/kotlin` の `libraries/stdlib/src/` 以下）から
コード・構造・定数値を移植したファイルは、Apache License, Version 2.0 に基づく
帰属ヘッダをファイル先頭に付ける。

```kotlin
/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/...>.
 */
```

- 移植元パスとファイル名を可能な限り明記する。
- 本家からの移植でない KSwiftK 独自実装（MIGRATION コメントで Swift Runtime から
  移行したもの等）にはこのヘッダを付けない。
- リポジトリルートに `NOTICE` を置き、本プロジェクトが kotlin-stdlib 由来のコードを
  含むことを記載する。

## 7. コンパイル時間戦略とキャッシュ

方針: 通常のユーザーコンパイルは全 emit mode で事前コンパイル済み `.kklib` を既定経路にし、
`--stdlib-from-source` を明示したデバッグ実行だけが bundled Kotlin source を注入する。
`diff_kotlinc.sh` は1回の実行で candidate stdlib を一度だけビルドし、その実行内のケース間で共有する。
移行効果は計測で確認し、基準を満たさない場合は CI の切り替えを完了扱いにしない。

`kswiftc` の既定artifact解決は次の順序で行う。

1. `KSWIFTK_STDLIB_LIBRARY`、実行ファイル相対の `KSwiftKStdlib.kklib`、SwiftPM resource bundle
   (`KSwiftK_CompilerCore.bundle/Contents/Resources` または `KSwiftK_CompilerCore.resources`)、または
   `<prefix>/lib/kswiftk/stdlib/KSwiftKStdlib.kklib` を検証する。
2. packaged artifact が見つからない場合は、target・compiler version・bundled source hash・
   compiler binary fingerprint ごとに標準ユーザーcache（macOS は `~/Library/Caches`、Linux は `~/.cache`）へ
   `stdlib-only` build を一度だけ生成する。cache root は `KSWIFTK_STDLIB_CACHE_DIR` で
   上書きできる（sandbox・テスト分離用）。Swift テストの TestStdlibCache も、この変数が設定された場合は
   同じディレクトリを使用する（未設定時は従来通り各作業コピーの `.build`）。
   複数の作業コピーから同一の検証済みテスト実行イメージで起動する場合、絶対パスで共通 root を指定すると
   既存の厳密な content key と lock によって重複生成を避けられる。
   CLI とテストの artifact は異なる形式・名前のままで、相互流用を行わない。
   異なる compiler fingerprint は別々の artifact
   path を使い、同じ cache key の初回生成では cross-process lock を保持する。build は
   試行ごとの `.building-<pid>-<uuid>` staging に行い、検証済みの完成品だけを move するため、
   中断・失敗したコンパイルは `.lock` と残骸 staging だけを残し、cache を破損しない。
   破損・不完全な artifact（manifest が参照する inline-KIR blob の欠落を含む）は
   次回 resolve 時に検出されて自動再生成される。
3. manifest、metadata、object、inline-KIR、target、stdlib hash の不一致は source injection へ
   暗黙に落とさず、明確な診断で停止する。互換性のある packaged artifact がない場合は cache を再生成する。

macOS の生成 artifact は、stdlib object と release Runtime objects を 1 つの
relocatable object にまとめて `.kklib` 内に保存する。manifest は object path に加え、
compiler version、Runtime source fingerprint、Swift link-plan fingerprint を持つ。
Link は compiler / target / link-plan identity が一致し、Runtime source tree がある場合は
Runtime fingerprint も一致し、object が artifact 内にある場合だけこれを使う。source-less
packaged install では Runtime fingerprint の manifest presence を要求する。
それ以外は通常の stdlib / Runtime inputs に戻る。stdlib artifact は reflection metadata
scope を `all` として生成するため、consumer は同じ records を再生成しない。
`--stdlib-only --emit library` も同じ optional prelink を生成する。

既定artifactは `executable`、`object`、`llvm`、`kir`、`library` の全モードで解決する。
`--stdlib-from-source` は既定artifactの発見・生成を無効化し、bundled source 経路を明示的に
選択する。`--no-stdlib`、`--stdlib-only`、明示的な `--stdlib-library` は既定解決の対象外。
ソースを introspect する API 呼び出しは `allowDefaultStdlibLibrary: false` を指定する。

### Native の依存記録と再生成

Native の通常ライブラリを別の stdlib と組み合わせるときは、選択した LLVM と同じ信頼済み配布元・
同じバージョンの `llvm-nm` が利用できる環境でビルドする。コンパイラは実際のオブジェクトの
未解決参照と、後で展開する inline-KIR の参照を、選択した stdlib の公開シンボルと照合する。
`manifest.json` の `nativeStdlibABI` は `native-stdlib-abi.json` のダイジェストを保持する。
このファイルには最適化後の提供側の型とデータレイアウト、対象ファイルのダイジェストが入る。
通常ライブラリの検証では、提供側のソース全体のハッシュが変わっても、必要なシンボルと ABI が
同じなら再利用できる。明示指定した stdlib 自体のコンパイラとの互換性検査は引き続き行う。

CLI はライブラリの発行と実行ファイルのリンクで、増分キャッシュから復元するときにも依存記録を確認する。
検査用ツールが利用できるようになった場合、未検証のキャッシュを無効化し、
そのビルドの入力から生成し直す。検証済みの記録を持つライブラリの再生成範囲は診断をもとに選べる。

| 診断 | 対応 |
| --- | --- |
| `KSWIFTK-LIB-0041` | 依存先の定義がない。診断されたライブラリのソースを現行 API に合わせ、選択した stdlib で再生成する。 |
| `KSWIFTK-LIB-0042` | 同じ名前の定義の ABI またはデータレイアウトが異なる。互換性のある stdlib を選ぶか、診断されたライブラリを再生成する。 |
| `KSWIFTK-LIB-0043` | 記録の欠落、破損、対象ファイルとの不一致がある。診断された成果物を同じ生成元から一式復元するか、ソースから再生成する。 |

旧形式で記録がない場合、未解決シンボルだけでは生成時の提供元と実際の引数型を確定できない。
シンボル名だけの記録がある場合も型の互換性は未検証となる。検査用ツールがない場合や、
記録で `unavailable` に分類された型についても、ビルド成功から ABI の一致を判断できない。
提供元の切り替え時に互換性を確認できないライブラリは、対象のモジュール名、入力、ターゲット、
依存先を元のビルドに合わせ、選択した stdlib で個別に再生成する。
元の提供側と呼び出し側の両方にソースがある場合は、先に元の組み合わせで記録を生成すれば、
その記録を使って変更後の提供側との互換性も検査できる。
旧オブジェクトへ現在の提供側の記録だけを付け足してはならない。

```sh
kswiftc --no-incremental --no-stdlib --stdlib-library "$STDLIB" \
  --emit library -m Consumer Consumer.kt -o Consumer.kklib
kswiftc --no-stdlib --stdlib-library "$STDLIB" -I Consumer.kklib Main.kt -o app
```

### stdlib プロファイル (`--profile`, KUU-3016)

`--profile full|minimal`（既定 `full`）で、stdlib artifact に収録する bundled source の範囲を選ぶ。
`minimal` は、明示 `import` が必要で、かつ他の収録 source から参照されない領域を除いた小さい artifact を使う。

- 範囲の定義: `StdlibProfile.minimalExcludedPackagePrefixes`（`Driver/CompilerDriverSupport.swift`）。ファイル先頭の
  `package` 宣言で収録を判定し（ディレクトリ名ではない）、prefix はパッケージ区切り単位で照合する。
  現在の除外は `kotlinx.coroutines` / `kotlinx.serialization` / `kotlinx.atomicfu`（exact package のみ） /
  `kswiftk.atomicfu` / `kotlin.test` / `kotlin.io.path` / `java.sql|text`。
  既定 import 範囲（root・collections・ranges・sequences・text・io・comparisons・coroutines・reflect・time …）は
  すべて収録する。`kotlinx.io`・`kotlinx.cinterop`・`platform.*`・`kotlin.concurrent`・`kotlin.experimental`・
  `kotlin.io.encoding`・`kotlin.js`・`java.security`・`java.net`・`java.nio`・`java.math`・`kotlin.uuid`・
  `kotlinx.atomicfu.locks` は収録側 source が参照するため除外できない
  （除外すると `--stdlib-only --profile minimal` のビルドが unresolved reference で失敗する。
  除外を増やすときはこのビルドが通ることが条件）。
- artifact: manifest に `stdlibProfile: "minimal"` を書き（`full` は従来どおり省略）、`stdlibManifestHash` は
  プロファイルおよび Native/Wasm ソース集合ごとに別の値になる。Wasm は `Stdlib/wasm/` を含み、`Stdlib/native/` を除く。既存の Native hash は変えず、旧 Native hash を格納した Wasm artifact は再ビルドする。既定解決の artifact 名は `KSwiftKStdlibMinimal.kklib`、cache directory も
  hash で別になる。`--stdlib-library` で渡す artifact は `--profile` と一致している必要があり、
  不一致は `KSWIFTK-LIB-0035`。incremental cache の設定ハッシュにもプロファイルが入る。
- 不足シンボルの方針: **暗黙に full へフォールバックしない**（§7 の方針と同じ）。minimal で除外パッケージを
  `import` すると `KSWIFTK-LIB-0036` で停止し、`--profile minimal` を外すよう案内する。判定は「解決できたか」ではなく
  「ユーザー宣言ではないか」で行う。`kotlinx.coroutines.runBlocking` のように Swift 側の合成スタブが Sema を
  通ってしまうものは、そのままではリンク時の未定義シンボルになるため。完全修飾名での直接参照
  （`import` なし）は検出対象外で、通常の unresolved reference になる。
- `--emit class|jar`（JVM）とは併用できない。
- 効果の注意: artifact のサイズ・index 件数は収録範囲に比例して減るが、`loadImports` の時間の大半は
  index の件数に依存しない部分（合成スタブ登録 `registerSyntheticDelegateStubs` など）が占める。
  実測値は PR 本文を参照。

### Native の `java.lang.Class.desiredAssertionStatus()` 契約

JVM-shaped `Class<T>` facade の `desiredAssertionStatus(): Boolean` は、既存の
`__kk_assertions_enabled` を通じて `kotlin.assert` と同じプロセス共通の状態を返す。
class token の生成と `Any.javaClass` の表現は既存の経路を使う。`KClass.java` は
型引数を維持する source-backed extension として宣言し、既存の opaque Class facade に
class token を格納する。Sema の java view binding はこの宣言の実体へ接続する。
Native は JVM の ClassLoader・クラス別・パッケージ別の assertion policy を持たない。
このメソッドを呼び出した時点の共通状態を返し、consumer が初期化時に保存した値は
consumer の Kotlin ソースどおりに保持される。

既定は **無効**（KUU-2751: kotlinc JVM の `-ea` なし既定、kotlinc-native の
`-enable-assertions` 既定値 false と同じ）。起動時に `KK_ASSERTIONS_ENABLED`、
`KOTLIN_ASSERTIONS_ENABLED` の順で空でない認識可能な値を探す。前後の空白と大文字小文字を
無視し、`0/false/no/off` は無効、`1/true/yes/on` は有効とする。認識できない値は次の変数に
進み、どちらも指定がなければ無効になる。出力・例外の比較では Native の既定値と `java`（`-ea`
なし）、Native の `KK_ASSERTIONS_ENABLED=1` と `java -ea` をそれぞれ対応させる。
コンパイル時指定として `kswiftc -Xassertions=always-enable|always-disable|jvm|legacy`
（kotlinc と同じ綴り。`-ea` / `-da` も別名として受ける）がある（KUU-3817）。
`always-enable` / `always-disable` は生成される entry wrapper が Kotlin `main` の前に
`kk_assertions_set_enabled` を呼んでプロセス状態を上書きするため、環境変数より
コンパイル時指定が優先される。`jvm` / `legacy`（既定）は従来どおり環境変数に委ねる。
`-Xassertions` は compiler API と実行テストで検証する。kotlinc E2E suite は per-file compiler flag metadata を持たず、既定設定での挙動を比較する。

Golden ハーネスはケースの `stdlib-profile` を優先する。`source` はソース注入、`artifact` は
渡された artifact、`no-stdlib` は stdlib なしで実行する。spec 無しケースもテストハーネスが
共有 artifact を渡す既存経路を利用するが、artifact が渡されない直接実行の source fallback は
維持する。プロセスの既定 artifact で明示的な source profile を上書きしない。

`diff_kotlinc.sh` は `kswiftc --stdlib-only --emit library` で stdlib を1回だけ `.kklib` 化し、
実行中のケース間で共有する。artifact は `.build/diff-kotlinc/` に置く。kotlinc の正解結果は毎回その場で実行し、
期待値 snapshot や reference jar cache は保存しない。

1. 現状 (~2,300 行) は毎回フロントエンドに乗せる。`PhaseTimer` の
   `TOTAL` を使い、同じ入力・compiler・emit/options で source-injected と
   `--no-stdlib` を対にした**全フェーズ差分**を計測する（RF-STDLIB-006）。`Lex`/`Parse` の
   `bundled-stdlib` subphase は原因分析用に併記するが、注入コストそのものにはしない。
2. 計測ゲート: stdlib 注入による全フェーズ差分が、同一条件の基準値から **+100ms** 以上増えたら
   キャッシュ着手のトリガーとする（[`docs/refactoring-metrics.md`](refactoring-metrics.md) の過去ベースライン:
   `bundled_stdlib_injection.kt` を使った基準値中央値 **3472.27ms**、
   トリガー = 中央値 **≥ 3572.27ms**）。compiler binary、入力、emit mode、frontend flags のいずれかが
   変わる場合は基準値を再計測する。
3. diff runner の対象を高価値な end-to-end 相互作用と再現バグに絞り、単体構文や compiler diagnostics の比較を含めない。
4. キャッシュの段階案（トリガー後に選択）:
   - **案 A: pre-parse キャッシュ** — コンパイラビルド時に bundled .kt をトークン列/AST へ
     シリアライズし同梱（`IncrementalCompilationCache` の仕組みを流用）。実装コスト小
   - **案 B: Sema 済みシンボルテーブルの同梱**（klib 的方向）。効果最大だが
     シリアライズ形式の設計・golden への影響が大きい。stdlib が数万行規模になるまで保留
5. ユーザー側の `IncrementalCompilationCache` に対しては、bundled ソースは
   「コンパイラバージョンにのみ依存する固定入力」として扱い、ユーザー入力の変更で再検証しない

> 補足: 並行メモが提案していた別基準（Smoke 相当の入力で wall-clock 15%未満 or 200ms未満）との
> すり合わせは決着済み。実測に基づき上記 +100ms トリガーを採用した（`docs/refactoring-metrics.md`）。

## 8. golden / diff_kotlinc への影響 (RF-STDLIB-007 → RF-GOLDEN-008 で改訂)

- golden（Lexer/Parser/Sema/Diagnostics）は **ユーザー入力ファイルのみ**を対象とし、
  `__bundled_*` 由来のトークン・AST・診断はダンプに含めない（既にパス名で判別可能）
- Sema golden の通常 body は RF-GOLDEN-007/008 の fixture-owned 契約
  （`GoldenSemaRenderingContract.fixtureOwned`、既定）で描画する:
  - `symbol` 行は fixture 所有の宣言（RF-GOLDEN-002 の `.fixture` / `.unknown` origin）に限定する。
    bundled / stub / member-alias / imported の外部宣言は `flags=` / `sig=` / `type=` の
    メタデータ行を出さない
  - `call=` / `ref=` / `type=` / `targs=` / `sig=` の参照キーは RF-GOLDEN-006 の公開宣言キーで表記する。
    戻り型・境界・引数名・default/vararg/nonlocal・throws・variance・underlying を含み、
    stdlib の実装方式（synthetic stub / source-backed / member alias / imported）の差は
    公開キーへ投影されない
- stdlib 宣言のメタデータ契約は `.golden-spec` の `target=` を持つ対象指定ケースの
  `section stdlib-targets` が担当する。spec・期待値・profile・担当重複は
  `GoldenHarnessCaseDiscovery.preflightAllSuites` の全量ゲートが検査する（RF-GOLDEN-013）
- **更新方針**: 実装詳細だけの変化（synthetic↔source-backed 切替・内部 flag・
  未参照宣言の追加・alias/declSite/シンボル ID の揺れ）では通常 Golden を更新しない。
  公開 API / 解決先の意味変更・出力仕様移行（契約フォーマット改版）時の
  `UPDATE_GOLDEN=1` 一括更新は許容する（更新 diff が機械的であることを PR でレビュー）。
  §4 の決定的順序（辞書順・ユーザーより先）は不変条件
- stdlib ソース自身に diagnostics が出る状態はコンパイラのバグとして扱う
  （warning 含めゼロを CI で enforcing にする）
- `diff_kotlinc.sh`: 機能同士の相互作用と `kotlinc` との差が再現したバグをドメインスイートに追加する。不正入力は `compile_fail/` で両コンパイラの拒否だけを確認する。構文仕様や単体型規則は Lean / Golden 側で固定する。

実装ステータス（2026-10-04、RF-GOLDEN-008 時点）:

- `LoadSourcesPhase` は bundled / residual stdlib sources を `__bundled_*` path の辞書順に登録し、
  `Tests/CompilerCoreTests/Driver/BundledStdlibOrderingTests.swift` が「bundled がユーザー入力より先」
  と「bundled 同士が辞書順」を固定している
- Sema golden は `Sources/GoldenHarnessSupport/GoldenHarnessDump.swift` の fixture-owned 契約で
  fixture 所有 symbol のみを描画し、`rg '__bundled_' Tests/CompilerCoreTests/GoldenCases` が
  0 件になる状態を維持する。参照キーは公開宣言キー表記で、外部 symbol のメタデータは
  対象指定ケースの `section stdlib-targets` と `GoldenHarnessInventoryTests` の全量ゲートが担保する
- Diagnostics golden / CLI diagnostics は `DiagnosticEngine.render` / `renderJSON` が source location、
  severity、code、message で render 時ソートする
- `Scripts/diff_kotlinc.sh` は `.kt` を辞書順に実行し、compile acceptance、process exit code、stdout を比較する。

## 9. 合成スタブ 3 分類棚卸し (RF-STUB-001)

分類基準:

| 分類 | 基準 | 出口 |
|---|---|---|
| (a) 削除 | JS/Wasm/JVM 固有など KSwiftK のターゲット外、または架空 API（fiction audit 参照） | CLEANUP-STUB-001〜084 で登録呼び出しごと削除 |
| (b) Kotlin 移行 | 純ロジックで Kotlin + ブリッジで書ける | M1–M17 の縦切りで .kt 化しスタブ削除 |
| (c) 組込残留 | `Any`/プリミティブ/`Nothing`/演算子・言語コア、GC/coroutine 機構と不可分 | RF-STUB-003 の宣言テーブル化で残留 |

全 `HeaderHelpers+Synthetic*` ファイルの (a)/(b)/(c) 分類表（2026-07-02 時点、`DUMP_SURFACE=1` の
fiction audit ダンプを起点に棚卸し）:

| File | Lines | Bucket | Owner / next action |
|---|---:|:---:|---|
| `HeaderHelpers+SyntheticArrayStubs.swift` | 0 (deleted) | (b) migrated | **完了・ファイル削除済み**（KSP-1517）。KSP-657 で `arrayOf`/`emptyArray`/`arrayOfNulls` を b-reclass 済み（第1弾）の後、残っていた primitive-array factory（`booleanArrayOf`/`byteArrayOf`/`charArrayOf`/`doubleArrayOf`/`floatArrayOf`/`intArrayOf`/`longArrayOf`/`shortArrayOf` と unsigned 版）は KSP-769/770/771/775/777/783/786/789/790/791/793 で既に個別 `.kt`（`boolean.kt`/`byte.kt`/`Char.kt`/`double.kt`/`float.kt`/`long.kt`/`short.kt`/`ubyte.kt`/`uint.kt`/`ulong.kt`/`ushort.kt`/`ArrayIntrinsics.kt`）へ移行済みで、このファイルの factory loop（`primitiveArrayFactoryTypes`）は空の dead code だったと判明（着手時に確認、削除）。残る `Array<T>` と primitive array の class shell（`kind: .class` の nominal anchor。構築・添字・`.size`・HOF は `CompilerKnownNames.isArrayLikeName` 系の名前一致で解決され、class body のメンバー宣言には依存しない）は、`Nothing`/`DeepRecursiveScope` と同じ「bodyless + `private constructor()`」パターンで `Stdlib/kotlin/ArrayIntrinsics.kt` へ移行し、`HeaderCollection+BundledPredeclare.swift` の `BundledPredeclareRow.early`（Array 行。Comparator/Tuple 行と同じ表で管理：array 型シグネチャを組む他の合成スタブより先に nominal を hoist、`--no-stdlib`/precompiled `.kklib` では合成 shell へ fallback）から `Phase.swift` で早期 predeclare するよう配線した。`HeaderHelpers+SyntheticCollectionResiduals.swift` 側の `registerSyntheticArrayStubs` 呼び出しは削除。**検証**: `arrayof_type_safety.kt`/`array_primitive_types.kt`/`stdlib_kotlin_n_{boolean,byte,ubyte,Char,double,float,int,long,short,uint,ulong,ushort}.kt`/`unsigned_array_conversions.kt`/`unsigned_array_views.kt` で `diff_kotlinc.sh` green（`stdlib_kotlin_n_double.kt`/`stdlib_kotlin_n_uint.kt` に欠けていた空配列ケースを追加）、Golden Sema green。`kk_array_of`/`kk_array_of_nulls`（`Sources/Runtime/RuntimeArrayBasics.swift`）と `CallSupportLowerer.swift` の vararg 実体化特例は不変（ファイル削除の対象外で、`ArrayIntrinsics.kt`/`Runtime` 側にそのまま残る）。 |
| `HeaderHelpers+SyntheticAtomicArrayStubs.swift` | 450 | (c) | **(c) 昇格**: `AtomicIntArray`/`AtomicLongArray`/`AtomicArray<T>` の公開 API は bundled Kotlin source（`Stdlib/kotlin/concurrent/` 等）へ移行完了。残る内容は `--no-stdlib` / precompiled metadata 向け fallback と内部 atomic box 配線のみ。 |
| `HeaderHelpers+SyntheticAtomicNativePtrStubs.swift` | 36 | (c) | **(c) 昇格**: `AtomicNativePtr` のコンストラクタおよびメンバーは bundled Kotlin source（`AtomicNativePtr/Stdlib.kt`）へ移行完了。残る nominal class shell は `--no-stdlib` フォールバックアンカー。 |
| `HeaderHelpers+SyntheticAtomicPackageStubs.swift` | 77 | (c) | **(c) 昇格**: `MemoryOrder` enum nominal shell およびエントリ型の設定のみを残置。 |
| `HeaderHelpers+SyntheticAtomicRegistrationHelpers.swift` | 354 | (c) | **(c) 昇格**: 各 Atomic 合成スタブが共用する低水準登録ヘルパー（bundled source 存在時は `shouldSkipRegistration` でスキップ）。 |
| `HeaderHelpers+SyntheticAtomicScalarStubs.swift` | 301 | (c) | **(c) 昇格**: `AtomicInt`/`AtomicLong`/`AtomicBoolean`/`AtomicReference<T>` の公開ラッパーは bundled Kotlin source へ移行完了（KSP-696）。残存コードは `--no-stdlib` フォールバックと内部 atomic box のコンストラクタ・リンク配線のみ。 |
| `HeaderHelpers+SyntheticAtomicResidualRegistry.swift` | 397 | (c) | **(c) 昇格**: Atomic ファミリの residual オーケストレータ。各 Atomic ターゲットの公開 API は Kotlin source 化されており、残存処理はすべて (c) コンパイラ・ランタイム境界残余。 |
| `HeaderHelpers+SyntheticBase64Stubs.swift` | 830 | (b) | MIGRATION-ENC owner; Kotlin source exists but public stubs still dispatch directly. |
| `HeaderHelpers+SyntheticBuilderDSLStubs.swift` | 0 (deleted) | (b) migrated | KSP-697: both `buildList` overloads use `CollectionBuilders.kt`; the legacy `__kk_build_*` lowering/ABI surface and its Builder DSL lookup/predicate are fully retired (RF-LOWER-CALL-004 list, -005 set, -006 map, -015 policy closure). |
| `HeaderHelpers+SyntheticCInteropStubs.swift` | 3065 | (c) | Kotlin/Native interop compiler/runtime surface; table-driven residual candidate. |
| `HeaderHelpers+SyntheticCharStubs.swift` | 889 | (c) | Primitive `Char` shell plus helpers; RF-STUB-003 declarative residual registration started here. |
| Clock（`HeaderHelpers+SyntheticExperimentalTimeStubs.swift`） | — | (c) | `Clock.now()` と `Clock.System` は bundled Kotlin source（`time/Clock/Clock.kt`）が所有。合成登録には nominal interface と Companion の bootstrap anchor のみを残し、`Instant` は先行 bucket から共有する。 |
| `HeaderHelpers+SyntheticCloseableStubs.swift` | 277 | (b) | `Closeable`/`use` common surface; move to Kotlin source before deleting. |
| `HeaderHelpers+SyntheticCoercionStubs.swift` | 360 | (c) | **KSP-1544 (KUU-588) で (c) 確定（2026-09-16。ゲート G は CI 待ち、`[x]` 化は TODO.md 側）**: (b) 分は全て source-backed 化済み — range/coercion（`coerceIn`/`coerceAtLeast`/`coerceAtMost`）は `ranges/RangeCoercion.kt`、`Float.toByte()/toShort()`・`Double.toByte()/toShort()` は `Numbers.kt`（`toInt().toX()` 合成 + `warningSince=1.3`/`errorSince=1.5` の error-level deprecated メタデータで本家と同じく未抑制呼び出しは error）。残置 (c) は Int×9 / Long×9 / `Double.toFloat` の言語コア・プリミティブ cast（KSP-1531 分類表どおり lowering が `kk_*` へ直接写像する ABI/residual 面。`kk_int_to_int` identity 登録を含む）。併せて dead code として `kotlin.math` package bootstrap（Math bucket の `ensureSyntheticPackageHierarchy` が常に先行するため到達不能）と `syntheticDeprecatedAnnotationsForCoercion`（`toChar` 専用だが登録対象が既に 0 件）を削除。 |
| `HeaderHelpers+SyntheticCollectionFactoryStubs.swift` | 0 (deleted) | (b) migrated | **完了・ファイル削除済み**（KSP-699）。KSP-627 で typealias 4 + `LinkedHashSet` を `Stdlib/kotlin/collections/CollectionAliases.kt` へ移行済み（旧 `+SyntheticCollectionTypeAliases.swift`、272行）。残っていた factory 関数 bootstrap stub 19 件のうち `arrayListOf` 以外は既に bundled source で skip されており、最後の `arrayListOf` を `CollectionFactories.kt` へ移行して登録ごと削除した（`hashSetOf`/`hashMapOf` は `hash.kt`、`linkedSetOf`/`linkedMapOf` は `linked.kt`）。呼び出し側は共有 factory lowering 経路を維持（要素 boxing と runtime タグのため）。 |
| `HeaderHelpers+SyntheticCollectionTypeFallbacks.swift` | 1061 | (c) | **KSP-1542 完了（2026-09-16、PR #6784）**: `Collection`/`Iterable`/`Iterator` 系の nominal 宣言は KSP-700（PR #6837）などの bundled Kotlin source を正規経路とし、この Swift ファイルは `--no-stdlib`/precompiled metadata 用 fallback と、runtime box の itable 未登録を迂回する (c) bridge 残余を保持する。`Collection.E`/`Iterable.E`/`Iterator.T` は既存 symbol を再利用して source header collection との孤立化・重複を防ぐ。`__kk_collection_isEmpty`/`__kk_collection_size`/`kk_op_contains`/`__kk_collection_containsAll`/`kk_list_iterator`/`kk_iterable_iterator`/`__kk_mutable_collection_*`/`kk_iterator_hasNext`/`kk_iterator_next` は残置する。`kk_list_random`/`kk_list_randomOrNull` も KSP-1509（PR #6818）後なお no-stdlib/precompiled fallback が参照するため維持する。Set-backed interface dispatch の回帰は `Scripts/diff_cases/collections_jvm.kt` で固定し、PR #6784 の Swift test/Backend/Runtime/CLI/LSP/Repository/kotlinc Diff の全 CI shard が green であることを確認済み。 |
| `HeaderHelpers+SyntheticComparableResiduals.swift` | 56 | (c) | **KSP-700 で (c) 確定（2026-09-15）**: 旧 `+SyntheticComparableAndCollectionStubs.swift` の3分割先の一つ。`Comparable<in T>`/`compareTo` は bundled Kotlin source（`Comparable.kt`、KSP-797）で完結し、この行の型シェル lookup は `--no-stdlib`/precompiled-metadata フォールバックのみ。残る呼び出し先（`HeaderHelpers+SyntheticComparableHelpers.swift`）は Int/Double 等プリミティブ型を `Comparable<Self>` へ symbol-table レベルで適合させる処理で、プリミティブが宣言可能な supertype list を持たないコンパイラ組込型である以上 Kotlin source で代替できない。Range の型パラメータ境界は KSP-714 により bundled Kotlin declarations が保持する。 |
| `HeaderHelpers+SyntheticComparableHelpers.swift` | 117 | (c) | 上記の呼び出し先。`setupPrimitiveComparableImplementations`（Int/Long/Double/Float/Char/Boolean/UInt/ULong/UByte/UShort を `Comparable<Self>` へ適合、Companion anchor 込み）。言語コアの組込宣言に相当し KSP-700 後も (c) 恒久残留。KUU-586 で `registerSyntheticPrimitiveCompanionAnchors`（旧 `+SyntheticMathStubs.swift` の Byte/Long/Short nominal + Companion anchor）を移設——同一の `ensureSyntheticPrimitiveCompanionSymbol` 実装を共用する。 |
| `HeaderHelpers+SyntheticCollectionResiduals.swift` | 118 | (c) | **(c) 確定**: `registerSyntheticCollectionStubs` は orchestrator。登録対象（Iterable/Collection/AbstractCollection/MutableIterable/MutableCollection/AbstractMutableCollection/List/AbstractList/MutableList/Map/MutableMap/Sequence）の公開 API は bundled Kotlin source へ移行済みで、残る内容は bootstrap の `--no-stdlib` / precompiled metadata 向け fallback とランタイム box 配線用の claimable stub。`RandomAccess` は bootstrap に不要なライブラリ marker のため、Native では `kotlin/collections/RandomAccess.kt`、JVM では `java.util.RandomAccess` への型エイリアスのみから解決する。 |
| `HeaderHelpers+SyntheticListResiduals.swift` | 315 | (c) | **(c) 確定**: `List` / `MutableList` の公開 API は bundled Kotlin source へ移行完了済み。残る `size`/`iterator` は Kotlin プロパティに `@KsSymbolName` を付与できないコンパイラ制約のための claimable residual であり、`get` は `--no-stdlib` フォールバック、`AbstractList` は nominal shell。 |
| `HeaderHelpers+SyntheticComparatorStubs.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-1520）。既存の `kotlin/Comparator.kt` を `BundledPredeclareRow.early` の Comparator 行で早期 nominal 宣言し、`String.Companion.CASE_INSENSITIVE_ORDER` の初期参照を解決する。Comparator 固有の synthetic itable/vtable anchor は不要になったが、共有 `__kk_compare_with_comparator` と runtime singleton は保持する。 |
| `HeaderHelpers+SyntheticComparisonStubs.swift` | 157 | (b) | **完了・ファイル削除済み**（KSP-684）。トップレベル `maxWith`/`minWith` は `Stdlib/kotlin/comparisons/Comparisons.kt` へ移行し、残る比較ヘルパーは source-backed Comparator member と共有比較コアで管理する。 |
| `HeaderHelpers+SyntheticCoroutineRegistry.swift` | 3552 | (c) | RF-STUB-005 consolidated coroutine package, ABI, and helper registry. |
| `HeaderHelpers+SyntheticDeepRecursiveStubs.swift` | 324 | (b) | ~~Public stdlib surface; source migration before removal.~~ **完了・ファイル削除済み**（KSP-612, `Stdlib/kotlin/DeepRecursive.kt`）。 |
| `HeaderHelpers+SyntheticDurationStubs.swift` | 93 | (c) | **KSP-1542 で (c) 昇格（2026-11-07）**: パースブリッジ（`__kk_duration_parse*`）4件を `Duration.kt` の `@KsSymbolName` 宣言へ移行し、Sema の合成トップレベル関数スタブを完全削除。残る `DurationUnit` enum / `Duration` class / Companion の nominal shell は `--no-stdlib` / metadata fallback 用の (c) アンカーとして残置。 |
| `HeaderHelpers+SyntheticDynamicStubs.swift` | 101 | (a) | ~~Kotlin/JS `dynamic`; cleanup candidate.~~ **削除済み** (CLEANUP-STUB-106). |
| `HeaderHelpers+SyntheticEnumStubs.swift` | 474 | (c) | Enum compiler surface. |
| `HeaderHelpers+SyntheticExceptionStubs.swift` | 787 | (c) | Core exception shells required by diagnostics/lowering; RF-STUB-003 declarative residual registration started here. |
| `HeaderHelpers+SyntheticExperimentalBitwiseStubs.swift` | 99 | (b) | Experimental bitwise stdlib helpers; source migration owner. |
| `HeaderHelpers+SyntheticExperimentalMarkerStubs.swift` | 367 | (c) | Common opt-in markers stay; split JS/Wasm markers into (a) cleanup first. |
| `HeaderHelpers+SyntheticExperimentalTimeStubs.swift` | 463 | (c) | KSP-712 reclassified: `ExperimentalTime` metadata plus TimeSource/TimeMark nominal anchors and fallback dispatch remain compiler/runtime surfaces; public operations are bundled Kotlin source. |
| `HeaderHelpers+SyntheticFileTreeWalkStubs.swift` | 291 | (a) | JVM file-walk compatibility; cleanup candidate. |
| `HeaderHelpers+SyntheticFileWalkDirectionStubs.swift` | 113 | (a) | ~~JVM file-walk support enum; cleanup with file-walk surface.~~ **削除済み** (CLEANUP-STUB-109, 2026-08-14)。 |
| `HeaderHelpers+SyntheticFilesUtilityStubs.swift` | ~~520~~ | ~~(a)~~ | ~~`java.nio.file` / files utility surface; target-out cleanup.~~ **削除済み** (CLEANUP-STUB-110, 2026-09-03)。`FileTime` の Path 共有部分は保持。 |
| `HeaderHelpers+SyntheticFunctionTypeStubs.swift` | 207 | (c) | Function0..22 interfaces are compiler-known residuals. |
| `HeaderHelpers+SyntheticGroupingStubs.swift` | 373 | (b) | M3 grouping/HOF source migration. |
| `HeaderHelpers+SyntheticHexFormatStubs.swift` | 589 | (b) | MIGRATION-ENC owner; source exists but not fully wired. |
| `HeaderHelpers+SyntheticInstantStubs.swift` | 272 | (c) | KSP-712 reclassified: Instant.Companion bootstrap and hidden source bridges remain; Instant public properties, arithmetic, comparison, and factories are bundled Kotlin source, while handle/OS-clock core remains runtime-owned. |
| `HeaderHelpers+SyntheticIterableRegistry.swift` | deleted | (c) | **完了・ファイル削除済み**（KSP-701）。Iterable の `filter`/`reduce*`、既存の plus/minus・sumBy* は bundled Kotlin source を正規実装として利用。Collection/Sequence の fallback shell は `HeaderHelpers+SyntheticCollectionTypeFallbacks.swift`、Sequence の未移行メンバーは `HeaderHelpers+SyntheticSequenceResidualStubs.swift` に分離。 |
| `HeaderHelpers+SyntheticIteratorStubs.swift` | 272 | (c) | Iterator and primitive iterator compiler surface; RF-STUB-003 declarative residual registration started here. |
| `HeaderHelpers+SyntheticJavaIOStreamStubs.swift` | 1694 | (c) | CLEANUP-STUB-107 で `HeaderHelpers+SyntheticFileIOStubs.swift` を置き換え。File 自身の facade は削除済みで、bare shell・コンストラクタ・`path` と、Reader/BufferedReader/Writer/BufferedWriter/InputStream/OutputStream 共有ファミリのみ残す。`kotlin.io.FileSystemException`（KSP-619）と `Files.kt`（KSP-483）の実働ブリッジであり、CLEANUP-STUB-115（Path）完了までは削除できない residual scaffolding。 |
| `HeaderHelpers+SyntheticJsAnyStubs.swift` | 25 | (a) | ~~Kotlin/JS surface; cleanup candidate.~~ **削除済み** (CLEANUP-STUB-127/128, 2026-08-19)。`JsAny` の synthetic 登録と2つの登録経路を除去。 |
| `HeaderHelpers+SyntheticJsArrayExternalClassStubs.swift` | 80 | (a) | Kotlin/JS surface; cleanup candidate. |
| `HeaderHelpers+SyntheticJsArrayStubs.swift` | 71 | (a) | Kotlin/JS surface; cleanup candidate. |
| `HeaderHelpers+SyntheticJsNumberStubs.swift` | 117 | (a) | ~~Kotlin/JS number bridge; cleanup candidate.~~ **削除済み** (CLEANUP-STUB-127/128, 2026-08-19)。`JsNumber` synthetic Sema surface と stale RuntimeABI spec を除去。 |
| `HeaderHelpers+SyntheticJsStringInteropStubs.swift` | 183 | (a) | Kotlin/JS string interop; cleanup candidate. |
| `HeaderHelpers+SyntheticKotlinAnnotationStubs.swift` | 790 | (c) | Core annotation and opt-in metadata surface. |
| `HeaderHelpers+SyntheticKotlinIOExceptionStubs.swift` | 133 | (b) | `kotlin.io` exception shell; source/runtime migration owner. |
| `HeaderHelpers+SyntheticKotlinVersionStubs.swift` | 372 | (b) | Public stdlib value surface; source migration owner. |
| `HeaderHelpers+SyntheticListAggregateMembers.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-1509, 2026-09-14）。max/min/maxBy/minBy/maxOf/minOf/maxWith/minWith/maxOfWith/minOfWith/sumOf/sortedByDescending/sortedWith/partition/zip/unzip は既に bundled Kotlin source（`ListExtremaHOF.kt`/`ListAggregateHOF.kt`/`ListSortingHOF.kt`/`ListAssociationHOF.kt`/`Iterables.kt`/`ListWindowChunk.kt`）で skip 済みだった。最後まで生きていた `random`/`randomOrNull` を `ListAccessHOF.kt` の `List<T>` 直付け実装（`this[Random.nextInt(size)]`）へ移行し、`registerListAggregateMembers` orchestrator ごと削除。`kk_list_random`/`kk_list_randomOrNull` は `HeaderHelpers+SyntheticCollectionTypeFallbacks.swift` の `Collection` interface フォールバックが引き続き使うため未削除（同ファイルの注記参照）。 |
| `HeaderHelpers+SyntheticListConversionMembers.swift` | 0 (deleted) | (b) | **完了・ファイル削除済み**。List conversion members は bundled Kotlin source へ移行完了。 |
| `HeaderHelpers+SyntheticListIndexedAndArrayDequeStubs.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-702。`IndexedValue`/`withIndex` は `collections/Iterators.kt`、`ArrayDeque` は KSP-625 で source-backed 化済み）。 |
| `HeaderHelpers+SyntheticListStubs.swift` | 0 (deleted) | (b) | **完了・ファイル削除済み**（KSP-697）。List nominal shell は bundled Kotlin source へ移行完了。 |
| `HeaderHelpers+SyntheticListTransformMembers.swift` | 0 (deleted) | (b) | **完了・ファイル削除済み**（KSP-1511）。List transform members は bundled Kotlin source へ移行完了。 |
| `HeaderHelpers+SyntheticLocaleConstructorStubs.swift` | 401 | (a) | ~~`java.util.Locale`/locale interop~~ **完了・ファイル削除済み**（CLEANUP-STUB-112）。`Locale` コンストラクタのみ `+SyntheticStringStubs.swift` に残し、locale 付き String/Char 演算のハンドルとして使う。 |
| `HeaderHelpers+SyntheticMapStubs.swift` | 0 (deleted) | (b) | **完了・ファイル削除済み**（KSP-703）。Map nominal shell およびメンバーは bundled Kotlin source へ移行完了（残存する runtime 連携は `+SyntheticMapEntryResiduals.swift` / `+SyntheticMapRuntimeResiduals.swift` の (c)）。 |
| `HeaderHelpers+SyntheticMathStubs.swift` | 0 (deleted) | (b) migrated | **完了・ファイル削除済み**（KUU-586）。公開 `kotlin.math` API は全て bundled Kotlin source（`Stdlib/kotlin/math/Math.kt`、KSP-635/636/637/638 + PI/E const 化は KSP-1170/1171）が担い、本ファイルの登録内容は着手時点で primitive Companion anchor のみだった（`rg -n 'register'` 再固定: `registerSyntheticMathStubs` が `kotlin.Byte`/`Long`/`Short` の nominal class anchor + synthetic Companion と `kotlin.math` package ensure を登録）。 Companion anchor は `HeaderHelpers+SyntheticComparableHelpers.swift` の `registerSyntheticPrimitiveCompanionAnchors` へ (c) 残置として移設（registry 上は旧 "Math" スロットを `PrimitiveCompanionAnchors` として維持し登録順を不変にした）。プリミティブは TypeSystem 直表現で source 宣言が無く Companion nominal を Kotlin 側から宣言できないため (c) 言語コア組込の根拠。`kotlin.math` package ensure は削除——bundled 配線時は `definePackageSymbol` が `Math.kt` から package を作り、`--no-stdlib` fallback は `registerSyntheticCoercionStubs` が自前で ensure するため重複だった。Runtime 側は着手時点で `@_cdecl("kk_math*")` の公開 entry は 0 件で、残る `__kk_math_*`（`Sources/Runtime/RuntimeNumericCompat.swift` + `RuntimeABISpec+Math.swift`）は `Math.kt` の `internal external` 宣言が使う libm/syscall 系 (c) 内部ブリッジとして残置（削除・改名なし）。 |
| `HeaderHelpers+SyntheticMetadataAnnotations.swift` | 15 | (c) | Metadata helper surface. |
| `HeaderHelpers+SyntheticMetaprogAnnotationHelpers.swift` | 953 | (c) | Annotation infrastructure; split JVM-only annotations into (a) before table migration. |
| `HeaderHelpers+SyntheticMutableCollectionArrayAddAll.swift` | 109 | (b) | M3 mutable collection helper source migration. |
| `HeaderHelpers+SyntheticMutableCollectionIterableAddAll.swift` | 104 | (b) | M3 mutable collection helper source migration. |
| `HeaderHelpers+SyntheticMutableCollectionSequenceAddAll.swift` | 101 | (b) | M3/M4 mutable collection helper source migration. |
| `HeaderHelpers+SyntheticMutableListStubs.swift` | 821 | (b) | M3 mutable list shell and member migration. KSP-1503 で `MutableList`/`AbstractMutableList` の要素追加・削除メンバ（`set`/`add`/`add(index)`/`removeAt`/`removeFirst*`/`removeLast*`/`clear`/`removeAll`/`retainAll`/`plusAssign`/`minusAssign`）を `MutableList.kt` へ移し、残るは `registerMutableListSort*`/`registerMutableListShuffleMember`/`registerMutableListReverseMember`（KSP-1504）と `registerMutableListAddAll*`（KSP-705）のみ。 |
| `HeaderHelpers+SyntheticNativeConcurrentCommon.swift` | 736 | (c) | RF-STUB-004 shared NativeConcurrent helper body. |
| `HeaderHelpers+SyntheticNativeConcurrentRegistry.swift` | 2715 | (c) | RF-STUB-004 consolidated NativeConcurrent registration table and entry point. |
| `HeaderHelpers+SyntheticNativeDataStubs.swift` | 821 | (c) | Native data/runtime support; declarative residual candidate. |
| `HeaderHelpers+SyntheticNativeFunctionAnnotationStubs.swift` | 85 | (a) | `kotlin.js.nativeGetter/nativeSetter/nativeInvoke`; cleanup candidate. |
| `HeaderHelpers+SyntheticNativeInteropHelpers.swift` | 1292 | (c) | Kotlin/Native interop helper surface; table-driven residual candidate. |
| `HeaderHelpers+SyntheticNativeInteropStubs.swift` | 386 | (c) | Kotlin/Native interop annotations/types. |
| `HeaderHelpers+SyntheticNativePlatformStubs.swift` | 397 | (c) | Kotlin/Native `Platform` source-backed fallback and synthetic `MemoryModel` enum surface. |
| `HeaderHelpers+SyntheticNativeRefRuntimeStubs.swift` | 759 | (c) | Native ref runtime support; source-owned declarations replace migrated constructor/member/property stubs. |
| `HeaderHelpers+SyntheticOnErrorActionStubs.swift` | 120 | (a) | ~~File-tree walk support; cleanup with file-walk surface.~~ **完了・ファイル削除済み**（CLEANUP-STUB-114, 2026-08-14）。OnErrorAction は synthetic enum / 登録以外に参照がなく、`copyRecursively` の既存 FileIO bridge は保持。 |
| `HeaderHelpers+SyntheticPairTripleStubs.swift` | 409 | (b) | Public `Pair`/`Triple` source migration candidate. |
| `HeaderHelpers+SyntheticPathStubs+GenericFunctionRegistration.swift` | 548 | (a) | ~~`java.nio.file`/`kotlin.io.path`; cleanup with path surface.~~ **完了・ファイル削除済み**（CLEANUP-STUB-116, 2026-08-10）。 |
| `HeaderHelpers+SyntheticPathStubs+SymbolRegistration.swift` | 488 | (a) | ~~`java.nio.file`/`kotlin.io.path`; cleanup with path surface.~~ **完了・ファイル削除済み**（CLEANUP-STUB-117, 2026-08-13）。 |
| `HeaderHelpers+SyntheticPathStubs.swift` | 2102 | (a) | ~~`java.nio.file`/`kotlin.io.path`; cleanup candidate.~~ **完了・ファイル削除済み**（CLEANUP-STUB-115, 2026-09-14）。`kotlin.io.path.Path` の bare shell と関連 `java.nio.file`/`kotlin.io.path` scaffolding（`PathWalkOption`/`OnErrorResult`/`CopyActionResult`/`CopyActionContext`/`FileVisitorBuilder`/`ExperimentalPathApi`/`StandardOpenOption` 等）を Sema 側から削除し、Runtime `RuntimePath.swift`（`kk_path_*` 82 cdecl）と `RuntimeABISpec+Path.swift`（113 spec エントリ）も削除。共有型（`CharSequence`/`ByteArray`/`Charset`/`BufferedReader`/`BufferedWriter`/`OutputStream`/`InputStream`）は `HeaderHelpers+SyntheticJavaIOStreamStubs.swift` が既に独立登録済みのため無影響。 |
| `HeaderHelpers+SyntheticBucketedStubRegistry.swift` | 325 | (a/b/c) | RF-STUB-006 bucketed registry for delegate and former ExtendedStdlib calls. |
| `HeaderHelpers+SyntheticPlatformObjectHelpers.swift` | 216 | (a) | Java class/platform object helpers; cleanup unless needed by residual annotations. |
| `HeaderHelpers+SyntheticPlatformTimeConversionStubs.swift` | 260 | (a) | ~~JVM/JS platform time conversion; cleanup candidate.~~ **削除済み** (CLEANUP-STUB-126, 2026-08-18)。JVM `java.time` / `java.util.concurrent.TimeUnit` interop を target-out として除去。 |
| `HeaderHelpers+SyntheticPreconditionStubs.swift` | deleted | (b) | ~~`check`/`require`/`error` source migration.~~ **完了・ファイル削除済み**（KSP-707, 2026-08-18）。`require`/`check`/`error` は `Stdlib/kotlin/Preconditions.kt` の source 実装のみで提供。`require`/`check`/`assert` の smart-cast 用 `ContractNonNullEffect` 付与ロジック（`patchSourceBackedPreconditionContractEffects`）は `HeaderHelpers.swift` へ移設。 |
| `HeaderHelpers+SyntheticPropertyDelegateStubs.swift` | 2564 | (c) | Delegation and reflection scaffolding; declarative residual candidate. |
| `HeaderHelpers+SyntheticRandomStubs.swift` | 1147 | (b) | M7 random source migration; split Java random interop pockets into (a). |
| `HeaderHelpers+SyntheticRangeInterfaceStubs.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-714）。`ClosedRange`/`ClosedFloatingPointRange`/`OpenEndRange` の宣言は `kotlin/ranges` bundled source が所有する。 |
| `HeaderHelpers+SyntheticRangeProgressionStubs.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-714）。Progression クラス、各 Range の interface conformance、`rangeUntil`/`downTo`/`step` API は bundled source が所有する。lowering と range box の raw `__kk_*` runtime bridge は維持する。 |
| `HeaderHelpers+SyntheticRangeUntilStubs.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-714）。`until` overload は `ProgressionConstructors.kt` の Kotlin source が所有する。 |
| `HeaderHelpers+SyntheticReadWriteLockStubs.swift` | 216 | (a) | JVM-style lock compatibility; cleanup or move behind explicit platform bridge. |
| `HeaderHelpers+SyntheticRegexStubs.swift` | deleted | (b) | ~~Regex public stdlib source migration candidate.~~ **完了・ファイル削除済み**（KSP-1521, 2026-08-23）。`MatchResult` / `Destructured` の nominal anchor は bundled Kotlin source に統合し、engine bridge は保持。 |
| `HeaderHelpers+SyntheticResultStubs.swift` | 584 | (b) | ~~M13 `Result` source migration~~ **完了・ファイル削除済み**（KSP-304, PR #4566, 2026-07-08）。 |
| `HeaderHelpers+SyntheticScopeFunctionStubs.swift` | deleted | (b) | `run`/`with`/`apply`/`let`/`also`/`takeIf`/`takeUnless` は bundled `kotlin/Standard.kt` へ移行済み。`use`/`usePinned`/`useContents` は compiler residual として別経路に残る。`context`/`contextOf` は KSP-603 で `Stdlib/kotlin/ContextParameters.kt` へ移行済み。 |
| `HeaderHelpers+SyntheticSequenceRegistrationHelpers.swift` | deleted | (b) | ~~M4 sequence registration helper surface.~~ **完了・ファイル削除済み**（KSP-1519, 2026-09-13）。トップレベル `sequence`/`iterator` builder は `Stdlib/kotlin/sequences/SequenceFactories.kt` へ移行。`registerSyntheticSystemMember`/`registerSyntheticTopLevelFunction`（汎用ヘルパー）は `HeaderHelpers+SyntheticJavaIOStreamStubs.swift` へ、`registerSyntheticSequenceStub`/`ensureSyntheticSequenceStub`（`Sequence` interface 自体の fallback shell）は `HeaderHelpers+SyntheticCollectionTypeFallbacks.swift` へ退避。残余メンバーは `HeaderHelpers+SyntheticSequenceResidualStubs.swift` に分離。`yield`/`yieldAll` の `__kk_sequence_builder_*` への解決は Lowering 層の名前文字列書き換え（下記 (c) 表）による恒久仕様のため対象外。 |
| `HeaderHelpers+SyntheticSequenceTerminalStubs.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-694）。KSP-441〜446/KSP-308 での Kotlin 化に伴い不要スタブを削除、未移行の純残余は `+SyntheticSequenceResidualStubs.swift` へ移行。KUU-1258 で Kotlin に存在しない `Sequence.takeLast`/`takeLastWhile`/`reversed` の登録を削除。 |
| `HeaderHelpers+SyntheticSequenceResidualStubs.swift` | 0 (deleted) | (a)/(b) cleanup | **完了・ファイル削除済み**。残余メンバー `Sequence.random()` / `randomOrNull()` は本家 kotlin-stdlib に存在しない架空 API であるため、合成スタブファイル・バケット登録・Runtime `@_cdecl`・`RuntimeABISpec`・Lowering フォールバックを全て削除。Sequence fallback shell は `registerSyntheticCollectionStubs`（`+SyntheticCollectionResiduals.swift`）へ統合。 |
| `HeaderHelpers+SyntheticSerializationStubs.swift` | 850 | (a) | ~~`kotlinx.serialization` compatibility~~ **完了・ファイル削除済み**（CLEANUP-STUB-121, 2026-08-06）。target-out として Runtime/ABI ともに除去。 |
| `HeaderHelpers+SyntheticSetStubs.swift` | 0 (deleted) | (b) migrated | **完了（KSP-704、2026-09-16）**: Set/MutableSet の nominal shell と HOF 関連の source-backed 宣言を `Stdlib/kotlin/collections/Set.kt`/`MutableSet.kt`/`SetHOF.kt` に集約し、`HashSet.kt`/`LinkedHashSet.kt` の source-backed nominal declarations と併せて旧合成 Set stub を削除。`size` は property link-name 注釈の制約を private external helper で吸収し、MutableSet の mutation default body は `__kk_mutable_set_*` demoted bridges に Lowering から接続する。Set box の opaque layout に対応する direct size/mutation routing を保持し、既存 Set diff と HashSet/LinkedHashSet 生成ケース 11件で確認済み。 |
| `HeaderHelpers+SyntheticStdlibLoopStubs.swift` | 88 | (b) | ~~`repeat` source migration~~ **完了・ファイル削除済み**（KSP-604、`Stdlib/kotlin/Standard.kt`）。 |
| `HeaderHelpers+SyntheticStringBuilderStubs.swift` | 0 (deleted) | (b) | **完了・ファイル削除済み**（KSP-628）。StringBuilder の合成スタブは bundled Kotlin source へ移行完了。 |
| `HeaderHelpers+SyntheticStringRegistrationHelpers.swift` | 0 (deleted) | (b) | **完了・ファイル削除済み**（KSP-711）。String 登録ヘルパーは Kotlin 側へ移行完了。 |
| `HeaderHelpers+SyntheticStringStubs.swift` | 52 | (c) | **KSP-711 で (c) 昇格**: String/CharSequence の合成関数スタブは全廃（0件）。残存する CharSequence/String nominal shell、supertype 適合、および `String.Companion` アンカー（`+SyntheticStringCompanionHelpers.swift`, `+SyntheticStringEncodingStubs.swift`）は `--no-stdlib` / metadata fallback 用の (c) アンカーとして残置。 |
| `HeaderHelpers+SyntheticStringTypeHelpers.swift` | 0 (deleted) | (c) | ~~String type scaffolding and helper utilities.~~ **完了・ファイル削除済み**（KSP-665）。残存する collection type fallback は `+SyntheticCollectionTypeFallbacks.swift` に分離。 |
| `HeaderHelpers+SyntheticTestStubs.swift` | 178 | (a) | `kotlin.test` test-only compatibility; cleanup outside production stdlib. |
| `HeaderHelpers+SyntheticThreadLocalStubs.swift` | deleted | (b) migrated | KUU-2018: Java `ThreadLocal<T>` and `kotlin.concurrent.getOrSet` are source-backed; Kotlin/Native annotation support remains separate. |
| `HeaderHelpers+SyntheticTypedRangeStubs.swift` | 1090 | (b) | M6 typed range source migration. |
| `HeaderHelpers+SyntheticURIStubs.swift` | 178 | (a) | ~~`java.net.URI`; cleanup candidate.~~ **削除済み** (CLEANUP-STUB-123, 2026-08-14)。公開 URI surface と Path/URL の URI 変換を除去し、Network の HTTP request builder handoff は保持。 |
| `HeaderHelpers+SyntheticURLStubs.swift` | 332 | (a) | ~~`java.net.URL`; cleanup candidate.~~ **削除済み** (CLEANUP-STUB-124, 2026-08-14)。公開 URL surface と URL runtime/ABI exports を除去し、Network の HTTP request builder handoff は保持。 |
| `HeaderHelpers+SyntheticUnsignedRangeStubs.swift` | deleted | (b) | **完了・ファイル削除済み**（KSP-709）。`UIntRange`/`ULongRange` class shells と `start` override は `Stdlib/kotlin/ranges/UIntRange/Stdlib.kt`/`ULongRange/Stdlib.kt`、残余メンバーは既存 bundled RangeHOF/RangeIterators/RangeMembership と progression クラスに集約。`kk_uint_range_*`/`kk_ulong_range_*` public ブリッジは `__kk_` に降格。 |
| `HeaderHelpers+SyntheticUuidStubs.swift` | 888 | (b) | M12 UUID source migration; source exists. |
| `HeaderHelpers+SyntheticW3CDomStubs.swift` | 78 | (a) | Kotlin/JS DOM surface; cleanup candidate. |

KSP-712 time-surface audit confirms that these three files no longer own public
stdlib logic: their remaining registrations are (c) nominal/bootstrap fallback
or hidden runtime/interface-dispatch support. In particular, removing the
`kk_instant_*`/`kk_clock_*`/`__kk_time_source_*` names by string match would break
Instant handle access, OS monotonic time, `TimeSource.asClock()` boxes, or
user-implementable `Clock` itables. The public source-backed declarations and
these retained bridges are covered by the KSP-712 focused regressions.

Mixed files are assigned to the bucket that owns most of the file today. The
notes column calls out sub-blocks that should be split before the final delete or
table migration.

#### KSP-1531: primitive numeric conversion classification (2026-08-23)

KSP-1531 fixes the classification boundary only; it does not change compiler,
runtime, or ABI code. The current public numeric-member bridge surface is 70
symbols: 68 ordinary numeric `@_cdecl` symbols plus the two member conversion
bit bridges `kk_int_to_double_bits` and `kk_float_to_double_bits`. The Runtime
and RuntimeABI sets are equal for this 70-symbol surface. The synthetic file has
39 registrations, which collapse to 32 of those public symbols plus the
synthetic-only identity `kk_int_to_int` (also present only as an ABI-parity
entry). Unsigned receiver registrations are reached through the primitive
conversion lowerer and the corresponding Runtime/ABI entries, not through that
synthetic file.

The reason codes are:

- `C-WIDTH`: compiler-owned fixed-width sign/zero extension, truncation, or
  representation-preserving integer conversion. The current KIR has no typed
  numeric-cast instruction, so these cases still appear as runtime calls or
  copies; `(c)` records the future single-instruction compiler owner rather
  than claiming that migration has already happened.
- `C-FP`: compiler-owned ordinary integer-to-Float/Double or Float-to-Double
  numeric conversion. The current Runtime implementation encodes the result
  for the raw-bit KIR/ABI representation, but it does not add Kotlin-specific
  saturation, NaN handling, or rounding policy.
- `B-CHAR`: Kotlin `Char` code-unit semantics, including the UInt16 narrowing
  and code-value conversions.
- `B-FP-SAT`: Kotlin Float/Double NaN, infinity, range clamp, and truncation
  semantics for integral targets.
- `B-FP-ABI`: IEEE payload/bit transport or Float/Double representation and
  boxing boundary for an explicit bit-representation bridge. Ordinary numeric
  FP conversion remains `C-FP`; a short runtime body is not sufficient to make
  a representation bridge `(c)`.

<!-- KSP-1531-SYMBOLS-BEGIN -->
| Receiver | (c) compiler-residual symbols | (b) stdlib-semantics symbols | Reason | Follow-up owner |
|---|---|---|---|---|
| `Int` | `kk_int_to_byte`, `kk_int_to_float`, `kk_int_to_long`, `kk_int_to_short`, `kk_int_to_ubyte`, `kk_int_to_uint`, `kk_int_to_ulong`, `kk_int_to_ushort` | `kk_int_to_char`, `kk_int_to_double_bits` | `C-WIDTH`; `C-FP`; `B-CHAR`; `B-FP-ABI` | KSP-1536 |
| `Long` | `kk_long_to_byte`, `kk_long_to_double`, `kk_long_to_float`, `kk_long_to_int`, `kk_long_to_short`, `kk_long_to_ubyte`, `kk_long_to_uint`, `kk_long_to_ulong`, `kk_long_to_ushort` | `kk_long_to_char` | `C-WIDTH`; `C-FP`; `B-CHAR` | KSP-1537 |
| `UInt` | `kk_uint_to_byte`, `kk_uint_to_double`, `kk_uint_to_float`, `kk_uint_to_int`, `kk_uint_to_long`, `kk_uint_to_short`, `kk_uint_to_ubyte`, `kk_uint_to_ulong`, `kk_uint_to_ushort` | — (removed; see correction below) | `C-WIDTH`; `C-FP` | KSP-1532 (closed) |
| `ULong` | `kk_ulong_to_byte`, `kk_ulong_to_double`, `kk_ulong_to_float`, `kk_ulong_to_int`, `kk_ulong_to_short`, `kk_ulong_to_ubyte`, `kk_ulong_to_ushort` | — (removed; see correction below) | `C-WIDTH`; `C-FP` | KSP-1533 (closed) |
| `UByte` | `kk_ubyte_to_byte`, `kk_ubyte_to_double`, `kk_ubyte_to_float`, `kk_ubyte_to_int`, `kk_ubyte_to_long`, `kk_ubyte_to_short`, `kk_ubyte_to_uint`, `kk_ubyte_to_ulong`, `kk_ubyte_to_ushort` | — (removed; see correction below) | `C-WIDTH`; `C-FP` | KSP-1534 (closed) |
| `UShort` | `kk_ushort_to_byte`, `kk_ushort_to_double`, `kk_ushort_to_float`, `kk_ushort_to_int`, `kk_ushort_to_long`, `kk_ushort_to_short`, `kk_ushort_to_ubyte`, `kk_ushort_to_uint`, `kk_ushort_to_ulong` | — (removed; see correction below) | `C-WIDTH`; `C-FP` | KSP-1535 (closed) |
| `Float` | — | `kk_float_to_char`, `kk_float_to_int`, `kk_float_to_long`, `kk_float_to_double_bits` | `B-CHAR`; `B-FP-SAT`; `B-FP-ABI` | KSP-1538 |
| `Double` | `kk_double_to_float` | `kk_double_to_char`, `kk_double_to_int`, `kk_double_to_long` | `C-FP`; `B-CHAR`; `B-FP-SAT` | KSP-1538 |
| `Char` | — | `kk_char_to_int`, `kk_char_to_long`, `kk_char_to_uint`, `kk_char_to_ulong` | `B-CHAR` | KSP-1539 |
<!-- KSP-1531-SYMBOLS-END -->

> 2026-09-13 addendum (KSP-1533): while independently investigating the
> `ULong` `toChar` misclassification below (before the KSP-1534 correction
> landed), this same audit caught a second, unrelated bug in the `(c)`-owned
> `ULong` conversions adjacent to `kk_ulong_to_char`: `kk_ulong_to_uint` (see
> the table above, "no current symbol, representation-preserving copy") was
> wired as a same-width `Long<->ULong` style 64-to-64 identity, but
> `ULong.toUInt()` is a 64-to-32 narrowing that needs an actual truncating
> mask. Any `ULong` value with a nonzero high 32 bits (e.g. `ULong.MAX_VALUE`)
> kept its full 64-bit payload, so `toString()` and `==` produced garbage
> while `+` happened to look correct (addition's mandatory 32-bit wraparound
> masks the result regardless of dirty input bits). Fixed by routing to the
> existing `kk_long_to_uint`, which already truncates via
> `UInt32(truncatingIfNeeded:)` on the same raw-register representation — no
> new Runtime/RuntimeABI surface. Regression: `Scripts/diff_cases/strings_numbers.kt`, `CodegenBackendNumericBoundariesTests.
> testNumericBoundaryULongToUIntTruncates`.

The table is grounded in the current implementations. `RuntimeNumericCoercion`
uses fixed-width truncating or representation-preserving operations for the
integer `(c)` group, while its Char and floating-to-Char paths implement code
unit narrowing, NaN/negative handling, upper clamping, and truncation.
`RuntimeNumericCompat` implements floating-to-integral NaN/infinity clamping
and truncation, and its ordinary Float/Double paths encode and decode IEEE
payloads only for the current raw-bit ABI representation. The explicit
`*_to_double_bits` member bridges are classified separately as `B-FP-ABI`.
The bundled `float.kt` and `double.kt` implementations already own
Float/Double-to-UInt/ULong saturation semantics, so those two source-backed API
pairs have no current `kk_float_to_uint`/`kk_float_to_ulong` or
`kk_double_to_uint`/`kk_double_to_ulong` symbol and are not residual bridge
rows.

`CallTypeChecker+MemberCallInferenceRegularPrimitiveSpecials.swift` recognizes
the ordinary primitive conversion targets, with `toChar` fast-path coverage
limited to signed integer receivers. `CallLowerer+LegacyMemberLikeCalls.swift`
`CallLowerer+SafeMemberCalls.swift`, and the top-level route in `CallLowerer.swift`
contain 68 explicit conversion-symbol cases; `kk_float_to_char` and
`kk_double_to_char` are resolved through the registered normal member-call path.
These lowerers otherwise emit KIR `.call`
or representation-preserving `.copy`; `KIRInstruction` currently has no typed
numeric-cast case. Existing `CoercionRuntimeTests` and
`RuntimeMathTests` cover the wrap, truncation, Char, NaN, infinity, and
precision boundaries used by this classification.

The following adjacent surfaces are intentionally excluded from the 70-symbol
set: the six Byte/Short receiver-only runtime bridges in
`RuntimeABISpec+RuntimeOnlyBridge.swift`, `kk_float_to_bits`/
`kk_double_to_bits`, operator-promotion helper `kk_int_to_float_bits`, and the
erased `Number` conversion route owned by KSP-1540. `ULong.toUInt()` and
`ULong.toLong()` are representation-preserving lowerer copies and have no
dedicated `kk_ulong_to_uint`/`kk_ulong_to_long` symbol. The synthetic-only
`kk_int_to_int` is an identity registration and is not a migration target.

Enforcing evidence was collected mechanically from the current tree: the
classification marker contains 70 unique symbols; Runtime `@_cdecl` ordinary
conversion symbols plus the two member bit bridges contain the same 70; the
RuntimeABI NumericConversion/BridgeCoverage union contains the same 70; and
the lowerer inventory contains 68 explicit names plus the two normal-call
Char fallbacks. The synthetic inventory contains 39 registrations / 33 unique
external names, with 32 public symbols plus `kk_int_to_int`. TODO ID
uniqueness, `Scripts/check_todo_ids.sh`, `git diff --check`, and docs marker
set checks are part of this PR. Build, full test, Golden, kotlinc diff, and
runtime ABI execution are intentionally not run because this task changes only
`TODO.md` and this documentation table.

#### KSP-1534 correction: UInt/ULong/UByte/UShort `toChar()` was never real Kotlin API (2026-09-13)

The KSP-1531 table above classified `kk_uint_to_char`, `kk_ulong_to_char`,
`kk_ubyte_to_char`, and `kk_ushort_to_char` as `(b)` stdlib-semantics symbols
each backing a real `toChar()` member on their receiver. That was wrong: none
of Kotlin's four unsigned integer types declare `toChar()`, and none extend
`kotlin.Number` (confirmed empirically against `kotlinc`, which rejects both
`unsignedValue.toChar()` and `val n: Number = unsignedValue` for all four
types with "unresolved reference" / "initializer type mismatch"). The KSP-1531
audit collected symbol names mechanically (present as a Runtime `@_cdecl` and
matched by name in the KIR lowering table) without confirming the call site
was reachable from valid Kotlin source, which is the same "spec mirror ≠
consumer" trap as the dead-code audits elsewhere in this document.

For `UInt`/`ULong`, the `(b)` classification was simply mistaken from the
start — `kswiftc` already rejected `toChar()` on those two receivers (Sema
never resolved a member for them). For `UByte`/`UShort`, the call *did*
resolve, but only as a side effect of BUG-251: `Subtyping.swift`'s `primitive
<: Number` rule listed `.ubyte, .ushort` alongside the genuine `Number`
subtypes (`Int`/`Long`/`Float`/`Double`/`Byte`/`Short`), so `UByte`/`UShort`
inherited the abstract `Number.toChar()` declared in `Number/Stdlib.kt`
(hence the "kotlin.Number.toChar is deprecated" diagnostic on a receiver that
isn't a `Number` at all). BUG-251 removes `.ubyte, .ushort` from that rule;
`kk_uint_to_char`/`kk_ulong_to_char`/`kk_ubyte_to_char`/`kk_ushort_to_char` and
their KIR lowering-table entries are deleted as now-unreachable dead code.
`Tests/CompilerCoreTests/GoldenCases/Diagnostics/unsigned_types_not_number.kt`
locks in the corrected rejection for all four receivers. KSP-1532/1533/1534/
1535 are closed by this correction; there is no remaining `(b)` migration for
any of the four unsigned receiver rows.

This removes 4 symbols from the KSP-1531 count above: the public
numeric-member bridge surface is now 66 (not 70), and the lowerer inventory
is 64 explicit names (not 68). The two member-conversion bit bridges and the
Runtime/RuntimeABI/lowerer parity described there otherwise still hold.

### RF-STUB-002 reference cleanup recipe

`CLEANUP-STUB-033/034` already removed the old PlatformAndJS phase file. RF-STUB-006
now routes the central delegate sequence and the remaining former ExtendedStdlib calls
through `HeaderHelpers+SyntheticBucketedStubRegistry.swift`, where entries are tagged
as (a)/(b)/(c) while preserving historical registration order. The remaining (a) work
should follow the same shape:

1. Remove the registration call from `registerSyntheticDelegateStubs` or the
   relevant phase batch.
2. Delete the stub file, or split the file first if only some declarations are
   target-out.
3. Delete matching `RuntimeABISpec` entries and runtime `@_cdecl` implementations
   that are no longer emitted.
4. Delete Swift tests and `.golden` expectations that only prove the removed
   target-out surface.
5. Run focused Sema/runtime tests for the touched surface, then run golden
   regeneration only for affected cases.

### Follow-up order

1. Small (a) deletions with direct central calls are complete:
   `SyntheticJsAnyStubs`, `SyntheticJsNumberStubs` (CLEANUP-STUB-127/128).
2. Split mixed files before touching their residual parts:
   `SyntheticExperimentalMarkerStubs`, `SyntheticMetaprogAnnotationHelpers`,
   `SyntheticRandomStubs`. `SyntheticTODOAndIOStubs` was split by KUU-587 into
   the responsibility-specific Sequence residual, Native platform, and
   compiler-known Function type registrations.
   `SyntheticAtomicStubs` split complete (KSP-695), and its obsolete entrypoint
   was removed by KSP-696: see the responsibility-specific Atomic rows above.
3. After RF-STDLIB-003, migrate one narrow (b) slice end-to-end and use it as the
   template for the remaining M1-M17 rows.
4. Continue RF-STUB-003 residual table migration only on files classified (c); do not table-drive code
   that is already scheduled for deletion or Kotlin source migration. `SyntheticNativeRefRuntimeSurfaceSpec`
   is the current reference pattern for residual constructor/member/property tables.

### KSP-498: `kotlin.coroutines` / Flow / Channel の (c)/(b) 分類確定

対象は `HeaderHelpers+SyntheticCoroutineRegistry.swift`（上表で (c) 一括計上済み）が橋渡しする Runtime 実装。
1ファイルに (b) 候補と (c) 確定が混在するため、上表のファイル単位より一段細かいシンボル系統単位で分類する。
**本節はコード変更を含まない**（棚卸しと分類の記録のみ）。

#### 対象 Runtime ファイル（2026-07-08 時点で再計測）

| File | Lines | `kk_*` 関数数 | 主な内容 |
|---|---:|---:|---|
| `RuntimeCoroutine.swift` | 3159 | 65 | suspend/continuation、builder (`kxmini_*`)、Job、`coroutineScope`/`supervisorScope` の内部プリミティブ、timing、context の一部 |
| `RuntimeCoroutineContext.swift` | 726 | 18 | `CoroutineContext`、`Dispatchers`、`ExceptionHandler`、`ContinuationInterceptor` |
| `RuntimeCoroutineChannel.swift` | 656 | 10 | `Channel` 全操作 |
| `RuntimeCoroutineFlow.swift` | 1971 | 33 | `Flow`/`SharedFlow`/`StateFlow` |
| `RuntimeAtomic.swift` | 1550 | 91 | `AtomicInt`/`AtomicLong`/`AtomicBoolean`/`AtomicReference`（配列版含む） |
| `RuntimeSync.swift` | 489 | 16 | `Mutex`/`Semaphore`/`ReadWriteLock` |
| `RuntimeGC.swift`（該当関数のみ） | 15（うち対象2） | 2 | coroutine root の GC 登録・解除 |

6ファイル計 233 関数 + `RuntimeGC.swift` の該当2関数でファイル数は 6+1 = **7**（TODO.md の「7 ファイル」に一致）。
関数総数「279」は 2026-07-01 棚卸し時点の値で、その後の dead code 削除（例: `kk_java_atomic_int_asKotlinAtomic`
削除（CLEANUP-STUB-024, #4409）、test-only dead code 削除 #4478）により減少している。以降の数値は本節時点の実測を正とする。

#### スタブ（Sema 宣言）側の現状

TODO.md の「23 スタブファイル」も同じく 2026-07-01 時点の値。2026-07-06 の RF-STUB-005（#4544, commit `8e05a7cd6`）で
`HeaderHelpers+SyntheticCoroutineHelpers.swift`・`HeaderHelpers+SyntheticCoroutinesStubs.swift` 等の分割ファイルが
`HeaderHelpers+SyntheticCoroutineRegistry.swift`（3552 行、上表で (c) 計上済み）へ統合された。`Mutex`/`Semaphore`/
`Channel`/`Flow`/`SharedFlow`/`StateFlow` の宣言は現在すべてこの1ファイルに集約されている。`Atomic` 系宣言は
`HeaderHelpers+SyntheticAtomic*.swift` の責務別ファイル群へ分離され、KSP-696 で旧オーケストレータ
`HeaderHelpers+SyntheticAtomicStubs.swift` は削除された。
**KSP-499 以降が触るスタブファイルはこの2つのみ**（棚卸し時点の分割ファイル群は現存しない）。

#### (c) 残留（`__kk_` 降格のみ）— 118 関数

##### `Continuation.intercepted` source owner と実行モデル（KUU-975）

公開拡張 `fun <T> Continuation<T>.intercepted(): Continuation<T>` の唯一の owner は
`kotlin/coroutines/intrinsics/IntrinsicsNative.kt`。synthetic 宣言を削除し、Kotlin 本体から
private `@KsSymbolName("__kk_continuation_intercepted")` bridge を呼ぶ。
理由コードは **GC・continuation / メモリ表現**: KSwiftK の生成 continuation は Swift 所有の
`RuntimeContinuationState` であり、Kotlin/Native の `ContinuationImpl` ではない。
Kotlin heap の通常の Continuation は Swift object として cast せず同一 handle を返す。
既存の Swift `KKContinuation` の dispatcher adaptation は runtime に残す。
`kk_*` → `__kk_*` は 1 対 1 の降格であり ABI 関数総数は増えない。
`RuntimeABISpec.specVersion` は登録変更から自動再計算される。

KUU-1164 で生成 state に completion context の保持、source-defined interceptor の
interface dispatch、intercepted result cache、完了時の release を追加した。
private bridge は Kotlin source の `ContinuationInterceptor.Key` を受け取り、通常の
source Continuation の context は読まず、生成 state のみ context lookup を行う。
native dispatcher wrapper の resume は元の生成 state に戻る。
Swift `KKContinuation` の dispatcher wrapper は wrapper 自身の再 interception は identity だが、
元 continuation に対する複数回の呼び出しの cache は持たない。
生成 continuation の custom `ContinuationInterceptor` は
[KUU-1164](https://linear.app/kuu/issue/KUU-1164/生成-coroutine-の-intercepted-が-completion-context-の) で対応済み。
通常の source Continuation の identity、context getter 非評価、空 context の生成 continuation、
既存 native dispatcher の resume は Sema/source+artifact 実行テストと kotlinc diff で固定する。

| 系統 | 代表シンボル | 数 | ファイル |
|---|---|---:|---|
| suspend 機構・continuation | `kk_suspend_coroutine`, `kk_coroutine_suspended`, `kk_coroutine_continuation_{factory,new}`, `__kk_coroutine_continuation_{context,resume,resume_with,resume_with_exception}`, `kk_coroutine_state_{enter,exit,get_completion,get_spill,get_thrown_exception,set_completion,set_label,set_spill}`, `kk_create_coroutine_unintercepted`, `kk_start_coroutine_unintercepted_or_return`, `kk_continuation_intercepted`, `kk_continuation_interceptor_intercept_continuation`, `kk_exception_handler_{new,create,invoke}`, `kk_is_cancellation_exception` | 24 | Coroutine / Context |
| builder・Job・構造化並行の内部プリミティブ | `kk_kxmini_{launch,launch_with_cont,launch_with_dispatcher,launch_with_dispatcher_and_cont,launch_with_exception_handler,async,async_await,async_with_cont,run_blocking,run_blocking_with_cont,produce_with_cont}`, `kk_produce`, `kk_job_{join,await_completion,cancel,cancel_with_cause,complete,complete_exceptionally,is_active,is_cancelled,is_completed,is_failed}`, `kk_coroutine_scope_*`(8), `kk_supervisor_scope_*`(3), `kk_coroutine_launcher_arg_{get,set}` | 35 | Coroutine |
| Channel | `kk_channel_{send,receive,is_closed_token}` | 3 | Channel（suspension コア。KSP-678 で残り 7 関数は `Stdlib/kotlin/coroutines/channels/Channels.kt` の (b) ブリッジへ移行。`kk_channel_{create,close,is_closed_for_send,is_closed_for_receive,iterator,iterator_hasNext,iterator_next}` は runtime を残しつつ `@KsSymbolName` ブリッジ経由に降格） |
| timing | `kk_kxmini_delay`, `kk_with_timeout`, `kk_with_timeout_or_null`, `kk_coroutine_yield` | 4 | Coroutine |
| 同期プリミティブ（カーネルコア c-soft 残留） | `kk_mutex_lock`, `kk_mutex_unlock`, `kk_semaphore_acquire`, `kk_semaphore_release` | 4 | Sync | KSP-677 再監査で (b) 9 関数を分離（下記）。ReadWriteLock は CLEANUP-STUB-120 で削除。 |
| context | `kk_context_*`(9), `kk_coroutine_name_{create,get}`, `kk_dispatcher_{default,io,main}`, `kk_with_context{,_full}`, `kk_coroutine_{current_context,cancel,cancel_current,check_cancellation}` | 20 | Context / Coroutine |
| Flow ブリッジ（cold Flow の最小核） | `kk_flow_create`, `kk_flow_emit`, `kk_flow_collect` | 3 | Flow |
| sequence / iterator builder | `__kk_sequence_builder_{yield,yieldAll,build,build_coro}`, `__kk_iterator_builder_{build,build_coro,yield,hasNext,next,hasNext_coro,next_coro}` | 11 | Sequence |
| （参考・別系統だが同性質）GC root 登録 | `kk_register_coroutine_root`, `kk_unregister_coroutine_root` | 2 | GC |

##### 同期プリミティブ 再監査記録（KSP-677, 2026-07-24）

当初の棚卸しは Mutex/Semaphore/Lock/ReadWriteLock の同期系 16 関数をすべて (c) に計上していたが、KSP-677 で再監査し
**(b) 9 / c-soft コア 4 / (a) cleanup 候補 1** に分離した。ReadWriteLock の c-soft コア 2 つは後続の CLEANUP-STUB-120 で削除。ラッパー層（factory・accessor・try・`withLock`/`withPermit`）は
純ロジックで、c-soft カーネルプリミティブ（lock/unlock・acquire/release）の合成として Kotlin source で表現できる。

- **(b) Kotlin 移行済み（9）** — `Sources/CompilerCore/Stdlib/kotlinx/coroutines/sync/Sync.kt` および
  `Sources/CompilerCore/Stdlib/kotlin/concurrent/Lock.kt`:
  - Mutex: `Mutex()`（旧 `kk_mutex_create`）, `Mutex.isLocked`（旧 `kk_mutex_isLocked`）, `Mutex.tryLock`（旧 `kk_mutex_tryLock`）, `Mutex.withLock`（旧 `kk_mutex_withLock`）
  - Semaphore: `Semaphore(permits)`（旧 `kk_semaphore_create`）, `Semaphore.availablePermits`（旧 `kk_semaphore_availablePermits`）, `Semaphore.tryAcquire`（旧 `kk_semaphore_tryAcquire`）, `Semaphore.withPermit`（旧 `kk_semaphore_withPermit`）
  - Lock: `Lock.withLock`（旧 `kk_lock_withLock`）
  - factory/accessor/try 系は demoted `__kk_*` bridge へ委譲（`__kk_mutex_create` 等）。`withLock`/`withPermit` は
    canonical generic `suspend fun <T> ...(action: () -> T): T` で lock/unlock・acquire/release を try/finally 合成し、
    専用 runtime entry（`kk_mutex_withLock`/`kk_semaphore_withPermit`）は削除。`Lock.withLock` は general closure ABI の
    `__kk_lock_withLock` bridge（fnPtr + closure env + `outThrown`）へ委譲する。
- **c-soft コア残留（4）**: `kk_mutex_lock`, `kk_mutex_unlock`, `kk_semaphore_acquire`, `kk_semaphore_release`。
  ReadWriteLock は CLEANUP-STUB-120 で削除済み。
- **(a) cleanup 済み**: 未使用重複だった `kk_reentrant_read_write_lock_new`（`HeaderHelpers+SyntheticReadWriteLockStubs.swift` の
  コンストラクタ登録・Runtime 実体・ABI 登録）は CLEANUP-STUB-100 で削除済み。CLEANUP-STUB-120 で `ReentrantReadWriteLock`
  関連の残り（`kk_read_write_lock_create`/`read`/`write` および合成スタブ・ABI 登録・TypeChecker/KIR 特別処理）も削除済み。

移行に伴い generic 高階関数 `fun <T> f(action: () -> T): T` が Unit 本体ラムダから `T` を推論できないコンパイラバグ
（`KSWIFTK-TYPE-0001`/`KSWIFTK-SEMA-0002`）を同 PR で修正した。ただし `launch { }` 本体からキャプチャ付き suspend 呼び出しを
行う経路は coroutine lowering の feature gap（`KSWIFTK-CORO-0003`, BUG-049）が残るため、`Scripts/diff_cases/coroutines_channels.kt`
で Mutex / Semaphore と structured concurrency の挙動を kotlinc と比較する。

#### (b) 候補と KSP-499 完了結果 — 103 関数 + 新規実装分

| 系統 | 代表シンボル | 数 | ファイル | 備考 |
|---|---|---:|---|---|
| Flow terminal（KSP-499 完了） | `__kk_flow_{to_list,first,single}` | 3 | Flow | `Flow.kt` の suspend source implementation が `collect` bridge を合成する。旧 Runtime entry は内部互換用に降格 |
| Flow terminal（KSP-499 完了） | `__kk_flow_{fold,reduce,count}` | 3 | Flow | bundled Kotlin source に実装し、旧 Runtime entry は `__kk_*` に降格 |
| Flow 合成（KSP-499 完了） | `__kk_flow_{merge,zip,combine,flat_map_concat,flat_map_latest,flat_map_merge}` | 6 | Flow | bundled Kotlin source に実装し、旧 Runtime entry は `__kk_*` に降格 |
| Atomic 全般 | `kk_atomic_{int,long,bool,ref}_*`（scalar + 配列 `*At`） | 91 | Atomic | 詳細は下記 |
| `coroutineScope`/`supervisorScope`（公開ラッパー） | ― | 新規 | ― | 内部は (c) の `kk_coroutine_scope_*`/`kk_supervisor_scope_*` へ委譲する薄い Kotlin 関数にする。primitives 自体は (c) のまま |
| Flow per-element（KSP-499 完了） | `map`/`filter`/`take`/`debounce` | 4 | `Stdlib/kotlinx/coroutines/flow/Flow.kt` | `collect`+`emit` 合成の bundled Kotlin implementation |

KSP-499 の (c)/(b) 境界は `kk_flow_create` / `kk_flow_emit` / `kk_flow_collect` の3 public bridgeに固定した。
`collectLatest`、lifetime、timestamp、および旧 terminal/composition Runtime entry は `__kk_*` internal compatibility bridge として残し、
bundled declaration が存在する operator call を name/provenance intrinsic rewrite が横取りしないことを
`LoweringFlowCodegenTests.testBundledFlowOperatorsWinOverIntrinsicRewrite` で固定した。

現時点の `RuntimeCoroutineFlow.swift` の Flow surface は `@_cdecl` 20件で、public bridge は `kk_flow_create` /
`kk_flow_emit` / `kk_flow_collect` の3件、残る17件（stop/timestamp/collectLatest/lifetime、旧 terminal/composition）は
`__kk_*` internal compatibility bridge である。

**Flow (b) 移行の前提条件（KSP-499 で解決）**: `Sources/CompilerCore/Lowering/CoroutineLoweringPass+Flow.swift`
の `lowerFlowExpressions` は `map`/`filter`/`take`/`transform`/`single`/`takeWhile`/`dropWhile`/`flatMapConcat`/`flatMapMerge`/
`flatMapLatest`/`combine`/`zip`/`merge`/`buffer`/`conflate`/`flowOn`/`debounce`/`sample`/`catch`/`retry`/`retryWhen`/
`toList`/`first` の呼び出しを、**Sema が解決した callee symbol を参照せず**、
「レシーバが flow 由来の式かどうか（`flowExprIDs`/`flowGlobalSymbols` による provenance 追跡）」+「呼び出し名の文字列一致」
だけで `kk_flow_*` へ KIR 構造的に書き換える。したがって、これらの名前を持つ Kotlin 実装を bundled stdlib に追加しても
**Lowering 段階で無条件に上書きされ、呼ばれない**（`FlowLoweringNames` 構造体・その初期化コードに列挙された名前が対象）。
Flow terminal/合成を (b) 化するには、このパスを「対象シンボルが `kk_flow_*` 系の合成スタブ由来と確認できる場合のみ」に
絞るか、対象名を初期化リストから外す変更が**同一 PR で必須**（`docs/stdlib-pipeline.md` の他モジュールで確立している
「.kt を書いて stub/cdecl を消せば移行完了」という Template T はここでは通用しない）。着手前に必ずダミー実装の
差し替えテスト（例: `suspend fun <T> Flow<T>.toList(): List<T> = listOf()` を bundle し、実際の `flowOf(1,2,3).toList()`
の戻り値がダミーの空リストになるかを確認）で再検証すること。

上記の未解決判定は着手前の履歴であり、KSP-499 では解決済みである。現在の lowering は、Sema が解決した
source-backed/bundled declaration を保持し、未解決または synthetic bridge の場合だけ `__kk_*` intrinsic に書き換える。
`Flow.kt` の `map`/`filter`/`toList`/`first`/`fold`/`reduce` が name/provenance rewrite に横取りされないことは、
`LoweringFlowCodegenTests.testBundledFlowOperatorsWinOverIntrinsicRewrite` で固定した。

Atomic の内訳:

- **委譲パターン適用済み**: `get`/`set`/`getAndSet`/`incrementAndGet`/`decrementAndGet`/`addAndGet` に加えて、KSP-671/KSP-688 で
  `fetchAndAdd`/`fetchAndIncrement`/`fetchAndDecrement`（reverse 変種）と `compareAndSet`（`AtomicInt`/`AtomicLong`/`AtomicBoolean`/`AtomicReference`）を
  `Sources/CompilerCore/Stdlib/kotlin/concurrent/AtomicMigration.kt` で Kotlin 化済み。reverse 変種は
  `addAndFetch`/`incrementAndFetch`/`decrementAndFetch` に、`compareAndSet` は `compareAndExchange` に委譲する。
  `AtomicReference` は Kotlin API の契約どおり参照同一性（`===`）で委譲結果を判定する。
  委譲先の `__kk_atomic_{int,long,ref}_{load,store,exchange,incrementAndFetch,decrementAndFetch,addAndFetch,compareAndExchange}` と
  `__kk_atomic_bool_{load,store,exchange,compareAndExchange}` は (c) の内部ブリッジ。`kk_atomic_int_create` と
  `kk_atomic_int_compareAndSet` は `java.util.concurrent.atomic.AtomicInteger` の直接構築サーフェスと共有する互換経路として保持し、
  scalar core の `__kk_*` 降格とは分離する。ただし KSP-672 で member-call / indexed access 解決が
  bundled 拡張を atomic レシーバに限り解決できるようになったため、これらの bundled 委譲ソースは休眠ではなく
  **live**（重複合成スタブは登録スキップされ、`isRuntimeBackedAtomicSyntheticRetainedOverlap` による保持は廃止）。KSP-688 では
  `AtomicBoolean`/`AtomicReference` の `compareAndSet` synthetic stub と `kk_atomic_bool/ref_compareAndSet` 公開経路を削除し、
  `compareAndExchange` の CAS コアだけを残した。KSP-696 では scalar 4型の `compareAndExchange`/lambda 更新系も source-backed 化し、
  旧オーケストレータを削除した。配列 `*At`、NativePtr、package alias、Java互換、hardware CAS/arithmetic coreは残存対象である。
- **残存**: 配列 `*At` の未移行メンバと、上記の互換・共有基盤。`while(true)` CAS loop の `Nothing` 型付けは KSP-CAP-004 で非回帰を確認済み。

#### 未分類・KSP-499 着手前に個別判断が必要な項目 — 18 関数

指示された分類に直接対応がない `RuntimeCoroutineFlow.swift` の残り:

- **SharedFlow/StateFlow（hot flow）**: `kk_mutable_shared_flow_{create,emit,try_emit}`, `kk_mutable_state_flow_{create,emit,try_emit}`,
  `kk_shared_flow_{collect,replay_cache}`, `kk_state_flow_value`, `kk_flow_{share_in,state_in,stopped,release,retain}`（計14関数）。
  replay buffer・購読者管理を伴い Channel に近い可能性があり (c) 寄りと推測するが要検証。
  **KSP-675 で SharedFlow 側は (b) 確定**: `SharedFlow`/`MutableSharedFlow`/`Flow.shareIn` を bundled Kotlin source
  （`Stdlib/kotlinx/coroutines/flow/SharedFlow.kt`）へ移行し、replay buffer と eviction を `MutableList` 上の Kotlin
  状態遷移として表現。`kk_mutable_shared_flow_{create,emit,try_emit}` と `kk_flow_share_in` を削除。
  **KSP-676 で StateFlow 側も (b) 確定**: `StateFlow`/`MutableStateFlow`/`Flow.stateIn` を bundled Kotlin source
  （`Stdlib/kotlinx/coroutines/flow/StateFlow.kt`）へ移行。実装は `MutableList` を使った単一値 replay buffer
  上の Kotlin 状態遷移。`StateFlow` は独立インターフェースとして定義し、`MutableStateFlow` が
  `value` / `replayCache` / `collect` / `tryEmit` / `emit` を実装する。
  `kk_mutable_state_flow_{create,emit,try_emit}` / `kk_state_flow_value` / `kk_flow_state_in` を削除。
  `__kk_flow_stopped` / `__kk_flow_emit_with_timestamp` / `__kk_flow_release` / `__kk_flow_retain` は (c) internal compatibility bridge として残留。
- **Flow builder**: `kk_flow_{as_flow,empty,of}`（計3関数）。`kk_flow_create` + `kk_flow_emit` の合成で (b) 化できる
  可能性が高い。`channelFlow`/`callbackFlow` は KSP-686 で (a)（未実装 API）に分類した。最小実測では real API 形の
  `channelFlow { send(1) }` が `KSWIFTK-SEMA-0023: Unresolved function 'send'`、
  `callbackFlow { trySend(1); close() }` が `trySend`/`close` 未解決で止まり、実装済みの `emit` alias だけが `kk_flow_create`
  経由で動作した（両者とも `1` を出力）。そのため合成 Flow 宣言・Flow/Coroutine lowering 特例・未実装 ABI allowlist を削除し、
  fiction を通常の未解決 API として明示した。
  **KSP-1543 で channelFlow/callbackFlow 側も (b) 確定**（#6597, 2026-09-09 merge）: real `ProducerScope` を
  bundled Kotlin source（`Stdlib/kotlin/coroutines/channels/ProducerScope.kt`）として定義し、`channelFlow`/`callbackFlow`
  を `Stdlib/kotlinx/coroutines/flow/Builders.kt` で `@KsSymbolName("kk_channel_flow_create")` /
  `@KsSymbolName("kk_callback_flow_create")` ブリッジ付き宣言へ移行。per-collection runtime channel に backing された
  cold flow として実装し、`send`/`trySend`/`close` が real API 形で解決される。suspend `ProducerScope` receiver は
  launcher continuation ABI を使うため、`CallTypeChecker` はオーバーロード解決後に bundled 宣言が選ばれた場合のみ
  lambda をマークする（同名のユーザー関数は通常 ABI を維持）。`Scripts/diff_cases/coroutines_flow.kt` が channelFlow/callbackFlow の再利用結果を比較する。
- `__kk_flow_emit_with_timestamp`（1関数）: 用途未確認。将来の `debounce`/`sample` 系実装が必要とする可能性があるため
  KSP-499 後も internal compatibility bridge として保持

## 10. モジュール移行プレイブック

各 M フェーズ（および RF-STDLIB-004/005 の縦切り）は同一手順で回す。
**完了条件は「.kt 実配線 + 合成スタブ削除 + runtime 関数削除または `__kk_*` 降格」**（RF-STDLIB-008）。

1. 相互作用または既知の不一致を `Scripts/diff_cases/<domain>.kt` のケースに追加し、kotlinc E2E で挙動を固定する
2. `.kt` を書く（配置・命名は §6）。ランタイム依存点は `@KsSymbolName` ブリッジで宣言する。
   `Sources/CompilerCore/Stdlib/kotlin/` 配下に置くだけで自動配線される（除外リスト機構は KSP-505 で撤廃済み）
3. 優先規則（§5）により Kotlin 版が解決されることを確認し、**同一 PR で**対応する
   合成スタブ・`CallTypeChecker`/`CallLowerer` の特殊処理・runtime `@_cdecl` を削除
   （または `__kk_*` へ降格）する
4. 検証ゲート（AGENTS.md）: 変更に関係するテスト・Golden・`diff_kotlinc.sh`（対象ケース）を確認し、
   `HeaderHelpers+Synthetic*` 行数と `"kk_` リテラル数が悪化していないことを確認する

進捗メトリクス = (i) `HeaderHelpers+Synthetic*` 合計行数、(ii) `"kk_` リテラル数、
(iii) `interner.resolve == "..."` 数。

## 11. 実装順序

| 順 | タスク | 内容 |
|---|---|---|
| 1 | RF-STDLIB-003 | 優先規則 + 二重定義 warning（§5） |
| 2 | RF-STDLIB-004 | 縦切り第1弾 `StringComparison.kt`（プレイブック §10 のテンプレート化） |
| 3 | RF-STDLIB-006/007 | PhaseTimer 計測（§7）+ golden 決定性の正規化（§8） |
| 4 | `@KsSymbolName` 導入 | ブリッジ注釈 + ABI 突合テスト（§6）。最初にブリッジが必要な縦切りと同時でよい |
| 5 | RF-STDLIB-005 | 縦切り第2弾 `StringSplitJoin.kt`（`kk_string_split*` の `__kk_*` 降格を含む） |
| 6 | RF-STUB-001 | 3分類棚卸し表を §9 に追記 → M1–M17 とCLEANUP-STUB を並列展開 |

## 12. 附録: 並行策定分の統合待ち事項

master 側 (#4483) でも同時期に同テーマの設計メモが独立に書かれていた（`docs/stdlib-pipeline.md` の
add/add コンフリクト）。本文（§1–11、§9 の棚卸し表を除く）と重複する記述は失わないよう本文へ統合済みだが、
以下は本文にない追加提案であり、レビューで採否・統合先を決めること。

> 2026-07-10 更新: 本節の各案は TODO.md でタスク化された — SourceManager origin = KSP-INF-008、
> 専用診断コード = KSP-INF-009、二重定義4象限 = KSP-INF-011、インクリメンタルキャッシュ = KSP-INF-002。

- ~~**コンパイル時間の許容閾値が §7 と異なる**~~: **決着済み**。RF-STDLIB-006 の実測
  （`docs/refactoring-metrics.md` の Bundled Stdlib Injection Cost）に基づき §7 の
  「+100ms トリガー」を正式採用した。
- **SourceManager の origin 概念**: ファイルパスの `__bundled_` prefix 判定だけに依存せず、
  `user` / `bundledStdlib` / `residualStdlib` の 3 値 origin を `SourceManager` に持たせる具体案
  （既存の prefix 判定は互換期間として残す）。golden・diagnostics のソートキーを
  「origin → normalized path → source offset → declaration stable key」の 4 段にする案も含む。
- **専用診断コード**: bundled stdlib の読み込み失敗を、ユーザー入力の `KSWIFTK-SOURCE-0002` とは別に
  `KSWIFTK-SOURCE-0101`（リソースディレクトリ不在）/ `KSWIFTK-SOURCE-0102`（読み込み失敗）として
  切り出す具体案。
- **二重定義の扱いの 4 象限（決着）**: `BundledDeclarationIndex` + `BundledSyntheticStubRegistration.shouldSkipRegistration` で一元化。
  1. **bundled stdlib source vs synthetic stub**: bundled source が存在する `(owner, name, arity)` に対する合成スタブは登録をスキップする（KSP-002 宣言優先規則）。ガード漏れは `KSWIFTK-SEMA-0102` で検出・警告する。
  2. **bundled stdlib source vs residual stdlib source**: 両方とも `SourceOrigin.isBundledStdlib` で収集される `BundledDeclarationIndex` の対象。同 key が衝突した場合は bundled source（`__bundled_*.kt`）を優先し、residual source は宣言面のフォールバックとする。
  3. **user source vs bundled stdlib source**: ユーザー入力が bundled source と同名・同 arity・同 receiver owner の拡張を定義した場合、ユーザー定義を優先する。合成スタブ登録前の `symbols.lookup(fqName:)` と `shouldSkipRegistration` の `receiverOwnerFQName` 解決により実現する。
  4. **user source vs synthetic stub**: ユーザー入力が synthetic stub と同じ member を定義した場合、ユーザー定義を優先する。各 `registerSyntheticXxx` は `symbols.lookup(fqName:)` が `nil` の場合のみ登録する。
  - **合成スタブと bundled Kotlin source の重複**: bundled Kotlin の宣言が登録されている場合は通常の重複判定で合成スタブを抑制する。`joinTo`/`joinToString` の transform overload など、arity だけで判別できない場合は署名も考慮する。`CPointer.get` の lexical extension scope は演算子解決の優先順位を維持するための別の規則である。
- **インクリメンタルキャッシュへの影響**: `IncrementalCompilationCache.computeCurrentFingerprints` に
  bundled/residual stdlib の virtual path + content hash を含める案、`IncrementalBuildConfiguration` へ
  stdlib source manifest hash・opt-out フラグを追加する案、stdlib fingerprint 変更時は当面
  full frontend rebuild に倒す方針。

## 13. 移行ガバナンス（2026-07-10 ギャップ監査で制定）

理想像の明確化: **stdlib は限りなく Pure Kotlin、Swift はコンパイラとしての機能提供に集中する**。
Swift に残ってよいのは (1) 言語コアの組込宣言（Any/Nothing/プリミティブ/演算子/関数型 invoke）、
(2) GC・alloc・boxing・coroutine continuation 機構・型メタデータレジストリ、(3) OS/ハードウェア syscall のみ。
「既に Swift ランタイムに実装があるから」「ロジックが複雑だから」は (c) 残留の理由にならない。

1. **完了 = enforcing**: タスクの完了条件は「enforcing テスト or rg チェックが存在して green」のみ。
   ドキュメント同期・部分検証での完了マークは禁止（教訓: KSP-008 の `--no-stdlib` デッドフラグ、
   KSP-103 のアリティのみ突合）。完了メモには検証コマンドと green 実績を必記する。
2. **ブリッジ入場審査と予算**: `__kk_*` を追加する PR は、理由コード
   （syscall / メモリ表現 / GC・continuation / メタデータ / 性能=実測値添付）+ `RuntimeABISpec` 登録 +
   specVersion 更新 + `__kk_*` 総数メトリクスの悪化理由を必須とする。
   KUU-2068 adds one private bridge, `__kk_objects_equals` (reason: metadata /
   memory representation).
   The runtime owns erased nominal objects' registered `equals` method pointers;
   this bridge forwards their existing exception channel instead of dropping it
   through the non-throwing Any equality intrinsic. Null/identity rules, array
   dispatch, object-array traversal, and canonical floating-array bit
   comparison remain in `java/util/Objects.kt`; the bridge reads erased Float/
   Double box payloads for ordinary boxed equality. `RuntimeABISpec` declares the
   two boxed operands and `outThrown`; its computed `specVersion` changes with
   the new entry. The `__kk_*` export count increases by one; no public `kk_*`
   export is added. Source/fresh-artifact O0/O2 regression tests own the contract.
   KUU-2037 adds one private bridge, `__kk_enum_name`
   (reason: memory representation / metadata).
   Abstract `Enum<*>` and enum-bounded type parameters carry tagged
   `RuntimeIntBox` values; Kotlin cannot read their private entry-name metadata
   as a stored field. The bridge reads the declaration name attached to the
   tagged enum box; erased `toString()` rendering is registered separately.
   Concrete enum receivers keep their per-enum helpers; ABI lowering boxes raw
   enum arguments reaching this bridge after inline expansion.
   Generic and base-Enum extension receiver slots use the same tagged boxing
   boundary as generic value parameters, including imported enum classes.
   Boxing normalizes existing tagged handles back to raw ordinals before
   storing the payload, preserving enum equality after casts and reboxing.
   `RuntimeABISpec` registers the nonthrowing bridge and its
   derived specVersion changes. `__kk_*` count increases by one; `ordinal`
   reuses `kk_unbox_int`. Generic/implicit/safe reads and an overridden
   `toString()` are covered by the `generic_enum_base_properties` case in
   `Scripts/diff_cases/classes_delegation.kt` and the source/artifact O0/O2
   backend regression.
   KUU-2067 adds one private metadata bridge, `__kk_enum_set_class`, to
   recover a classifier from the existing `java.lang.Class` handle forms.
   Enum boxing records classifier IDs as metadata so the immutable Class
   token remains valid after the original entry is released, without requiring
   the optional full reflection records. No object handle is retained there.
   Enum bounds, element checks, mutation, and declaration-order iteration
   remain in bundled `java/util/EnumSet.kt`. The existing `kk_unbox_int`
   bridge reads the boxed ordinal; no new collection storage bridge is added.
   `__kk_*` increases by one, and its RuntimeABISpec registration updates the
   canonical `specVersion` hash. The facade implements `noneOf` and the
   MutableSet surface; the other EnumSet factories and clone are out of scope.
   KUU-1761 adds one private host-information bridge,
   `__kk_io_fs_temporary_directory` (reason: syscall). Kotlin cannot query the
   host environment or `NSTemporaryDirectory`; path construction and separator
   normalization remain in Kotlin. The bridge returns a flat String handle,
   takes no arguments, and has no outThrown slot. `RuntimeABISpec.ioFileSystemFunctions`
   registers it and automatically changes the canonical `specVersion` hash.
   `__kk_*` increases by one. The POSIX test-only adapter reuses public
   `SystemFileSystem.exists` and adds no runtime export or CInterop bypass.
   KUU-1770 adds one compiler startup bridge, `__kk_process_args_from_argv`
   (reason: memory representation). C `int32 argc` and borrowed `char **argv`
   are copied into an owned `RuntimeArrayBox` with UTF-16-compatible string
   boxes before the selected `Array<String>` entry runs. The bridge exposes
   no Kotlin public process API; only the generated C entry wrapper calls it.
   `__kk_*` cdecl count increases by one, with no additional `kk_*` export.
   `RuntimeABISpec.systemFunctions` records the nonthrowing int32/pointer/handle
   ABI; its canonical hash automatically updates `specVersion`.

   KUU-2060 adds one private bridge, `__kk_identity_hash_map_init`
   (reason: memory representation), attaching native reference-keyed Map storage
   to the source-backed `java.util.IdentityHashMap` object. Generic constructors,
   Map conformance, value identity checks, equality, and public members remain
   in Kotlin. Existing Map/view bridges share the backing storage's equality policy;
   ordinary HashMap storage keeps structural equality. `__kk_*` increases by one;
   `RuntimeABISpec.collectionMapFunctions` registers the nonthrowing handle ABI
   and automatically changes the canonical `specVersion` hash.

   KUU-2017 adds one private bridge, `__kk_system_in` (reason: syscall).
   The source-backed `java.lang.System.in` property stores a native standard-input
   stream object without reading stdin during initialization; the
   `kotlin.system.System` compatibility object (reachable via
   `import kotlin.system.System`) delegates to that same stream. Byte reads share
   stdio's cursor with console input. `__kk_*` increases by one;
   `RuntimeABISpec.systemFunctions` registers the ABI and its canonical hash
   updates `specVersion`.

   KUU-2223 adds one private `__kk_system_arraycopy` bridge and two
   `__kk_array_store_exception_new*` constructor bridges (reason: memory
   representation). The source-backed `java.lang.System.arraycopy` and the
   `kotlin.system.System` facade (reachable via `import kotlin.system.System`)
   keep the public API in Kotlin;
   the bridge operates on opaque `RuntimeArrayBox` storage to preserve overlap,
   primitive-array kind checks, and per-element reference-array stores. The
   source-backed `java.lang.ArrayStoreException` constructors create the
   corresponding native throwable box so partial reference copies retain JVM
   behavior. `__kk_*` increases by three with no public `kk_*` export added;
   `RuntimeABISpec.systemFunctions` and `exceptionFunctions` register the
   signatures and update the canonical `specVersion` hash. The pinned
   TheAlgorithms/Kotlin `MergeSort.kt`, a minimal call, and an `Array.copyInto`
   control compile against a fresh `.kklib` at O0/O2; the bundled execution
   regression covers arraycopy behavior at both optimization levels.

   KUU-2016 adds two private constructor bridges, `__kk_input_stream_reader_new`
   and `__kk_buffered_reader_new` (reason: memory representation). The bundled
   Java reader constructors produce native reader handles used by the existing
   read/line/close ABI rather than Kotlin object fields. `__kk_*` increases by
   two; `RuntimeABISpec.fileIOFunctions` registers both signatures and its
   canonical hash updates `specVersion`. The native default decoder remains
   UTF-8. BufferedReader reuses its bootstrap nominal shell and residual
   members; its sole public constructor and close override are owned by the
   bundled declaration, which reuses the existing close member symbol.
   Factory lowering registers Closeable/AutoCloseable interface methods on
   both native reader handles, preserving erased close calls and use cleanup.
   The decoder accepts both existing byte-input box forms, including
   SequenceInputStream; no additional public constructor overload is added.
   KUU-2018 adds four private `__kk_thread_local_*` storage bridges (reason:
   syscall and memory representation): allocation, initialized-state lookup,
   value lookup, and value storage use the native thread identity and GC root
   table. Kotlin owns virtual `initialValue()`, `get()`, and `getOrSet` control
   flow. The two old public `kk_thread_local_*` bridges and synthetic surface
   are removed; `__kk_cdecl_count` increases by four and `kk_cdecl_count`
   decreases by two. No user-facing bridge is added. `specVersion` changes
   automatically through the canonical ABI hash.
   KUU-1973 adds one private bridge, `__kk_kclass_is_runtime` (reason: memory
   representation). The source-backed `KAnnotatedElement.annotations` getter
   must distinguish native KClass boxes from user implementations before
   bypassing interface dispatch. `__kk_*` increases by one;
   `RuntimeABISpec.operatorFunctions` registers the ABI and its canonical hash
   updates `specVersion`.
   KUU-1941 adds one private bridge, `__kk_hash_map_storage` (reason: memory
   representation). HashMap's inherited Kotlin bodies need a stable native
   `RuntimeMapBox` handle, while the outer Kotlin object must retain interface
   dispatch to user overrides. The handle is cached once per object and included
   in child-reference traversal. Generic Map bridges continue to treat that
   outer object as a source implementation. `__kk_*` increases by one;
   `RuntimeABISpec` registers the signature and its canonical hash updates
   `specVersion`.
   KUU-1244 adds two private launch bridges (reason: GC・continuation):
   `__kk_coroutine_scope_launch_context` and its `_with_cont` counterpart.
   A stored suspend block uses the function-value ABI, while a lowered literal
   needs a native continuation with capture and receiver slots. Both enter the
   same child-scope scheduler; the public context/start/block contract is owned
   by bundled `CoroutineScope.launch`. The existing no-stdlib launcher bridges
   remain, so `__kk_*` increases by two. `RuntimeABISpec.coroutineFunctions`
   registers both signatures and the canonical hash updates `specVersion`.
   KUU-1765 adds one private blocking bridge (reason: GC・continuation):
   `__kk_run_blocking_context`. The canonical generic/default context contract
   is owned by bundled `runBlocking`; both literal and stored suspend blocks
   use existing function-value materialization, preserving the opaque capture
   environment and suspend entry point. The bridge owns a fresh scoped Job,
   applies the supplied scheduler to initial and resumed execution, joins its
   children, detaches from the supplied parent and restores ambient bindings.
   No literal-only companion bridge is needed. Existing no-stdlib/borrowed
   invocation entry points remain, so `__kk_*` increases by one and public
   `kk_*` does not increase. `RuntimeABISpec.coroutineFunctions` registers the
   physical `(context, fnOrBox, env, outThrown): intptr` ABI and its canonical
   hash updates `specVersion`. Completion still requires actual targeted
   source/library O0/O2 and Runtime/Core gates; this design alone is not green.
   KUU-1312 adds one private bridge, `__kk_mutable_list_as_reversed` (reason:
   metadata). Read-only and mutable `asReversed` overloads require distinct runtime
   view identities even with the same backing list; Kotlin cannot register the
   native `RuntimeListBox` nominal type. The existing read-only bridge remains,
   so `__kk_*` increases by one. Scope is limited to mutable reversed-view creation;
   `RuntimeABISpec.collectionHOFFunctions` registers the ABI and its canonical hash
   automatically updates `specVersion`.
   KUU-1759 adds one private bridge, `__kk_coroutine_scope_context` (reason:
   GC・continuation / メモリ表現). Coroutine builder, producer and actor receivers
   are native scope/task handles; Kotlin cannot read their captured context and
   retained Job. This bridge returns that receiver's canonical context while
   the public sample selection/timing contract remains in bundled Kotlin.
   `RuntimeABISpec.coroutineFunctions` registers the bridge; withContext entry
   points also declare their existing throwing contract's explicit `outThrown`
   parameter. The canonical hash updates `specVersion`, and `__kk_*` increases
   by one because the legacy ambient-context entry point cannot implement
   receiver-specific context reads.
   KUU-1217 adds one private bridge, `__kk_locale_toString_flat` (reason: memory
   representation). `Locale` constructor fields reside in `RuntimeLocaleBox`,
   not Kotlin object slots; the bridge returns their JVM-style text as a flat
   String. It is shared with Any/print/collection rendering. Public dispatch
   remains in bundled `java/util/Locale.kt`; no synthetic member is added.
   `RuntimeABISpec.localeFunctions` registers the ABI and automatically changes
   the computed `specVersion`. The `__kk_*` export count increases by one.

   KUU-1753 adds five private annotation bridges (reason: メタデータ):
   `__kk_kclass_register_annotation_factory`, `__kk_kcallable_register_annotation_factory`,
   `__kk_kclass_get_annotations_typed`, `__kk_kclass_find_annotation_typed`, and
   `__kk_kcallable_get_annotations_typed`. Native metadata retains producer-owned
   constructor entry points so reflection returns actual Kotlin annotation objects,
   including private types/defaults from a separately compiled library. The three
   typed read operations use the explicit `outThrown` channel. Legacy registration
   and read signatures remain for existing artifacts; their record representation
   does not provide typed Kotlin objects. `RuntimeABISpec.operatorFunctions` and
   `kFunctionFunctions` register all five; the canonical hash updates `specVersion`.
   The `__kk_*` count increases by five because typed reads and factory registration
   require a versioned metadata boundary. Rebuild old stdlib/library artifacts to
   obtain typed getters and factories.

3. **性能エスケープハッチは実測必須**: ベンチ数値（KSP-INF-007 の基盤）を添付できない限り、
   性能を理由とした Swift 残留・(c) 分類を認めない。

4. **Oracle**: Kotlin の E2E 挙動差分は `kotlinc` 実行結果と比較する。ABI 境界は生成コードで検証し、純粋ロジックは Lean の証明と仕様テストで扱う。
5. **Capability Matrix**: 言語機能ブロッカーは KSP-CAP-* として独立起票し、各移行タスクは必要 CAP を
   「前提」に宣言する。「〜が駄目なら中断」文言は CAP 参照へ置換する（ブロッカー先行の原則）。
6. **(c) 分類の理由コードと再審査**: (c) には理由コード（言語コア / 機構 / syscall / 性能）を付与し、
   RF-GOV-004 の四半期監査に (c) 再審査を統合する。c-soft（解除条件 = CAP ID）を正式ステータスとする。
   2026-07-10 再監査の結論: 旧 (c) 計上の4〜5割が最終的に (b) へ移動し、約2,800行 + cinterop 未配線外殻が
   削除候補（詳細は TODO.md の KSP-W6 / CLEANUP-STUB-096〜103）。
7. **移行完了の2点確認**（テンプレート T 手順6）: ①.kt 本体が実ロジック（`= this` 等のフェイク禁止 — 実例: `ranges/RangeCoercion.kt`）
   ②Sema/KIR/Lowering に同名の name-string 特例が残っていない。
   「bundled .kt が存在する = 移行済み」と誤読しないこと（除外リスト機構は KSP-505 で撤廃済みのため、配置しただけで無条件に配線される点に注意）。
8. **本家準拠度・逸脱台帳・ライセンス**: .kt は挙動だけでなく構造も本家 kotlin-stdlib 形を目標とする。
   コンパイラ制約による構造逸脱（例: KSP-466 Random の 1 クラス統合 — KSP-CAP-006 が解消条件）は
   本節配下に台帳化し、CAP 解消時に本家形へ戻す。本家からの移植ファイルには Apache 2.0 帰属ヘッダ +
   リポジトリ NOTICE を付ける（KSP-INF-013）。
9. **タスク運用**: 未完了タスクの削除禁止（`[x]` のみ削除可）。本文から参照される ID は必ず解決可能に保つ
   （M1–M17 / CLEANUP-STUB 個別リスト消失の教訓）。作業中に発見したバグは、症状を再現する最小ケースと回帰テストを含めて同じPR内で修正する。
   同じPRのスコープや安全な修正方針を超える場合は、Linear に理由付きで起票する（AGENTS.md「バグ修正ルール」）。TODO.md には追加しない（並行セッションとの同一箇所挿入コンフリクトの原因になるため）。
10. **粒度**: 1 タスク = 1 PR。目安「削除対象 kk_* ≤ 15・単一責務・golden 更新1回」。
    超えると判明したら枝番でなく新番号で分割する。

### kotlinx-io / kotlinx-coroutines の追加方針（KSP-1586）

`Stdlib/kotlinx/io/` と `Stdlib/kotlinx/coroutines/` も通常の bundled source として
辞書順に注入される。`BundledStdlibOrderingTests.testKotlinxBundledFilenamesAreInjected`
で io core / bytestring / files / unsafe、coroutines core / channels / flow / selects /
sync / test のファイル名を明示的に固定する。これはリソース配線の確認であり、各 API の
実装完了や本家との挙動一致は個別の実装チケットで検証する。

- **expect → 直接宣言**: 単一ターゲットなので `expect`/`actual` の対は対象 platform の
  本体を持つ通常の宣言へ置換する。例: io の `-CommonPlatform.kt` の例外クラス、
  `Core.kt` の POSIX 改行、`SegmentPool.kt` の native no-op pool。
- **sealed → plain interface**: これは一律変換ではない。io の `Source` / `Sink` は
  現在も sealed interface を維持する。`SharedFlow` / `StateFlow` など plain interface
  として提供する面は、sealed の継承制限や exhaustive `when` まで本家同等とは扱わない。
- **Any 契約**: `equals(Any?)` / `hashCode()` / `toString()` は本家の型・値契約を保つ
  （例: `ByteString` の内容比較）。既存の `Job.cancel(cause: Any?)` /
  `completeExceptionally(Any?)` のような広い bridge 契約は、型付き upstream 契約との
  差として扱い、宣言が存在するだけで本家一致を計上しない。
- **縮退意味論**: 実装ファイルと台帳に具体的な差を記録する。現在の SharedFlow /
  StateFlow の `collect` は有限 snapshot、`limitedParallelism` は検証後に同じ dispatcher
  を返す。coroutines-test は実時間の blocking loop を使い、仮想時計の実行メソッドは
  no-op、`runTest` の timeout は未強制。これらを完全な scheduler 対応として報告しない。

JVM diff oracle の jar 選択は import 検出で行う（`requires_kotlinx_io` 相当）。
io 0.9.1 / coroutines 1.10.2 の取得・checksum・手動 classpath の設定は
[`Scripts/README.md`](../Scripts/README.md) を参照。`kotlinx.coroutines.test` は core jar
だけでは提供されないため、test artifact が必要な reference ケースは手動 classpath で
依存一式を供給する。

### 構造逸脱台帳（§13-8）

| ファイル | 逸脱内容 | 本家形 | 解消条件 |
|---|---|---|---|
| `kotlinx/coroutines/selects/Select.kt` / `SelectClauses.kt`（KSP-1579） | 登録順に readiness を poll し、未成立なら `yield()`。`selectUnbiased` も同順序。句登録は `SelectBuilder<R>` の member extension（KUU-962）で callback 戻り型を builder の R に接続する（`clause` 経由でも直接 `onReceive` 等でも同じ R）。builder スコープ外の句呼び出しはトップレベル拡張と登録中 builder の thread-local（`__kk_select_builder_exchange`）を使用する。第一級 channel 句は要素型を `Any?` に消去し、`Deferred<T>.onAwait` 関数は型付きで、第一級 property は `Deferred<*>` / `Any?` に消去する。`Mutex.onLock` の owner は追跡しない | atomic な句登録・選択、unbiased ordering、型付き property、owner-aware mutex | issue で順次評価を許容。builder inference / member extension dispatch は [KUU-954](https://linear.app/kuu/issue/KUU-954/receiver-builder-内のコールバック結果から型引数を推論できないselectbuild-dsl) の推論機構に依存。型付き property・owner-aware Mutex と coroutine scheduler の対応後に本家形へ戻す |
| `random/Random.kt` | 解消済み（`abstract class Random` + `internal class XorWowRandom` + トップレベル `fun Random(seed)` へ復元、PRNG ビット精度を KSP-685 で固定） | `abstract class Random` + `internal class XorWowRandom` + トップレベル `fun Random(seed)` | KSP-CAP-006（クラスと同名トップレベル関数の共存、解消済み）— KSP-685 完了 |
| `kotlin/Throws.kt` | 解消済み（`public annotation class Throws(public vararg val exceptionClasses: KClass<out Throwable>)` へ復元、合成登録を撤廃） | `annotation class Throws(vararg val exceptionClasses: KClass<out Throwable>)` | KSP-CAP-014（bundled source での `vararg val` プロパティと `KClass` 型参照の生成・検証、解消済み）|
| `uuid/Uuid.kt`（KSP-1502） | 解消済み（`private object UuidV7Generator` が `kotlin.concurrent.atomics.AtomicLong` + CAS ループで単調状態を保持する本家形へ復元、`internal fun generateV7(clock: Clock)` をテスト seam として追加。KUU-2690） | `private object UuidV7Generator` が `kotlin.concurrent.atomics.AtomicLong`（`@OptIn(ExperimentalAtomicApi::class)`）を CAS ループで使用 | `kotlin.concurrent.atomics.AtomicLong` の `load()`/`compareAndSet()` の実運用検証済み — KUU-2690 完了 |
| `uuid/Uuid.kt`（KSP-1502） | `generateV7()`/`generateV7NonMonotonicAt()` の乱数を専用 CSPRNG バイト列でなく既存 `random()`（`__kk_uuid_random` ブリッジ）の出力から抽出して転用 | `ByteArray(10)` を `secureRandomBytes()` で都度生成 | 新規ブリッジ追加が§13-2の入場審査コストに見合うと判断された場合（現状は不要と判断） |
| `collections/LinkedHashMap.kt`（KSP-703） | `LinkedHashMap<K, V>` が本来無関係な `MutableMap<K, V>` interface への typealias になっており、diff オラクル（`kotlinc-jvm`）・kotlin-native いずれの本家形とも一致しない。`HashMap()`/`LinkedHashMap()` はどちらも `CollectionLiteralLoweringPass`（`+LookupTables+Map.swift` の `mutableMapConstructorNames`）が名前で認識し runtime map box を直接構築するため、機能上は区別できず `is HashMap`/`is LinkedHashMap` が本来持つべき非対称性がない | diff オラクルの `kotlinc-jvm` では `HashMap`/`LinkedHashMap` は java.util の別クラスで `LinkedHashMap extends HashMap`（実測: `HashMap() is LinkedHashMap<*, *>` は false、`LinkedHashMap() is HashMap<*, *>` は true）。kotlin-native は逆に `HashMap` が `LinkedHashMap` への typealias（`actual typealias LinkedHashMap<K, V> = HashMap<K, V>`）で同一型になるが、diff オラクルには使われない | `LinkedHashSet` と同様に `LinkedHashMap` を concrete class へ昇格し、`class LinkedHashMap<K, V> : HashMap<K, V>` として JVM 参照形の一方向継承（`is HashMap` のみ真）を再現する構造変更。`linkedHashMapRuntimeTypeID` 新設・Sema/Lowering の construction 経路拡張を伴うため独立タスク化が必要 |
| `kotlinx/cinterop/StableRef.kt`（KSP-1217） | `asStableRef()` を通常の型パラメータ版 `fun <T : Any> COpaquePointer.asStableRef(): StableRef<T>` として実装 | `inline fun <reified T : Any> CPointer<*>.asStableRef(): StableRef<T>` | 拡張関数の receiver 型に対する `inline`/`reified` の組み合わせの実績が無いため据え置き。`get()` の unchecked cast で機能的には等価。実績確認・CAP 起票され次第、本家形へ復元 |

#### Scope factory integration boundary

`CoroutineScope.coroutineContext` reads use bundled `__kkScopeContext`: opaque
runtime builder handles read the ambient context, while source objects invoke
their actual interface getter. `__kk_coroutine_scope_is_runtime` adds one internal
ABI entry (MEMORY_REPRESENTATION: runtime handles and Kotlin objects have distinct
layouts); it only queries the existing live-handle registry. Job factories bind
raw jobs to source wrappers and public hierarchy queries preserve live wrapper
identity without retaining a wrapper through its job.

`CoroutineContext.Element.key`, `Job.key`, and `CoroutineDispatcher.key` reads
use bundled `__kkCoroutineElementKey` for the same representation boundary.
Native jobs/tasks return `Job.Key` and scheduler handles return
`ContinuationInterceptor.Key`; source objects invoke their actual key getter.
`__kk_job_is_runtime` is an internal MEMORY_REPRESENTATION bridge that identifies
raw job/task objects, excluding Kotlin wrappers with their own getter slots.
### Coroutine nominal/master integration

`CoroutineContext.get`, `fold`, `plus`, and `minusKey` preserve source-defined
overrides through the stable context itable slots (0–3), falling back to the
native fixed-key representation for runtime handles. `fold` converts its split
callback ABI into a Kotlin function value before invoking a source override.
`__kk_context_plus_dispatch` adds one internal MEMORY_REPRESENTATION bridge
for this boundary; the `+` and `+=` operators use the same throwing dispatch
as `plus`, emitted before try/catch lowering.

`__kk_dispatcher_immediate` bridges the memory representation of scheduler tags
(`Dispatchers.Main`) and source-defined `MainCoroutineDispatcher` objects. The
compiler passes the generated getter slot; tags return themselves and Kotlin
objects retain virtual getter dispatch. This adds one `__kk_*` bridge (reason:
memory representation) without changing scheduler behavior.

Inherited `ContinuationInterceptor.get`/`minusKey` calls on native dispatchers
select the source-backed Kotlin default using `__kk_dispatcher_default_method`;
the compiler supplies its function pointer instead of assigning fixed itable
slots. Kotlin receivers retain their resolved overrides and thrown channels.
`__kk_is_native_dispatcher` lets these defaults avoid the Kotlin `key` getter
for native tags/handles while keeping polymorphic-key logic in Kotlin. The two
new `__kk_*` entries are memory-representation bridges: native schedulers have
no source-object layout, and neither bridge implements context-key semantics.

`__kk_dispatcher_named` exposes Default, IO, and Unconfined as named runtime
objects (KUU-1300), preserving identity after erasure to `Any` without confusing
integer values with scheduler tags. This adds one internal bridge with reason
`MEMORY_REPRESENTATION`: native dispatchers have no Kotlin object layout or
`toString` vtable. Objects resolve to the existing scheduler tags for coroutine
context operations, retaining the object handle for element identity and fold.
IO and Unconfined retain their existing Default scheduler compatibility;
this bridge does not implement a separate IO pool or an unconfined event loop.


### Prepared KUU-1732 atomicfu private kernel admission

The actual-source registration proposal adds eight `__kk_atomicfu_*` entries
and no public `kk_*` entries. Reason codes are syscall (blocking monotonic waits
and real thread ownership), memory representation (opaque native kernel objects
owned by normal Kotlin fields), and GC/TLS (stable per-thread Kotlin wrapper
factory/root and destructor). Public API selection, Duration conversion,
annotations, factories, arrays, retry operations, Trace callback evaluation and
nominal identity remain bundled Kotlin source. No performance exception is
claimed. `RuntimeABISpec.atomicfuSynchronizationFunctions` registers all exact
signatures and updates computed specVersion; direct Runtime tests cover those
contracts.
This admission is prepared and unexecuted, not an enforcing-green completion.

### KUU-1768 source reference-vararg storage and component metadata

This ABI change is proposed and requires the focused Core/Runtime gates and the
nine strict JVM-backed source/library fixtures at O0/O2 before completion.
The source/artifact combine and combineTransform controls also verify that
each upstream update reaches the transform through the live latest-value core.
Source-backed reference-vararg bodies and constructor properties store the same
`Array<out T>` handle. Primitive varargs retain their primitive arrays; runtime
`kk_*`/`__kk_*` bridges retain their existing List payload contract. Metadata keeps
the declaration element type and `isVararg`; reflection invokers accept one whole
array per vararg. Ordinary named/spread calls copy, ordinary Array-shaped callable
invoke and reflective whole-array calls preserve the supplied array identity.
Declaration defaults preserve a stored default array and use the ordinary mask.

Four private entries are added, with §13-2 reasons **metadata / memory
representation**. `__kk_array_component_type` interns immutable classifier/child
IDs, `__kk_array_tag_component` installs allocation component metadata once,
`__kk_kparameter_set_array_component` attaches the declaration's erased component
to private KParameter metadata, and `__kk_array_new_same_component` allocates a
null-filled copy destination while preserving its source component. Public
Kotlin copy bounds, iteration and copying remain in `ArrayContentAndCopy.kt`.
Only the last entry has an internal Kotlin external declaration; the other three
are compiler-emitted language/metadata operations. RuntimeABISpec registers all
four signatures; its derived specVersion changes. `__kk_*` count increases by
four, with no public Kotlin declaration or alternate API owner added.

A `sourceVarargStorageABI: "array-v1"` manifest field is required for project
`.kklib` artifacts, including cached and packaged stdlib artifacts. Missing or
unsupported markers are rejected at import with KSWIFTK-LIB-0034; rebuild from
source with a compatible compiler. Official Kotlin/Native `.klib` readers are
unchanged. Current source-backed
reified producers append class-token then component-descriptor slots, in declared
reified-index order; the default mask follows both. Class-token encodings and
runtime-bridge reified arities retain their prior meaning. A lambda captures the
two descriptors in one rooted Pair and decodes them internally; this adds no
receiver slot, object field, public type parameter, return box or member layout.
The reified descriptor is limited to actual whole-array component validation and
does not replace Kotlin KType or general runtime type-check tokens.

Component validation uses allocation descriptors, including typed empty arrays,
primitive/reference classification, erased bounds and recursively nested arrays.
It never substitutes element sampling for an unknown component. Nullability is
erased for reference-array components as on the JVM; declaration argument
nullability checks remain separate. Casts and generic function return types never install or overwrite
allocation components; unknown components cannot be inferred from a return type. Legacy arrays without allocation descriptors
cannot enter a new strictly checked reflective reference-vararg parameter.


V5 source boundary controls keep the existing String.format private List bridges
by adapting each public Array vararg through asList. Collection/List.toTypedArray
uses inline reified allocation, including typed empty arrays. Generic array
slice/reversal and provided-array collection copies preserve the source array's
actual component. The earlier non-reified Flow snapshot loops used explicit
Object-array storage through a private Kotlin helper. KUU-2739 later replaced
those loops with a live latest-value core; each transform receives a fresh
Object array, and zip pairs values during collection. New imported inline bodies
recover physical Array/primitive-array parameters and every raw class/component Int slot;
legacy and runtime-bridge descriptors retain their class-only interpretation.
Direct default suppliers and two-reified functions have strict source/library
fixtures, including captured descriptors and last-position default masks. These
remain proposed controls until the new candidate executes them.


Inline default-stub descriptors recover the same physical packed value types as
ordinary imported inline bodies, after explicit member-extension leading values;
their already explicit class/component words and final mask remain Int. Generic
ordinary String, Int and nullable scalar adapters allocate reference storage using the inferred element
component while retaining declaration-based primitive/reference classification.
Kotlin 2.3.10 rejects an Array-shaped scalar callable-reference context after a
failed packed match, for both generic and concrete nested-array varargs. These
are negative Core controls. Legal concrete nested normal scalar calls and packed
callable references have separate strict JVM-backed component/identity controls;
their failed earlier reference inputs and diagnostics remain immutable evidence.
The new real producer fixture also requires the inline vararg default-stub body,
so its library consumer observes the physical parameter-type override path.

Component lowering keeps one active TypeID/SymbolID path across bound erasure
and nested reference arrays, with at most 64 active type nodes. Cyclic or deeper
imported metadata yields component 0, which propagates to its parents without
inventing an Any classifier. This is a malformed/unsupported metadata guard,
not a claim that a cyclic Kotlin source bound is legal. KParameter registration
retains unknown component 0 as a rejecting sentinel; callBy rejects explicit
arrays and cannot construct omitted reference-vararg arrays from this metadata.
Valid descriptors, reified component slots, primitive arrays, optional default
masks and the existing private runtime ABI signatures are unchanged. Direct
metadata controls and invocation counters remain proposed until executed.


### KUU-1763 Apple IO draft bridge admission

This proposed Apple-only SDK surface adds 43 private `__kk_foundation_*`
entry points. Reasons: OS/SDK syscall dispatch, native byte/pointer memory
representation and GC/ARC callback leases. The six public IO extension bodies
and stream state/segment logic stay Kotlin. RuntimeABISpec registers all
signatures in appleFoundationFunctions; canonical specVersion changes
computationally. No public Kotlin IO behavior is moved into a Swift collection
or stream model. ByteArray storage creates a native mirror only on typed
addressOf, and all Kotlin array access paths reconcile it.

SDK retention follows the existing owner's lifecycle: kk_alloc owners sweep,
retained RuntimeObjectBox owners explicitly release. This is not an automatic
boxed-object GC or general ObjC importer implementation. Strict SDK type/ABI
checks and six Source/library/producer-consumer O0/O2 lanes remain unexecuted.
No KUU-1763 API/test state may become VERIFIED based on this draft. CF opaque
pointee typing, general foreign-object ingress/subclass protocol import, and
cross-GC/ARC cycles remain documented review dependencies. The prepared macOS
workflow is PR-triggered and also permits manual dispatch; no candidate execution is claimed.

### KUU-2062 JVM class mapping bridge admission

KUU-2062 adds `Class<T : Any>.kotlin: KClass<T>` and
`KClass<T : Any>.javaPrimitiveType: Class<T>?` in `kotlin/jvm/JvmClassMapping.kt`.
The two private entries `__kk_class_kotlin` and `__kk_kclass_java_primitive_type`
have the §13-2 reason **metadata / memory representation**: native Class boxes
and interned KClass type tokens have no Kotlin object-slot representation.
This increases `__kk_*` by two, leaves public `kk_*` unchanged, and updates the
canonical ABI specVersion hash through RuntimeABISpec registration. Generic
types, nullable results and getter selection remain source-backed. The bridges
only translate runtime classifiers; Nothing maps to JVM void, while Unit,
unsigned types and ordinary reference classes return null. Focused Sema, runtime
and executable source/artifact O0/O2 regressions live in the JvmClassMapping tests.

### KUU-2375 JVM declared constructor lookup bridge admission

`java.lang.Class<T>.getDeclaredConstructor(vararg parameterTypes: Class<*>)` is
source-backed and returns the registered `Constructor<T>` handle whose JVM
erased parameter class tokens match the request. `__kk_kconstructor_set_parameter_type`
records those tokens during constructor metadata registration, and
`__kk_class_declared_constructor` performs the lookup against the opaque Class
and constructor handles. Enum constructor metadata includes the JVM synthetic
`String` name and `Int` ordinal parameters before the declared Kotlin parameters.
These two private entries have the §13-2 reason **metadata / memory
representation**: Native Class and Constructor values are opaque runtime
handles, while exact lookup requires their corresponding type metadata. This
increases `__kk_*` by two with no public `kk_*` additions; RuntimeABISpec
registration updates the canonical ABI specVersion.

### #27306 Native case-sensitive string search

The §13-2 reasons for `__kk_string_search_flat` are memory representation and
measured performance. Native owns the borrowed ASCII bytes and the UTF-16
cache. One nonthrowing entry handles both search directions, increasing
`__kk_*` by one and leaving the public `kk_*` count unchanged. Registration
in `RuntimeABISpec` updates the derived `specVersion`. Custom `CharSequence`
receivers, character needles and case folding stay in Kotlin.

On Linux x86-64 with Swift 6.3 and the search function compiled with `-O`,
a warmed runtime call took 3.67 ms forward and 3.10 ms backward to miss
`xyz` in one million ASCII `a` characters. Searching for `風車` in
`日本語の文章ですよね` repeated 40,000 times took 1.17 ms and 1.03 ms.
These are median process CPU times per call over 11 batches of five,
excluding string construction and first cache fill. They measure the
runtime entry point in isolation. The issue reports about 440 ms and
220 ms respectively for whole-program forward misses on similar inputs.
