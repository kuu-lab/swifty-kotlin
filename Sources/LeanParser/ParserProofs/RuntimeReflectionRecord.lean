namespace ParserProofs.RuntimeReflectionRecord

inductive RecordInputs where
  | none
  | nominal
  | function
  | constructor
  deriving DecidableEq

def recordInputs : Nat → RecordInputs
  | 1 | 2 | 3 | 4 | 5 => .nominal
  | 7 => .function
  | 8 => .constructor
  | _ => .none

inductive SignatureLookup where
  | materialize
  | knownOnly
  deriving DecidableEq

def signatureLookup (hasIndex : Bool) : SignatureLookup :=
  if hasIndex then .knownOnly else .materialize

inductive AritySource where
  | zero
  | signature
  | index
  deriving DecidableEq

structure CallableProjection where
  aritySource : AritySource
  isSuspend : Bool
  isInline : Bool
  deriving DecidableEq

def projectCallable (hasIndex hasSignature signatureSuspend symbolSuspend inlineSymbol : Bool) :
    CallableProjection :=
  if hasSignature then
    ⟨.signature, signatureSuspend, inlineSymbol⟩
  else if hasIndex then
    ⟨.index, symbolSuspend, inlineSymbol⟩
  else
    ⟨.zero, false, false⟩

theorem indexedSignatureLookupNeverMaterializes : signatureLookup true = .knownOnly := rfl

theorem legacySignatureLookupMaterializes : signatureLookup false = .materialize := rfl

theorem knownSignatureTakesPrecedence (hasIndex signatureSuspend symbolSuspend inlineSymbol : Bool) :
    projectCallable hasIndex true signatureSuspend symbolSuspend inlineSymbol =
      ⟨.signature, signatureSuspend, inlineSymbol⟩ := rfl

theorem indexSuppliesFallback (signatureSuspend symbolSuspend inlineSymbol : Bool) :
    projectCallable true false signatureSuspend symbolSuspend inlineSymbol =
      ⟨.index, symbolSuspend, inlineSymbol⟩ := rfl

theorem missingSignatureAndIndexClearCallableMetadata (signatureSuspend symbolSuspend inlineSymbol : Bool) :
    projectCallable false false signatureSuspend symbolSuspend inlineSymbol =
      ⟨.zero, false, false⟩ := rfl

end ParserProofs.RuntimeReflectionRecord
