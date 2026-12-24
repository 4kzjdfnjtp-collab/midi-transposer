import CoreMIDI
import Foundation

struct MIDIInput: Identifiable, Equatable {
    let id: Int32
    let name: String
    let endpoint: MIDIEndpointRef
}

final class MIDIController: ObservableObject {
    static let outputName = "MIDI Transposer"
    /// DAWが次回も同じポートだと認識できるように固定しておく。
    private static let outputUniqueID: Int32 = 0x4D545250
    private static let savedInputKey = "inputUniqueID"

    @Published private(set) var inputs: [MIDIInput] = []
    @Published private(set) var connected: MIDIInput?
    @Published private(set) var transpose = 0
    @Published private(set) var isSetting = false
    @Published private(set) var errorText: String?
    /// 0は「自動」。
    @Published var selectedID: Int32 {
        didSet {
            guard selectedID != oldValue else { return }
            UserDefaults.standard.set(Int(selectedID), forKey: Self.savedInputKey)
            refresh()
        }
    }

    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var output = MIDIEndpointRef()
    private let lock = NSLock()
    private var engine = TransposeEngine()
    private var activity: NSObjectProtocol?

    init() {
        selectedID = Int32(truncatingIfNeeded: UserDefaults.standard.integer(forKey: Self.savedInputKey))
        // 裏に回っても、省電力機能で反応が遅れないようにする。
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "MIDI")
        start()
    }

    private func start() {
        var status = MIDIClientCreateWithBlock("MIDI Transposer" as CFString, &client) { [weak self] notification in
            guard notification.pointee.messageID == .msgSetupChanged else { return }
            DispatchQueue.main.async { self?.refresh() }
        }
        guard status == noErr else { return fail("MIDIを開始できませんでした", status) }

        status = MIDISourceCreate(client, Self.outputName as CFString, &output)
        guard status == noErr else { return fail("仮想ポートを作れませんでした", status) }
        MIDIObjectSetIntegerProperty(output, kMIDIPropertyUniqueID, Self.outputUniqueID)

        status = MIDIInputPortCreateWithBlock(client, "Input" as CFString, &inputPort) { [weak self] packets, _ in
            self?.receive(packets)
        }
        guard status == noErr else { return fail("入力を開けませんでした", status) }
        refresh()
    }

    private func fail(_ text: String, _ status: OSStatus) {
        errorText = "\(text)(\(status))"
    }

    // MARK: - 入力機器

    private func refresh() {
        guard inputPort != 0 else { return }
        var found: [MIDIInput] = []
        for index in 0..<MIDIGetNumberOfSources() {
            let endpoint = MIDIGetSource(index)
            guard endpoint != 0, endpoint != output else { continue }
            var offline: Int32 = 0
            MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyOffline, &offline)
            guard offline == 0 else { continue }
            var uniqueID: Int32 = 0
            MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &uniqueID)
            found.append(MIDIInput(id: uniqueID, name: displayName(endpoint), endpoint: endpoint))
        }
        if found != inputs { inputs = found }

        let target = selectedID == 0
            ? found.first { $0.name.lowercased().contains("microkey") }
            : found.first { $0.id == selectedID }
        guard target != connected else { return }

        if let old = connected {
            MIDIPortDisconnectSource(inputPort, old.endpoint)
        }
        lock.lock()
        send(engine.releaseAll())
        engine.resetWheels()
        lock.unlock()
        connected = nil
        if let target = target {
            let status = MIDIPortConnectSource(inputPort, target.endpoint, nil)
            if status == noErr {
                connected = target
                errorText = nil
            } else {
                fail("\(target.name) に接続できませんでした", status)
            }
        }
        publish()
    }

    private func displayName(_ endpoint: MIDIEndpointRef) -> String {
        var name: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name) == noErr,
              let value = name?.takeRetainedValue() else { return "名前のない機器" }
        return value as String
    }

    // MARK: - 演奏データ

    /// CoreMIDIの専用スレッドから呼ばれる。
    private func receive(_ list: UnsafePointer<MIDIPacketList>) {
        lock.lock()
        let before = (engine.transpose, engine.isSetting)
        for packet in list.unsafeSequence() {
            let bytes = [UInt8](packet.bytes())
            for message in splitMessages(bytes) {
                send(engine.process(message), at: packet.pointee.timeStamp)
            }
        }
        let changed = before != (engine.transpose, engine.isSetting)
        lock.unlock()
        if changed { DispatchQueue.main.async { self.publish() } }
    }

    private func send(_ messages: [[UInt8]], at time: MIDITimeStamp = 0) {
        for message in messages {
            var list = MIDIPacketList()
            let packet = MIDIPacketListInit(&list)
            _ = MIDIPacketListAdd(&list, MemoryLayout<MIDIPacketList>.size, packet, time, message.count, message)
            MIDIReceived(output, &list)
        }
    }

    private func publish() {
        lock.lock()
        let state = (engine.transpose, engine.isSetting)
        lock.unlock()
        transpose = state.0
        isSetting = state.1
    }

    // MARK: - 画面とショートカットからの操作

    func step(_ amount: Int) {
        lock.lock()
        engine.setTranspose(engine.transpose + amount)
        lock.unlock()
        publish()
    }

    func reset() {
        lock.lock()
        engine.setTranspose(0)
        lock.unlock()
        publish()
    }

    func stopAllNotes() {
        lock.lock()
        send(engine.releaseAll())
        lock.unlock()
    }
}
