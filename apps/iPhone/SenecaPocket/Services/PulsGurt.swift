import CoreBluetooth
import Foundation
import os

@MainActor
final class PulsGurt: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = PulsGurt()
    enum Stand: Equatable { case aus, sucht, verbunden(String), keinBluetooth }

    @Published private(set) var stand = Stand.aus
    @Published private(set) var bpm: Int?
    private(set) var letzter = Date.distantPast
    var neu: ((Int, Date) -> Void)?
    private var zentrale: CBCentralManager?
    private var gegenstelle: CBPeripheral?
    private var aktiv = false
    private let log = Logger(subsystem: "de.antonio.senecapocket", category: "puls")
    private static let dienst = CBUUID(string: "180D")
    private static let merkmal = CBUUID(string: "2A37")

    func starten() {
        aktiv = true
        guard let z = zentrale else { zentrale = CBCentralManager(delegate: self, queue: .main); return }
        if z.state == .poweredOn, gegenstelle == nil { suchen(z) }
    }

    func beenden() {
        aktiv = false
        zentrale?.stopScan()
        if let g = gegenstelle { zentrale?.cancelPeripheralConnection(g) }
        gegenstelle = nil
        bpm = nil
        stand = .aus
    }

    private func suchen(_ z: CBCentralManager) {
        stand = .sucht
        if let p = z.retrieveConnectedPeripherals(withServices: [Self.dienst]).first { verbinden(p, z) } else { z.scanForPeripherals(withServices: [Self.dienst]) }
    }

    private func verbinden(_ p: CBPeripheral, _ z: CBCentralManager) {
        z.stopScan()
        gegenstelle = p
        p.delegate = self
        z.connect(p)
    }

    func annehmen(_ d: Data) {
        guard let v = PulsFormat.bpm(d) else { return }
        let jetzt = Date()
        bpm = v
        letzter = jetzt
        neu?(v, jetzt)
    }

    nonisolated func centralManagerDidUpdateState(_ z: CBCentralManager) {
        MainActor.assumeIsolated {
            guard z.state == .poweredOn else { stand = aktiv ? .keinBluetooth : .aus; bpm = nil; return }
            if aktiv, gegenstelle == nil { suchen(z) }
        }
    }

    nonisolated func centralManager(_ z: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated { if aktiv, gegenstelle == nil { verbinden(p, z) } }
    }

    nonisolated func centralManager(_ z: CBCentralManager, didConnect p: CBPeripheral) {
        MainActor.assumeIsolated {
            stand = .verbunden(p.name ?? "Pulsgurt")
            log.notice("PULS verbunden \(p.name ?? "?", privacy: .public)")
            p.discoverServices([Self.dienst])
        }
    }

    nonisolated func centralManager(_ z: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { weiterSuchen(z) }

    nonisolated func centralManager(_ z: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { weiterSuchen(z) }

    private nonisolated func weiterSuchen(_ z: CBCentralManager) {
        MainActor.assumeIsolated {
            gegenstelle = nil
            bpm = nil
            if aktiv, z.state == .poweredOn { suchen(z) } else if !aktiv { stand = .aus }
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        p.services?.filter { $0.uuid == Self.dienst }.forEach { p.discoverCharacteristics([Self.merkmal], for: $0) }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        s.characteristics?.filter { $0.uuid == Self.merkmal }.forEach { p.setNotifyValue(true, for: $0) }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let d = c.value else { return }
        MainActor.assumeIsolated { annehmen(d) }
    }
}
