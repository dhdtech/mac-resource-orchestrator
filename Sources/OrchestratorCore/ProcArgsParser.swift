import Foundation

/// Parses the payload returned by `sysctl` with `KERN_PROCARGS2` for a pid.
/// Layout: 4-byte host-endian argc, NUL-terminated executable path, NUL padding,
/// then `argc` NUL-terminated argv strings. Malformed or truncated payloads yield
/// whatever complete arguments are available and never trap.
public enum ProcArgsParser {
    public static func parse(_ data: Data) -> [String] {
        guard data.count > 4 else { return [] }
        var argc: Int32 = 0
        withUnsafeMutableBytes(of: &argc) { dst in
            _ = data.copyBytes(to: dst, from: 0..<4)
        }
        guard argc > 0 else { return [] }

        let bytes = [UInt8](data)
        var index = 4

        // Skip the executable path (NUL-terminated).
        while index < bytes.count && bytes[index] != 0 { index += 1 }
        guard index < bytes.count else { return [] }
        index += 1
        // Skip padding NULs between the path and argv[0].
        while index < bytes.count && bytes[index] == 0 { index += 1 }

        var args: [String] = []
        args.reserveCapacity(Int(argc))
        for _ in 0..<argc {
            guard index < bytes.count else { break }
            let start = index
            while index < bytes.count && bytes[index] != 0 { index += 1 }
            guard index < bytes.count else { break } // truncated, no terminating NUL
            if index > start {
                args.append(String(decoding: bytes[start..<index], as: UTF8.self))
            } else {
                args.append("")
            }
            index += 1
        }
        return args
    }
}
