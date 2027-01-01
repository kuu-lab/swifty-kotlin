# Wasm JS の時計

ブラウザまたは Node で単調時計と現在時刻の両方を使う場合は、コンパイル時に次のフラグを指定し、実行時にホスト関数を渡します。片方だけ使う場合は、対応するフラグだけを指定できます。

```sh
.build/debug/kswiftc --target wasm32-js -Xruntime wasm-js-monotonic-clock \
  -Xruntime wasm-js-realtime-clock probe.kt -o probe.wasm
```

Swift から直接使う場合は `WasmEmitter.emitModule` の `jsClocks` に `[.monotonic, .realtime]` を指定します。既定値は空です。有効にした時計も、モジュール内に対象の呼び出しや関数参照がなければインポートされません。

## ホスト関数

[Scripts/wasm_js_clocks.mjs](../Scripts/wasm_js_clocks.mjs) はブラウザと Node の両方で使える ES モジュールです。次の例では `bytes` にコンパイル済みの Wasm バイナリを渡します。

```js
import * as kswiftk from "./Scripts/wasm_js_clocks.mjs";

const { instance } = await WebAssembly.instantiate(bytes, { kswiftk });
```

| 実行時フラグ | インポート名 | Wasm 型 | Kotlin での用途 |
| --- | --- | --- | --- |
| `wasm-js-monotonic-clock` | `kswiftk.monotonic_nanos` | `() → i64` | `TimeSource.Monotonic.markNow`、経過時間の読み取り、`measureNanoTime`、`measureTime`、`measureTimedValue` |
| `wasm-js-realtime-clock` | `kswiftk.realtime_nanos` | `() → i64` | `measureTimeMillis`、`System.currentTimeMillis` |
| `wasm-js-realtime-clock` | `kswiftk.realtime_instant` | `() → (i64, i64)` | `Clock.System.now` |

単調時計は任意の固定起点からの経過ナノ秒を返します。Node では `process.hrtime.bigint()`、ブラウザでは `performance.now()` を使います。ブラウザのミリ秒値は整数部と小数部に分け、1 ナノ秒未満を切り捨てます。実際の精度はホストに依存し、連続した読み取りが同じ値になることがあります。日時の調整は経過時間に影響しません。

単調時計を使う `__kk_system_nanoTime` と `__kk_system_getTimeNanos` はナノ秒を返します。`__kk_system_getTimeMicros` は同じ読み取りを `Long.MAX_VALUE` に制限してから 1,000 で割ります。

`realtime_nanos` では `Date.now()` が返す Unix エポックからのミリ秒を `BigInt` に変換し、1,000,000 倍してホストのナノ秒単位に合わせます。`__kk_system_currentTimeMillis` と `__kk_system_getTimeMillis` は WASI と同じく符号なしのまま 1,000,000 で割り、端数を切り捨てます。時計の補正で読み取りが前回より小さくなることがあります。エポックより前の時刻は付属の関数が例外で通知します。

`Clock.System.now()` は `realtime_instant` を 1 回呼び、エポック秒とナノ秒の調整値を符号付き 64 ビットの `BigInt` 2 個の配列で受け取ります。付属の関数は `Date.now()` のミリ秒値を商と余りに分けるため、エポックより前の時刻も表現できます。`Instant.fromEpochSeconds` と同じ処理で、たとえば `[0n, -1n]` は秒が −1、ナノ秒が 999,999,999 になります。`Instant` の範囲を超える場合はその上限または下限になります。独自の関数では両方の値がそれぞれ符号付き 64 ビットの範囲に収まることを確認してください。

`monotonic_nanos` と `realtime_nanos` を独自に実装する場合は符号なし 64 ビット範囲のナノ秒を JavaScript の `BigInt` で返してください。読み取り 1 回につきホスト関数を 1 回呼び出します。単調時計は Kotlin の `Long.MAX_VALUE` を超えた読み取りを `Long.MAX_VALUE` に丸めます。Wasm の `i64` への変換では範囲外の上位ビットが失われるため、ホスト側で負数や 64 ビットを超える入力を拒否してください。付属の関数は無効な値や利用できない時計を例外で通知します。

## 機能が利用できない場合

フラグなしで時計を参照すると、既存の未対応呼び出しの診断 `KSWIFTK-WASM-0001` が出ます。実行開始点から直接到達する未対応の呼び出しは `KSWIFTK-WASM-0006` で出力を拒否します。必要なホスト関数がないとインスタンス化に失敗し、読み取り時の例外は呼び出し元に伝わります。

WASI は引き続き `wasi_snapshot_preview1.clock_time_get` を使います。ホスト関数を使わない単独の [JS エクスポート差分テスト](../Scripts/diff_cases/README.md) の条件も変わりません。
