# Wasm JS の既定の乱数シード

`kotlin.random.Random.Default` の初期化時に Web Crypto からシードを取得するには、コンパイル時に `-Xruntime wasm-js-random-seed` を指定します。Swift から `WasmEmitter.emitModule` を呼ぶ場合は `jsRandomSeed: true` にします。

```sh
.build/debug/kswiftc --target wasm32-js -Xruntime wasm-js-random-seed probe.kt -o probe.wasm
```

ブラウザや Web Crypto をグローバルに公開する Node では、[付属の ES モジュール](../Scripts/wasm_js_random.mjs) を次のように渡します。

```js
import { random_seed } from "./Scripts/wasm_js_random.mjs";

const { instance } = await WebAssembly.instantiate(bytes, { kswiftk: { random_seed } });
```

グローバルに公開していない Node では、`import { webcrypto } from "node:crypto"` で取得し、`kswiftk` に `{ random_seed: () => random_seed({ crypto: webcrypto }) }` を渡せます。[時計のホスト関数](wasm-js-clocks.md) を併用するときは同じ `kswiftk` オブジェクトに含めます。

## ホスト関数の契約

`kswiftk.random_seed` は引数を取らず `i64` を返します。付属の関数は呼び出しごとに `crypto.getRandomValues` で 8 バイトを取得し、リトルエンディアンの符号付き 64 ビット整数として `BigInt` で返します。成功、失敗にかかわらず一時バッファを消去します。取得に失敗した場合は例外が伝わります。独自に実装する場合も、暗号学的に安全な乱数源を使用し、取得できない場合は例外を投げてください。

`Random(seed)` は従来通り明示したシードを使います。`Random.Default` が返す疑似乱数列は暗号用途には使えません。

## フラグと診断

このフラグは既定で無効です。時計のフラグから独立しており、有効でも `__kk_random_seed_entropy` を使わないモジュールにはインポートが追加されません。無効なときは未対応呼び出しの診断 `KSWIFTK-WASM-0001` が出ます。実行開始点から直接到達する未対応呼び出しは `KSWIFTK-WASM-0006` で出力を拒否します。必要な関数を渡さない場合はインスタンス化に失敗します。WASI は引き続き `wasi_snapshot_preview1.random_get` を使います。
