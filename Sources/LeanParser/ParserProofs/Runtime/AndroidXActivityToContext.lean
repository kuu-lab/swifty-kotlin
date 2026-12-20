import ParserProofs.AndroidXActivityToContext

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
/- Record-shaped AndroidX activity `viewModels` lowering plan for the
   generated word binding. -/

namespace ParserProofs.Runtime.AndroidXActivityViewModelCallPlan

open ParserProofs.AndroidXActivityViewModel

structure Input where
  hasProvidedValue : Bool
  hasReceiverExpression : Bool
  hasImplicitExtension : Bool
  hasReifiedType : Bool
  hasFactoryArgument : Bool

structure Result where
  apply : Bool
  error : CallError
  receiverSource : ReceiverSource
  copyProvidedFactory : Bool
  nullCheckFactory : Bool
  storeArgumentCount : UInt64
  lazyArgumentCount : UInt64
  receiverConversionFirst : Bool
  fallbackBeforeToken : Bool
  storeBeforeLazy : Bool

def encode (plan : CallPlan) : Result :=
  ⟨plan.error == .none,
   plan.error,
   plan.receiverSource,
   plan.copyProvidedFactory,
   plan.nullCheckFactory,
   UInt64.ofNat plan.storeArgumentCount,
   UInt64.ofNat plan.lazyArgumentCount,
   plan.receiverConversionFirst,
   plan.fallbackBeforeToken,
   plan.storeBeforeLazy⟩

-- @describe word ParserProofs.Runtime.AndroidXActivityViewModelCallPlan.run
def run (input : Input) : Result :=
  encode (planCall {
    hasProvidedValue := input.hasProvidedValue
    hasReceiverExpression := input.hasReceiverExpression
    hasImplicitExtension := input.hasImplicitExtension
    hasReifiedType := input.hasReifiedType
    hasFactoryArgument := input.hasFactoryArgument
  })

end ParserProofs.Runtime.AndroidXActivityViewModelCallPlan
end

section
/- Typed scan bridge for AndroidX activity `viewModels` classpath
   compatibility. The byte stream is little-endian. Strings are UInt64 byte
   lengths followed by UTF-8 bytes. Method flags are bit 0 static, bit 1
   protected, and bit 2 package-private. Class status is 0 missing, 1
   non-Kotlin, 2 Kotlin non-file, or 3 Kotlin file facade. The schema carries
   the facade class input, then the store producer, the default-factory
   producer, and the ViewModelLazy class inputs in guard order. -/

namespace ParserProofs.Runtime.AndroidXActivityViewModelClasspath

open ParserProofs.AndroidXActivityViewModel

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  compatible : UInt8
  rejection : UInt64
  observations : UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := bytes.toByteArray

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
  let (facade, afterFacade) ← readClassInput bytes afterSchema
  let (storeProducer, afterStore) ← readClassInput bytes afterFacade
  let (defaultFactoryProducer, afterDefault) ← readClassInput bytes afterStore
  let (lazyModel, finish) ← readClassInput bytes afterDefault
  if finish == bytes.length then
    some ⟨facade, storeProducer, defaultFactoryProducer, lazyModel⟩
  else none

def rejectionTag : Rejection → UInt64
  | .none => 0
  | .incompleteFacade => 1
  | .missingEntry => 2
  | .missingStoreConstructor => 3
  | .missingDefaultFactoryConstructor => 4
  | .missingLazyConstructor => 5

def encode (wellFormed : UInt8) (selection : Selection) : ScanResult :=
  ⟨wellFormed,
   if selection.compatible then 1 else 0,
   rejectionTag selection.rejection,
   UInt64.ofNat selection.observations⟩

def malformed : ScanResult :=
  encode 0 (incomplete .missingLazyConstructor 0)

-- @describe word ParserProofs.Runtime.AndroidXActivityViewModelClasspath.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => malformed
  | some facts => encode 1 (selectClasspath facts)

end ParserProofs.Runtime.AndroidXActivityViewModelClasspath
end

section
/- Typed scan bridge for classifying one candidate AndroidX activity
   `viewModels` facade method. The byte stream is little-endian: schema,
   owner, method name, descriptor, and flags. Strings are UInt64 byte lengths
   followed by UTF-8 bytes. Flag bit 0 is the JVM static bit. -/

namespace ParserProofs.Runtime.AndroidXActivityViewModelMethodIdentity

open ParserProofs.AndroidXActivityViewModel

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  entryShape : UInt8
  staticEntry : UInt8

def byteArrayOf (bytes : List UInt8) : ByteArray := bytes.toByteArray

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

def parseInput (bytes : List UInt8) : Option (String × String × String × Bool) := do
  let (schema, afterSchema) ← readU64 bytes 0
  if schema != 1 then none
  let (owner, afterOwner) ← readString bytes afterSchema
  let (name, afterName) ← readString bytes afterOwner
  let (descriptor, afterDescriptor) ← readString bytes afterName
  let (flags, finish) ← readU64 bytes afterDescriptor
  if finish == bytes.length then some (owner, name, descriptor, hasBit flags 1) else none

-- @describe word ParserProofs.Runtime.AndroidXActivityViewModelMethodIdentity.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨0, 0, 0⟩
  | some (owner, name, descriptor, isStatic) =>
    let shape := ParserProofs.AndroidXActivityViewModel.entryShape owner name descriptor
    ⟨1, if shape then 1 else 0, if shape && isStatic then 1 else 0⟩

end ParserProofs.Runtime.AndroidXActivityViewModelMethodIdentity
end

section
/- Record-shaped AndroidX Context service lowering plan for the generated
   word binding. -/

namespace ParserProofs.Runtime.AndroidXContextServiceCallPlan

open ParserProofs.AndroidXContextService

structure Input where
  hasProvidedValue : Bool
  hasReceiverExpression : Bool
  hasImplicitExtension : Bool
  hasReifiedType : Bool

structure Result where
  apply : Bool
  error : CallError
  receiverSource : ReceiverSource
  argumentCount : UInt64
  receiverFirst : Bool
  classTokenSecond : Bool
  usesExpressionType : Bool

def encode (plan : CallPlan) : Result :=
  ⟨plan.error == .none,
   plan.error,
   plan.receiverSource,
   UInt64.ofNat plan.argumentCount,
   plan.receiverFirst,
   plan.classTokenSecond,
   plan.usesExpressionType⟩

-- @describe word ParserProofs.Runtime.AndroidXContextServiceCallPlan.run
def run (input : Input) : Result :=
  encode (planCall {
    hasProvidedValue := input.hasProvidedValue
    hasReceiverExpression := input.hasReceiverExpression
    hasImplicitExtension := input.hasImplicitExtension
    hasReifiedType := input.hasReifiedType
  })

end ParserProofs.Runtime.AndroidXContextServiceCallPlan
end

section
/- Typed scan bridge for AndroidX Context service classpath compatibility.
   The byte stream is little-endian. Strings are UInt64 byte lengths followed
   by UTF-8 bytes. Method flags are bit 0 static, bit 1 protected, and bit 2
   package-private. Class status is 0 missing, 1 non-Kotlin, 2 Kotlin non-file,
   or 3 Kotlin file facade. -/

namespace ParserProofs.Runtime.AndroidXContextServiceClasspath

open ParserProofs.AndroidXContextService

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  compatible : UInt8
  rejection : UInt64
  entryPlusOne : UInt64
  methodPlusOne : UInt64
  observations : UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := bytes.toByteArray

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
  let (facade, afterFacade) ← readClassInput bytes afterSchema
  let (contextWord, afterContext) ← readU64 bytes afterFacade
  if contextWord != 0 && contextWord != 1 then none
  let (compat, finish) ← readClassInput bytes afterContext
  if finish == bytes.length then
    some ⟨facade, contextWord == 1, compat⟩
  else none

def rejectionTag : Rejection → UInt64
  | .none => 0
  | .incompleteFacade => 1
  | .missingEntry => 2
  | .missingContext => 3
  | .missingCompatClass => 4
  | .missingCompatMethod => 5

def plusOne : Option Nat → UInt64
  | none => 0
  | some index => UInt64.ofNat (index + 1)

def encode (wellFormed : UInt8) (selection : Selection) : ScanResult :=
  ⟨wellFormed,
   if selection.compatible then 1 else 0,
   rejectionTag selection.rejection,
   plusOne selection.entryIndex,
   plusOne selection.methodIndex,
   UInt64.ofNat selection.observations⟩

def malformed : ScanResult :=
  encode 0 (incomplete .missingCompatMethod none 0)

-- @describe word ParserProofs.Runtime.AndroidXContextServiceClasspath.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => malformed
  | some facts => encode 1 (selectClasspath facts)

end ParserProofs.Runtime.AndroidXContextServiceClasspath
end

section
/- Typed scan bridge for classifying one candidate AndroidX Context service
   facade method. The byte stream is little-endian: schema, owner, method name,
   descriptor, and flags. Strings are UInt64 byte lengths followed by UTF-8
   bytes. Flag bit 0 is the JVM static bit. -/

namespace ParserProofs.Runtime.AndroidXContextServiceMethodIdentity

open ParserProofs.AndroidXContextService

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  entryShape : UInt8
  staticEntry : UInt8

def byteArrayOf (bytes : List UInt8) : ByteArray := bytes.toByteArray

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

def parseInput (bytes : List UInt8) : Option (String × String × String × Bool) := do
  let (schema, afterSchema) ← readU64 bytes 0
  if schema != 1 then none
  let (owner, afterOwner) ← readString bytes afterSchema
  let (name, afterName) ← readString bytes afterOwner
  let (descriptor, afterDescriptor) ← readString bytes afterName
  let (flags, finish) ← readU64 bytes afterDescriptor
  if finish == bytes.length then some (owner, name, descriptor, hasBit flags 1) else none

-- @describe word ParserProofs.Runtime.AndroidXContextServiceMethodIdentity.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨0, 0, 0⟩
  | some (owner, name, descriptor, isStatic) =>
    let shape := ParserProofs.AndroidXContextService.entryShape owner name descriptor
    ⟨1, if shape then 1 else 0, if shape && isStatic then 1 else 0⟩

end ParserProofs.Runtime.AndroidXContextServiceMethodIdentity
end
