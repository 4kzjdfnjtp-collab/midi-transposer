import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
struct MIDITransposerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("MIDI Transposer") {
            ContentView(midi: delegate.midi)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let midi = MIDIController()
    private let hotKeys = HotKeys()

    func applicationDidFinishLaunching(_ notification: Notification) {
        hotKeys.add(kVK_UpArrow) { [midi] in midi.step(1) }
        hotKeys.add(kVK_DownArrow) { [midi] in midi.step(-1) }
        hotKeys.add(kVK_ANSI_0) { [midi] in midi.reset() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        midi.stopAllNotes()
    }
}

struct ContentView: View {
    @ObservedObject var midi: MIDIController
    @AppStorage("floating") private var floating = true

    private static let keyNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    private var amount: String {
        midi.transpose > 0 ? "+\(midi.transpose)" : midi.transpose < 0 ? "−\(-midi.transpose)" : "0"
    }

    private var keyName: String {
        Self.keyNames[(midi.transpose + 12) % 12]
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(amount)
                    .font(.system(size: 72, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundColor(midi.isSetting ? .orange : .primary)
                Text("Cを弾くと \(keyName)")
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 10) {
                Button { midi.step(-1) } label: { Text("−").frame(width: 44) }
                Button { midi.reset() } label: { Text("0に戻す").frame(width: 64) }
                Button { midi.step(1) } label: { Text("＋").frame(width: 44) }
            }
            .controlSize(.large)

            Text(midi.isSetting ? "設定中：ベンドを上下に弾いて変更" : "演奏中：modを上げると設定")
                .font(.callout.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(midi.isSetting ? Color.orange.opacity(0.25) : Color.primary.opacity(0.06))
                .cornerRadius(8)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Picker("入力", selection: $midi.selectedID) {
                    Text("自動（microKEY）").tag(Int32(0))
                    ForEach(midi.inputs) { Text($0.name).tag($0.id) }
                    if midi.selectedID != 0 && !midi.inputs.contains(where: { $0.id == midi.selectedID }) {
                        Text("未接続の機器").tag(midi.selectedID)
                    }
                }
                Label(
                    midi.connected.map { "\($0.name) に接続中" } ?? "キーボードが見つかりません",
                    systemImage: midi.connected == nil ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundColor(midi.connected == nil ? .orange : .secondary)
                Text("受信 \(midi.received) ／ 送信 \(midi.sent)")
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                if let error = midi.errorText {
                    Text(error).foregroundColor(.red)
                }
                HStack {
                    Toggle("常に手前に表示", isOn: $floating)
                    Spacer()
                    Button("音を止める") { midi.stopAllNotes() }
                }
            }
            .font(.callout)
        }
        .padding(20)
        .frame(width: 300)
        .fixedSize()
        .background(WindowSetup(floating: floating))
    }
}

/// SwiftUIだけでは変えられないウィンドウの設定をする。
private struct WindowSetup: NSViewRepresentable {
    let floating: Bool

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let level: NSWindow.Level = floating ? .floating : .normal
        DispatchQueue.main.async {
            view.window?.level = level
            view.window?.styleMask.remove(.resizable)
        }
    }
}
