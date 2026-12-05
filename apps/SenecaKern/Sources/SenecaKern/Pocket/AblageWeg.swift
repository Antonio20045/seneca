import Foundation

protocol AblageWeg: Sendable {
    var hoechstGroesse: Int { get }
    func problem(endung: String, groesse: Int) -> String?
    func uebergib(_ datei: URL, name: String) async throws -> String
}
