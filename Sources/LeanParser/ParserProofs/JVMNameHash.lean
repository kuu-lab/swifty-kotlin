/-! MD5-derived JVM value-class method-name suffixes. -/
namespace ParserProofs.JVMNameHash

abbrev JHBytes := List UInt8

structure JHState where
  a : UInt32
  b : UInt32
  c : UInt32
  d : UInt32
  deriving DecidableEq

def jhInitialState : JHState :=
  { a := 0x67452301, b := 0xefcdab89, c := 0x98badcfe, d := 0x10325476 }

private def jhConstants : Array UInt32 := #[3614090360,3905402710,606105819,3250441966,4118548399,1200080426,2821735955,4249261313,1770035416,2336552879,4294925233,2304563134,1804603682,4254626195,2792965006,1236535329,4129170786,3225465664,643717713,3921069994,3593408605,38016083,3634488961,3889429448,568446438,3275163606,4107603335,1163531501,2850285829,4243563512,1735328473,2368359562,4294588738,2272392833,1839030562,4259657740,2763975236,1272893353,4139469664,3200236656,681279174,3936430074,3572445317,76029189,3654602809,3873151461,530742520,3299628645,4096336452,1126891415,2878612391,4237533241,1700485571,2399980690,4293915773,2240044497,1873313359,4264355552,2734768916,1309151649,4149444226,3174756917,718787259,3951481745]

private def jhShifts : Array UInt32 := #[7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20,4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21]

private def asciiBytes (text : String) : JHBytes :=
  text.toUTF8.toList

/-- Append the MD5 bit padding and the 64-bit little-endian bit length. -/
def jhPad (bytes : JHBytes) : Array UInt8 := Id.run do
  let bitLength := UInt64.ofNat (bytes.length * 8)
  let mut padded := bytes.toArray
  padded := padded.push 128
  while padded.size % 64 != 56 do
    padded := padded.push 0
  for i in [0:8] do
    padded := padded.push (((bitLength >>> UInt64.ofNat (i * 8)) &&& 255).toUInt8)
  return padded

private def jhBlockWords (bytes : Array UInt8) (offset : Nat) : Array UInt32 := Id.run do
  let mut words : Array UInt32 := Array.replicate 16 0
  for i in [0:16] do
    let position := offset + 4 * i
    let word := bytes[position]!.toUInt32 |||
      (bytes[position + 1]!.toUInt32 <<< 8) |||
      (bytes[position + 2]!.toUInt32 <<< 16) |||
      (bytes[position + 3]!.toUInt32 <<< 24)
    words := words.set! i word
  return words

private def jhRotateLeft (value : UInt32) (shift : UInt32) : UInt32 :=
  (value <<< shift) ||| (value >>> (32 - shift))

private def jhCompress (state : JHState) (words : Array UInt32) : JHState := Id.run do
  let mut a := state.a
  let mut b := state.b
  let mut c := state.c
  let mut d := state.d
  for i in [0:64] do
    let (f, g) :=
      if i < 16 then
        ((b &&& c) ||| ((~~~b) &&& d), i)
      else if i < 32 then
        ((d &&& b) ||| ((~~~d) &&& c), (5 * i + 1) % 16)
      else if i < 48 then
        (b ^^^ c ^^^ d, (3 * i + 5) % 16)
      else
        (c ^^^ (b ||| (~~~d)), (7 * i) % 16)
    let x := a + f + jhConstants[i]! + words[g]!
    let previousD := d
    d := c
    c := b
    b := b + jhRotateLeft x jhShifts[i]!
    a := previousD
  return { a := state.a + a, b := state.b + b, c := state.c + c, d := state.d + d }

private def jhWordBytes (word : UInt32) : List UInt8 :=
  [word.toUInt8, (word >>> 8).toUInt8, (word >>> 16).toUInt8, (word >>> 24).toUInt8]

/-- The 16-byte little-endian MD5 digest. All arithmetic is UInt32 arithmetic. -/
def jhDigest (input : JHBytes) : List UInt8 := Id.run do
  let padded := jhPad input
  let mut state := jhInitialState
  for block in [0:padded.size / 64] do
    state := jhCompress state (jhBlockWords padded (block * 64))
  return jhWordBytes state.a ++ jhWordBytes state.b ++ jhWordBytes state.c ++ jhWordBytes state.d

private def jhBase64UrlByte (index : Nat) : UInt8 :=
  if index < 26 then
    UInt8.ofNat (65 + index)
  else if index < 52 then
    UInt8.ofNat (97 + index - 26)
  else if index < 62 then
    UInt8.ofNat (48 + index - 52)
  else if index == 62 then
    45
  else
    95

private def jhSixBits (byte : UInt8) : Nat := byte.toNat % 64

/-- Encode exactly five bytes as seven padding-free URL-safe Base64 bytes. -/
def jhEncodeFirstFive (bytes : List UInt8) : List UInt8 :=
  match bytes with
  | [b0, b1, b2, b3, b4] =>
    let n0 := b0.toNat / 4
    let n1 := (b0.toNat % 4) * 16 + b1.toNat / 16
    let n2 := (b1.toNat % 16) * 4 + b2.toNat / 64
    let n3 := jhSixBits b2
    let n4 := b3.toNat / 4
    let n5 := (b3.toNat % 4) * 16 + b4.toNat / 16
    let n6 := (b4.toNat % 16) * 4
    [jhBase64UrlByte n0, jhBase64UrlByte n1, jhBase64UrlByte n2, jhBase64UrlByte n3,
      jhBase64UrlByte n4, jhBase64UrlByte n5, jhBase64UrlByte n6]
  | _ => []

/-- The JVM ABI suffix: URL-safe unpadded Base64 of the first five MD5 bytes. -/
def jhSuffix (input : JHBytes) : List UInt8 :=
  jhEncodeFirstFive ((jhDigest input).take 5)

theorem jhSuffix_is_base64url_first_five_md5_bytes (input : JHBytes) :
    jhSuffix input = jhEncodeFirstFive ((jhDigest input).take 5) := by
  rfl

theorem jhMd5_empty_digest :
    jhDigest [] =
      [0xd4, 0x1d, 0x8c, 0xd9, 0x8f, 0x00, 0xb2, 0x04,
       0xe9, 0x80, 0x09, 0x98, 0xec, 0xf8, 0x42, 0x7e] := by
  native_decide

theorem jhMd5_abc_digest :
    jhDigest (asciiBytes "abc") =
      [0x90, 0x01, 0x50, 0x98, 0x3c, 0xd2, 0x4f, 0xb0,
       0xd6, 0x96, 0x3f, 0x7d, 0x28, 0xe1, 0x7f, 0x72] := by
  native_decide

theorem jhSuffix_empty_concrete :
    jhSuffix [] = asciiBytes "1B2M2Y8" := by
  native_decide

theorem jhSuffix_unicode_concrete :
    jhSuffix (asciiBytes "é") = asciiBytes "Zt3Nl88" := by
  native_decide

end ParserProofs.JVMNameHash
