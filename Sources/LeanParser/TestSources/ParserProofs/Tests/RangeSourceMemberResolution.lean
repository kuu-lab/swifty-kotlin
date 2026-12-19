import ParserProofs.SemaReceiverExtension

namespace ParserProofs.Tests.RangeSourceMemberResolution

open ParserProofs.RangeSourceMemberResolution

example : markerKind false none true false false false true false .int = some .ulongRange := by decide
example : markerKind false none true false false false false true .long = some .uintRange := by decide
example : markerKind false none true false false false false false .long = some .longRange := by decide
example : markerKind false none true false true false false false .int = none := by decide
example : markerKind true none true false false false true false .int = none := by decide
example : memberCallReceiverKind (some .uintRange) true = some .uintProgression := by decide
example : memberCallReceiverKind (some .ulongRange) true = some .ulongProgression := by decide
example : lookupTypeKind (some .ulongProgression) = some .ulongProgression := by decide
example : lookupTypeKind (some .iterable) = none := by decide
example : decodeReceiverKind (encodeReceiverKind .charProgression) = some .charProgression := by decide

end ParserProofs.Tests.RangeSourceMemberResolution
