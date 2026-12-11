import ParserProofs.RangeSourceMemberResolution

namespace ParserProofs.Tests.RangeSourceMemberResolution

open ParserProofs.RangeSourceMemberResolution

example : markerKind false none true false false false true false .int = some .ulongRange := by native_decide
example : markerKind false none true false false false false true .long = some .uintRange := by native_decide
example : markerKind false none true false false false false false .long = some .longRange := by native_decide
example : markerKind false none true false true false false false .int = none := by native_decide
example : markerKind true none true false false false true false .int = none := by native_decide
example : memberCallReceiverKind (some .uintRange) true = some .uintProgression := by native_decide
example : memberCallReceiverKind (some .ulongRange) true = some .ulongProgression := by native_decide
example : lookupTypeKind (some .ulongProgression) = some .ulongProgression := by native_decide
example : lookupTypeKind (some .iterable) = none := by native_decide
example : decodeReceiverKind (encodeReceiverKind .charProgression) = some .charProgression := by native_decide

end ParserProofs.Tests.RangeSourceMemberResolution
