// Prints MIDI arriving at the Mac, with timestamps: a quick way to see what
// an instrument such as the Brisa sends over Bluetooth MIDI.
//
//   make midi-monitor                 notes and program changes only
//   make midi-monitor ARGS=--all      also controllers, pitch bend, aftertouch
//
// Pair Bluetooth MIDI devices in Audio MIDI Setup: Window > Show MIDI Studio,
// then the Bluetooth button in the toolbar. Sources that appear while this
// runs are picked up automatically. Ctrl-C to quit.

import CoreMIDI
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let showAll = CommandLine.arguments.contains("--all")

func noteName(_ n: Int) -> String {
    let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    return names[n % 12] + String(n / 12 - 1)
}

func displayName(_ object: MIDIObjectRef) -> String {
    var name: Unmanaged<CFString>?
    guard MIDIObjectGetStringProperty(object, kMIDIPropertyDisplayName, &name) == noErr, let name
    else { return "?" }
    return name.takeRetainedValue() as String
}

let timebase: mach_timebase_info_data_t = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return info
}()

func milliseconds(_ hostTime: UInt64) -> Double {
    Double(hostTime) * Double(timebase.numer) / Double(timebase.denom) / 1e6
}

/// Timing state, touched only on CoreMIDI's receive thread.
final class Clock: @unchecked Sendable {
    var start: Double?
    var lastNoteOn: Double?
    var noteOnTimes: [Int: Double] = [:]
}
let clock = Clock()

func handle(word: UInt32, hostTime: UInt64) {
    // MIDI 1.0 channel voice messages in a Universal MIDI Packet: 0x2gSSDDVV.
    guard word >> 28 == 0x2 else { return }
    let status = Int(word >> 16) & 0xFF
    let channel = (status & 0x0F) + 1
    let d1 = Int(word >> 8) & 0x7F
    let d2 = Int(word) & 0x7F
    let now = milliseconds(hostTime == 0 ? mach_absolute_time() : hostTime)
    let t = now - (clock.start ?? now)
    if clock.start == nil { clock.start = now }

    let stamp = String(format: "%9.1f ms  ch%-2d ", t, channel)
    switch status & 0xF0 {
    case 0x90 where d2 > 0:
        let gap = clock.lastNoteOn.map { String(format: "  +%.1f ms since previous note-on", now - $0) } ?? ""
        clock.lastNoteOn = now
        clock.noteOnTimes[d1] = now
        print(stamp + "note on   \(noteName(d1).padding(toLength: 4, withPad: " ", startingAt: 0)) (\(d1)) vel \(d2)" + gap)
    case 0x80, 0x90:
        let held = clock.noteOnTimes.removeValue(forKey: d1).map { String(format: "  held %.1f ms", now - $0) } ?? ""
        print(stamp + "note off  \(noteName(d1).padding(toLength: 4, withPad: " ", startingAt: 0)) (\(d1))" + held)
    case 0xC0:
        print(stamp + "program   \(d1 + 1)")
    case 0xB0 where showAll:
        print(stamp + "control   cc\(d1) = \(d2)")
    case 0xE0 where showAll:
        print(stamp + "bend      \((d2 << 7 | d1) - 8192)")
    case 0xA0 where showAll:
        print(stamp + "poly AT   \(noteName(d1)) \(d2)")
    case 0xD0 where showAll:
        print(stamp + "pressure  \(d1)")
    default:
        break
    }
}

var client = MIDIClientRef()
var port = MIDIPortRef()
var connected = Set<MIDIEndpointRef>()

func connectSources() {
    for i in 0..<MIDIGetNumberOfSources() {
        let source = MIDIGetSource(i)
        guard source != 0, !connected.contains(source) else { continue }
        if MIDIPortConnectSource(port, source, nil) == noErr {
            connected.insert(source)
            print("listening to \(displayName(source))")
        }
    }
}

MIDIClientCreateWithBlock("Swarabhyas MIDI monitor" as CFString, &client) { notification in
    if notification.pointee.messageID == .msgSetupChanged {
        DispatchQueue.main.async { connectSources() }
    }
}
MIDIInputPortCreateWithProtocol(client, "input" as CFString, ._1_0, &port) { eventList, _ in
    for packet in eventList.unsafeSequence() {
        let count = Int(packet.pointee.wordCount)
        withUnsafeBytes(of: packet.pointee.words) { raw in
            let words = raw.bindMemory(to: UInt32.self)
            for i in 0..<min(count, words.count) {
                handle(word: words[i], hostTime: packet.pointee.timeStamp)
            }
        }
    }
}

connectSources()
if connected.isEmpty {
    print("No MIDI sources yet. Pair the instrument in Audio MIDI Setup; it will be picked up when it appears.")
}
print(showAll ? "Showing all channel messages." : "Showing notes only (ARGS=--all for controllers and bend).")
RunLoop.main.run()
