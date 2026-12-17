// An ID's color, the same in every Tributaries component that draws IDs (see
// "Colors" in tributaries-proto's README): in HSV, the hue is the CRC-32 of
// the ID's UTF-8 bytes, mod 360 degrees, with saturation 0.65 and value 0.95.
// "d1" is hue 22°, #f28f55.

/// An ID's hue, from 0 to 1.
public func hue(for id: String) -> Double {
    Double(crc32(id) % 360) / 360
}

/// The saturation of every ID's color.
public let idSaturation = 0.65

/// The brightness (HSV value) of every ID's color.
public let idBrightness = 0.95

private let crcTable: [UInt32] = (0..<256).map { n in
    var c = UInt32(n)
    for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    return c
}

/// CRC-32 (the zlib and PNG one) of a string's UTF-8 bytes.
func crc32(_ text: String) -> UInt32 {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in text.utf8 {
        crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
    }
    return crc ^ 0xFFFF_FFFF
}
