class_name VRHash
extends RefCounted
## Fixed 32-bit integer hashing (murmur3-style) so seeds never depend on Godot's Variant hash.

static func fmix(intHash: int) -> int:
	intHash = intHash & 0xFFFFFFFF
	intHash = ((intHash ^ (intHash >> 16)) * 0x85EBCA6B) & 0xFFFFFFFF
	intHash = ((intHash ^ (intHash >> 13)) * 0xC2B2AE35) & 0xFFFFFFFF
	return (intHash ^ (intHash >> 16)) & 0xFFFFFFFF


static func combine(intValuesArray: Array) -> int:
	var intHash := 0x9E3779B9
	for intValue in intValuesArray:
		var intKey := int(intValue) & 0xFFFFFFFF
		intKey = (intKey * 0xCC9E2D51) & 0xFFFFFFFF
		intKey = ((intKey << 15) | (intKey >> 17)) & 0xFFFFFFFF
		intKey = (intKey * 0x1B873593) & 0xFFFFFFFF
		intHash = (intHash ^ intKey) & 0xFFFFFFFF
		intHash = ((intHash << 13) | (intHash >> 19)) & 0xFFFFFFFF
		intHash = (intHash * 5 + 0xE6546B64) & 0xFFFFFFFF
	return fmix(intHash ^ intValuesArray.size())


## 0..1 from a hash.
static func unit(intValuesArray: Array) -> float:
	return float(combine(intValuesArray) & 0xFFFFFF) / 16777216.0
