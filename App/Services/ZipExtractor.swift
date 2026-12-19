import Foundation
import Compression

enum ZipExtractorError: Error, LocalizedError {
    case notAZip
    case unsupportedMethod(Int)
    case corruptEntry(String)
    case unsafePath(String)

    var errorDescription: String? {
        switch self {
        case .notAZip: return "File bukan arsip ZIP/.wapp yang valid."
        case .unsupportedMethod(let m): return "Metode kompresi ZIP tidak didukung: \(m)."
        case .corruptEntry(let name): return "Entri ZIP rusak: \(name)."
        case .unsafePath(let name): return "Path tidak aman di dalam arsip: \(name)."
        }
    }
}

/// Minimal ZIP extractor (stored + deflate) for .wapp packages, using Apple's Compression framework.
enum ZipExtractor {
    static func extract(zipAt sourceURL: URL, to destination: URL) throws {
        let bytes = [UInt8](try Data(contentsOf: sourceURL))
        guard bytes.count >= 22 else { throw ZipExtractorError.notAZip }

        func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

        // Locate End Of Central Directory record.
        var eocd = -1
        let lowerBound = max(0, bytes.count - 65_557)
        var i = bytes.count - 22
        while i >= lowerBound {
            if u32(i) == 0x0605_4b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipExtractorError.notAZip }

        let entryCount = u16(eocd + 10)
        var cursor = u32(eocd + 16)
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let rootPath = destination.standardizedFileURL.path

        for _ in 0..<entryCount {
            guard cursor + 46 <= bytes.count, u32(cursor) == 0x0201_4b50 else {
                throw ZipExtractorError.notAZip
            }
            let method = u16(cursor + 10)
            let compressedSize = u32(cursor + 20)
            let uncompressedSize = u32(cursor + 24)
            let nameLength = u16(cursor + 28)
            let extraLength = u16(cursor + 30)
            let commentLength = u16(cursor + 32)
            let localOffset = u32(cursor + 42)
            let nameBytes = Array(bytes[(cursor + 46)..<(cursor + 46 + nameLength)])
            let name = String(decoding: nameBytes, as: UTF8.self)
            cursor += 46 + nameLength + extraLength + commentLength

            if name.hasPrefix("__MACOSX/") || name.hasSuffix(".DS_Store") { continue }
            if name.hasPrefix("/") || name.split(separator: "/").contains("..") {
                throw ZipExtractorError.unsafePath(name)
            }

            let target = destination.appendingPathComponent(name).standardizedFileURL
            guard target.path.hasPrefix(rootPath) else { throw ZipExtractorError.unsafePath(name) }

            if name.hasSuffix("/") {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }

            guard localOffset + 30 <= bytes.count, u32(localOffset) == 0x0403_4b50 else {
                throw ZipExtractorError.corruptEntry(name)
            }
            let dataStart = localOffset + 30 + u16(localOffset + 26) + u16(localOffset + 28)
            guard dataStart + compressedSize <= bytes.count else { throw ZipExtractorError.corruptEntry(name) }
            let compressed = Array(bytes[dataStart..<(dataStart + compressedSize)])

            let output: [UInt8]
            switch method {
            case 0:
                output = compressed
            case 8:
                output = try inflate(compressed, expectedSize: uncompressedSize, name: name)
            default:
                throw ZipExtractorError.unsupportedMethod(method)
            }

            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(output).write(to: target, options: [.atomic])
        }
    }

    private static func inflate(_ input: [UInt8], expectedSize: Int, name: String) throws -> [UInt8] {
        if expectedSize == 0 { return [] }
        guard !input.isEmpty else { throw ZipExtractorError.corruptEntry(name) }
        var output = [UInt8](repeating: 0, count: expectedSize)
        let written = input.withUnsafeBufferPointer { src in
            output.withUnsafeMutableBufferPointer { dst in
                // COMPRESSION_ZLIB in Apple's Compression framework is raw DEFLATE (RFC 1951), as used by ZIP.
                compression_decode_buffer(dst.baseAddress!, expectedSize, src.baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { throw ZipExtractorError.corruptEntry(name) }
        return output
    }
}
