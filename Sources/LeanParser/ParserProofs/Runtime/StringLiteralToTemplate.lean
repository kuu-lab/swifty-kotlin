import ParserProofs.StringLiteralToTemplate

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.StringLiteralScanFFI

open ParserProofs.StringLiteralScan

@[extern "kswiftk_lean_string_literal_read_token"]
opaque readStringToken (context index : USize) : UInt64

def tag (raw : UInt64) : Nat := (raw >>> 60).toNat

def payload (raw : UInt64) : Nat := (raw &&& 0x0FFFFFFFFFFFFFFF).toNat

def decodeQuote (raw : UInt64) : Option QuoteKind :=
  match tag raw with
  | 1 => some .regular
  | 2 => some .raw
  | 3 => some (.multiDollar (payload raw))
  | 4 => some (.multiDollarRaw (payload raw))
  | _ => none

def decodeToken (raw : UInt64) : Token :=
  match tag raw with
  | 1 => .quote .regular
  | 2 => .quote .raw
  | 3 => .quote (.multiDollar (payload raw))
  | 4 => .quote (.multiDollarRaw (payload raw))
  | 5 => .templateExpressionStart
  | 6 => .templateExpressionEnd
  | 7 => .templateSimpleNameStart
  | 8 => .eof
  | _ => .other

def callbackInput (context count : USize) : Input :=
  ⟨count.toNat, fun index => decodeToken (readStringToken context index.toUSize)⟩

def stopCode : Stop → UInt64
  | .closingQuote => 0
  | .endOfInput => 1
  | .unterminatedInterpolation => 2
  | .fuelExhausted => 3

def encodeResult (result : Result) : UInt64 :=
  (result.endIndex.toUInt64 <<< 4) |||
    stopCode result.stop |||
    (if result.interpolations.simpleName then 4 else 0) |||
    (if result.interpolations.expression then 8 else 0)

@[export kswiftk_lean_string_literal_scan]
def scanFrom (context count start : USize) (delimiter : UInt64) : UInt64 :=
  match decodeQuote delimiter with
  | none => UInt64.ofNat 18446744073709551615
  | some quote =>
    if start.toNat > count.toNat then UInt64.ofNat 18446744073709551615
    else
      let input := callbackInput context count
      let result := scanBody input quote start.toNat 0 {} (input.count - start.toNat + 1)
      encodeResult result

end ParserProofs.Runtime.StringLiteralScanFFI
end

section
namespace ParserProofs.Runtime.StringTemplateConversion

open ParserProofs.StringTemplateLowering

structure Input where
  hasType : Bool
  exactString : Bool
  stringBase : Bool
  nullable : Bool

structure Result where
  kind : UInt64

-- @describe word ParserProofs.Runtime.StringTemplateConversion.run
def run (input : Input) : Result := ⟨
  match conversion input.hasType input.exactString input.stringBase input.nullable with
  | .identity => 0
  | .nullableString => 1
  | .runtime => 2
⟩

end ParserProofs.Runtime.StringTemplateConversion
end

section
namespace ParserProofs.Runtime.StringTemplateLowering

open ParserProofs.StringTemplateLowering

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.StringTemplateLowering.run
def run (input : ScanInput) : ScanResult := ⟨(plan input.bytes).foldl (fun words step =>
  match step with
  | .literal index => words.push 0 |>.push (UInt64.ofNat index)
  | .interpolate index => words.push 1 |>.push (UInt64.ofNat index)
  | .empty => words.push 2 |>.push 0
  | .useFirst => words.push 3 |>.push 0
  | .concatenate right => words.push 4 |>.push (UInt64.ofNat right)) #[]⟩

end ParserProofs.Runtime.StringTemplateLowering
end
