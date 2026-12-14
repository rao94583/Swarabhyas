import CoreAudioKit
import CoreMIDI
import SwiftUI

/// Receives note-ons from every connected MIDI source, such as a Brisa
/// paired over Bluetooth, with the host time at which each was played.
@Observable
final class MIDIInput {
    /// Names of the connected sources, for the status indicator.
    private(set) var sourceNames: [String] = []
    /// The most recent note received, to check that the instrument's notes
    /// arrive at the expected pitch.
    private(set) var lastNote: Int?

    @ObservationIgnored var onNoteOn: (_ pitch: Int, _ hostTime: UInt64) -> Void = { _, _ in }

    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var port = MIDIPortRef()
    @ObservationIgnored private var connected = Set<MIDIEndpointRef>()

    init() {
        let status = MIDIClientCreateWithBlock("Swarabhyas" as CFString, &client) { [weak self] notification in
            guard notification.pointee.messageID == .msgSetupChanged else { return }
            DispatchQueue.main.async { self?.connectSources() }
        }
        guard status == noErr else { return }
        MIDIInputPortCreateWithProtocol(client, "Input" as CFString, ._1_0, &port, Self.receiver { [weak self] pitch, time in
            DispatchQueue.main.async {
                self?.lastNote = pitch
                self?.onNoteOn(pitch, time)
            }
        })
        connectSources()
    }

    var isConnected: Bool { !sourceNames.isEmpty }

    /// Demo video only: appear connected to an instrument.
    func simulateConnection(name: String) { sourceNames = [name] }

    private func connectSources() {
        var names: [String] = []
        var present = Set<MIDIEndpointRef>()
        for i in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(i)
            guard source != 0 else { continue }
            present.insert(source)
            if !connected.contains(source), MIDIPortConnectSource(port, source, nil) == noErr {
                connected.insert(source)
            }
            if connected.contains(source) { names.append(Self.displayName(source)) }
        }
        connected.formIntersection(present)
        sourceNames = names
    }

    /// Runs on CoreMIDI's own thread: decodes note-ons and passes them on.
    private nonisolated static func receiver(_ deliver: @escaping @Sendable (Int, UInt64) -> Void) -> MIDIReceiveBlock {
        { eventList, _ in
            for packet in eventList.unsafeSequence() {
                let time = packet.pointee.timeStamp == 0 ? mach_absolute_time() : packet.pointee.timeStamp
                let count = Int(packet.pointee.wordCount)
                withUnsafeBytes(of: packet.pointee.words) { raw in
                    let words = raw.bindMemory(to: UInt32.self)
                    for word in words.prefix(count) {
                        // MIDI 1.0 channel voice message: 0x2gSSDDVV. Note on with velocity > 0.
                        if word >> 28 == 0x2, (word >> 20) & 0xF == 0x9, word & 0x7F > 0 {
                            deliver(Int(word >> 8) & 0x7F, time)
                        }
                    }
                }
            }
        }
    }

    private static func displayName(_ object: MIDIObjectRef) -> String {
        var name: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(object, kMIDIPropertyDisplayName, &name) == noErr, let name
        else { return "MIDI device" }
        return name.takeRetainedValue() as String
    }
}

/// Apple's panel for finding and connecting Bluetooth MIDI instruments.
struct BluetoothMIDIPanel: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: CABTMIDICentralViewController())
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}
