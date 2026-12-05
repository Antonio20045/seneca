import Foundation

enum PulsFormat {
    static func bpm(_ d: Data) -> Int? {
        let b = [UInt8](d)
        guard let flags = b.first else { return nil }
        let breit = flags & 1 == 1
        guard b.count >= (breit ? 3 : 2) else { return nil }
        let v = breit ? Int(b[1]) | Int(b[2]) << 8 : Int(b[1])
        return (30...250).contains(v) ? v : nil
    }
}
