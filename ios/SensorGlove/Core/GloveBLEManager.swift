import Foundation
import CoreBluetooth

/// CoreBluetooth central for the glove (INTERFACES §3.3).
/// The central uses `queue: nil`, so every callback arrives on the main thread.
final class GloveBLEManager: NSObject, GloveLink, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let restoreIdentifier = "SensorGloveCentral"
    private static let savedPeripheralKey = "glove.peripheralId"

    weak var delegate: GloveLinkDelegate?
    private(set) var state: LinkState = .idle

    private var central: CBCentralManager?
    private var activePeripheral: CBPeripheral?
    private var stateCharacteristic: CBCharacteristic?
    private var commandCharacteristic: CBCharacteristic?
    private var infoCharacteristic: CBCharacteristic?
    private var liveUpdates = true

    // MARK: - GloveLink

    func start() {
        guard central == nil else { return }
        central = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: GloveBLEManager.restoreIdentifier,
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
        )
    }

    @discardableResult func send(_ command: GloveCommand) -> Bool {
        guard state == .ready,
              let peripheral = activePeripheral,
              peripheral.state == .connected,
              let characteristic = commandCharacteristic else { return false }
        peripheral.writeValue(command.data, for: characteristic, type: .withResponse)
        return true
    }

    func setLiveUpdates(_ enabled: Bool) {
        liveUpdates = enabled
        guard let peripheral = activePeripheral,
              peripheral.state == .connected,
              let characteristic = stateCharacteristic else { return }
        peripheral.setNotifyValue(enabled, for: characteristic)
        if enabled {
            peripheral.readValue(for: characteristic)
        }
    }

    func forgetDevice() {
        UserDefaults.standard.removeObject(forKey: GloveBLEManager.savedPeripheralKey)
        let old = activePeripheral
        activePeripheral = nil
        clearCharacteristics()
        guard let central = central, central.state == .poweredOn else { return }
        if let old = old {
            central.cancelPeripheralConnection(old)
        }
        startScan(central)
    }

    // MARK: - CBCentralManagerDelegate

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
              let first = restored.first else { return }
        activePeripheral = first
        first.delegate = self
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            connectOrScan(central)
        case .unsupported:
            dropConnection(.unsupported)
        case .unauthorized:
            dropConnection(.unauthorized)
        case .poweredOff:
            dropConnection(.poweredOff)
        case .unknown, .resetting:
            dropConnection(.idle)
        @unknown default:
            dropConnection(.idle)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard activePeripheral == nil else { return }
        central.stopScan()
        connect(peripheral, using: central)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === activePeripheral else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        UserDefaults.standard.set(peripheral.identifier.uuidString,
                                  forKey: GloveBLEManager.savedPeripheralKey)
        peripheral.delegate = self
        setState(.connecting)
        peripheral.discoverServices([GloveUUIDs.service])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        reconnect(peripheral, using: central)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        reconnect(peripheral, using: central)
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === activePeripheral else { return }
        guard error == nil,
              let service = peripheral.services?.first(where: { $0.uuid == GloveUUIDs.service }) else {
            restartConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics(
            [GloveUUIDs.state, GloveUUIDs.event, GloveUUIDs.command, GloveUUIDs.info],
            for: service
        )
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard peripheral === activePeripheral else { return }
        let found = service.characteristics ?? []
        stateCharacteristic = found.first { $0.uuid == GloveUUIDs.state }
        commandCharacteristic = found.first { $0.uuid == GloveUUIDs.command }
        infoCharacteristic = found.first { $0.uuid == GloveUUIDs.info }
        guard error == nil,
              commandCharacteristic != nil,
              let event = found.first(where: { $0.uuid == GloveUUIDs.event }) else {
            restartConnection(peripheral)
            return
        }
        peripheral.setNotifyValue(true, for: event)
        // A restored connection may already be notifying; do not depend on a callback.
        if event.isNotifying {
            becomeReady(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === activePeripheral, characteristic.uuid == GloveUUIDs.event else { return }
        guard error == nil, characteristic.isNotifying else {
            restartConnection(peripheral)
            return
        }
        becomeReady(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === activePeripheral, error == nil, let value = characteristic.value else { return }
        if characteristic.uuid == GloveUUIDs.state {
            MainActor.assumeIsolated { () -> Void in
                self.delegate?.linkDidReceiveState(value)
            }
        } else if characteristic.uuid == GloveUUIDs.event {
            MainActor.assumeIsolated { () -> Void in
                self.delegate?.linkDidReceiveEvent(value)
            }
        } else if characteristic.uuid == GloveUUIDs.info {
            guard let info = String(data: value, encoding: .utf8) else { return }
            MainActor.assumeIsolated { () -> Void in
                self.delegate?.linkDidReadInfo(info)
            }
        }
    }

    // MARK: - Private

    private func becomeReady(_ peripheral: CBPeripheral) {
        guard state != .ready else { return }
        setState(.ready)
        // Issued after .ready so that the first STATE is seen by the model as "first after ready".
        if let stateCharacteristic = stateCharacteristic {
            peripheral.setNotifyValue(liveUpdates, for: stateCharacteristic)
            peripheral.readValue(for: stateCharacteristic)
        }
        if let infoCharacteristic = infoCharacteristic {
            peripheral.readValue(for: infoCharacteristic)
        }
    }

    /// Order: restored peripheral, saved identifier, system-connected peripheral, scan.
    private func connectOrScan(_ central: CBCentralManager) {
        if let restored = activePeripheral {
            restored.delegate = self
            if restored.state == .connected {
                setState(.connecting)
                restored.discoverServices([GloveUUIDs.service])
            } else {
                connect(restored, using: central)
            }
            return
        }
        if let saved = UserDefaults.standard.string(forKey: GloveBLEManager.savedPeripheralKey),
           let id = UUID(uuidString: saved),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known, using: central)
            return
        }
        if let connected = central.retrieveConnectedPeripherals(withServices: [GloveUUIDs.service]).first {
            connect(connected, using: central)
            return
        }
        startScan(central)
    }

    private func startScan(_ central: CBCentralManager) {
        setState(.scanning)
        central.scanForPeripherals(withServices: [GloveUUIDs.service], options: nil)
    }

    private func connect(_ target: CBPeripheral, using central: CBCentralManager) {
        activePeripheral = target
        target.delegate = self
        setState(.connecting)
        central.connect(target, options: nil)
    }

    private func reconnect(_ lost: CBPeripheral, using central: CBCentralManager) {
        guard lost === activePeripheral else { return }
        clearCharacteristics()
        setState(.disconnected)
        // The pending connect never times out, also in the background.
        if central.state == .poweredOn {
            central.connect(lost, options: nil)
        }
    }

    /// Cancelling leads to `didDisconnectPeripheral`, which reconnects.
    private func restartConnection(_ target: CBPeripheral) {
        central?.cancelPeripheralConnection(target)
    }

    private func dropConnection(_ newState: LinkState) {
        activePeripheral = nil
        clearCharacteristics()
        setState(newState)
    }

    private func clearCharacteristics() {
        stateCharacteristic = nil
        commandCharacteristic = nil
        infoCharacteristic = nil
    }

    private func setState(_ newState: LinkState) {
        guard state != newState else { return }
        state = newState
        MainActor.assumeIsolated { () -> Void in
            self.delegate?.linkDidChangeState(newState)
        }
    }
}
