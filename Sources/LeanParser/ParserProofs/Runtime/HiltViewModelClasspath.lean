/- Typed scan bridge for AndroidX Hilt classpath compatibility. The byte
   stream is little-endian. Strings are UInt64 byte lengths followed by UTF-8
   bytes. Method flags are bit 0 static, bit 1 protected, bit 2 package-private. -/
import ParserProofs.HiltViewModel

namespace ParserProofs.Runtime.HiltViewModelClasspath

open ParserProofs.HiltViewModel

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  compatible : UInt8
  version : UInt64
  rejection : UInt64
  reifiedPlusOne : UInt64
  ownerPlusOne : UInt64
  factoryPlusOne : UInt64
  modelPlusOne : UInt64
  observations : UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64 bytes pos
  if afterLength + count <= bytes.length then
    let text ← stringOfBytes ((bytes.drop afterLength).take count)
    some (text, afterLength + count)
  else none

def hasBit (flags bit : Nat) : Bool :=
  bit != 0 && (flags / bit) % 2 == 1

def readMethod (bytes : List UInt8) (pos : Nat) : Option (MethodRow × Nat) := do
  let (name, afterName) ← readString bytes pos
  let (descriptor, afterDescriptor) ← readString bytes afterName
  let (flags, finish) ← readU64 bytes afterDescriptor
  some (⟨name, descriptor, hasBit flags 1, hasBit flags 2, hasBit flags 4⟩, finish)

def readMethods (bytes : List UInt8) (pos : Nat) : Nat → Option (List MethodRow × Nat)
  | 0 => some ([], pos)
  | count + 1 => do
    let (method, next) ← readMethod bytes pos
    let (methods, finish) ← readMethods bytes next count
    some (method :: methods, finish)

def statusOf (present : Bool) : Nat → FacadeStatus
  | 1 => .nonKotlin
  | 2 => .kotlinNonFile
  | 3 => .kotlinFile
  | _ => if present then .nonKotlin else .missing

def readClassInput (bytes : List UInt8) (pos : Nat) : Option (ClassInput × Nat) := do
  let (presentWord, afterPresent) ← readU64 bytes pos
  if presentWord != 0 && presentWord != 1 then none
  let present := presentWord == 1
  let (statusWord, afterStatus) ← readU64 bytes afterPresent
  let (owner, afterOwner) ← readString bytes afterStatus
  let (methodCount, afterCount) ← readU64 bytes afterOwner
  let (methods, finish) ← readMethods bytes afterCount methodCount
  some (⟨present, statusOf present statusWord, owner, methods⟩, finish)

def parseInput (bytes : List UInt8) : Option ClasspathFacts := do
  let (schema, afterSchema) ← readU64 bytes 0
  if schema != 1 then none
  let (composeWord, afterCompose) ← readU64 bytes afterSchema
  if composeWord != 0 && composeWord != 1 then none
  let (hiltFacade, afterHilt) ← readClassInput bytes afterCompose
  let (localOwner, afterLocal) ← readClassInput bytes afterHilt
  let (viewModelFacade, finish) ← readClassInput bytes afterLocal
  if finish == bytes.length then
    some ⟨composeWord == 1, hiltFacade, localOwner, viewModelFacade⟩
  else none

def versionTag : Version → UInt64
  | .none => 0
  | .legacy => 1
  | .keyed => 2

def rejectionTag : Rejection → UInt64
  | .none => 0
  | .noComposeRuntime => 1
  | .incompleteFacade => 2
  | .reifiedWrongStaticness => 3
  | .reifiedInaccessible => 4
  | .unsupportedKeyedVersion => 5
  | .missingReified => 6
  | .missingOwnerAccessor => 7
  | .missingFactory => 8
  | .missingViewModel => 9

def plusOne : Option Nat → UInt64
  | none => 0
  | some index => UInt64.ofNat (index + 1)

def encode (wellFormed : UInt8) (selection : Selection) : ScanResult :=
  ⟨wellFormed,
   if selection.compatible then 1 else 0,
   versionTag selection.version,
   rejectionTag selection.rejection,
   plusOne selection.reifiedIndex,
   plusOne selection.ownerIndex,
   plusOne selection.factoryIndex,
   plusOne selection.modelIndex,
   UInt64.ofNat selection.observations⟩

def malformed : ScanResult :=
  encode 0 (incomplete .missingReified 0)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => malformed
  | some facts => encode 1 (selectClasspath facts)

end ParserProofs.Runtime.HiltViewModelClasspath
