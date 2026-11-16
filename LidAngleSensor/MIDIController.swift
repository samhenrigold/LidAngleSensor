//
//  MIDIController.swift
//  LidAngleSensor
//
//  Created by Antigravity on 2026-08-29.
//

import CoreMIDI
import Foundation
import SwiftUI

extension EnvironmentValues {
    @Entry var midiController: MIDIController = .init()
}

// MARK: - Presets & Enums

enum MIDICCPreset: Int, CaseIterable, Identifiable {
    case modWheel = 1
    case breath = 2
    case footController = 4
    case volume = 7
    case pan = 10
    case expression = 11
    case sustain = 64
    case resonance = 71
    case brightnessCutoff = 74
    case general1 = 80
    case custom = -1
    
    var id: Int { rawValue }
    
    var displayName: String {
        switch self {
        case .modWheel: "Modulation Wheel (CC 1)"
        case .breath: "Breath Controller (CC 2)"
        case .footController: "Foot Controller (CC 4)"
        case .volume: "Main Volume (CC 7)"
        case .pan: "Pan (CC 10)"
        case .expression: "Expression (CC 11)"
        case .sustain: "Sustain Pedal (CC 64)"
        case .resonance: "Filter Resonance (CC 71)"
        case .brightnessCutoff: "Filter Cutoff (CC 74)"
        case .general1: "General Purpose (CC 80)"
        case .custom: "Custom CC Number…"
        }
    }
}

enum MIDIPitchBendMode: String, CaseIterable, Identifiable {
    case fullRange = "Full Range (Min → Max)"
    case bipolarCenter = "Bipolar (Centered at Angle)"
    case unipolarUp = "Unipolar Up (Center → +)"
    case unipolarDown = "Unipolar Down (Center → -)"
    
    var id: Self { self }
}

enum MIDIScale: String, CaseIterable, Identifiable {
    case chromatic = "Chromatic"
    case major = "Major"
    case minor = "Natural Minor"
    case pentatonicMajor = "Major Pentatonic"
    case pentatonicMinor = "Minor Pentatonic"
    case blues = "Blues"
    case dorian = "Dorian"
    
    var id: Self { self }
    
    var intervals: [Int] {
        switch self {
        case .chromatic: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
        case .major: [0, 2, 4, 5, 7, 9, 11]
        case .minor: [0, 2, 3, 5, 7, 8, 10]
        case .pentatonicMajor: [0, 2, 4, 7, 9]
        case .pentatonicMinor: [0, 3, 5, 7, 10]
        case .blues: [0, 3, 5, 6, 7, 10]
        case .dorian: [0, 2, 3, 5, 7, 9, 10]
        }
    }
}

enum MIDINoteName: Int, CaseIterable, Identifiable {
    case c = 0, cs = 1, d = 2, ds = 3, e = 4, f = 5, fs = 6, g = 7, gs = 8, a = 9, as_ = 10, b = 11
    
    var id: Int { rawValue }
    
    var name: String {
        switch self {
        case .c: "C"
        case .cs: "C#"
        case .d: "D"
        case .ds: "D#"
        case .e: "E"
        case .f: "F"
        case .fs: "F#"
        case .g: "G"
        case .gs: "G#"
        case .a: "A"
        case .as_: "A#"
        case .b: "B"
        }
    }
}

struct MIDIDestinationItem: Identifiable, Hashable {
    let id: Int
    let index: Int
    let name: String
    let endpoint: MIDIEndpointRef
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: MIDIDestinationItem, rhs: MIDIDestinationItem) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - MIDI Controller

@MainActor
@Observable
final class MIDIController {
    
    // MARK: User Settings (Saved in UserDefaults)
    
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "MIDI_isEnabled")
            if !isEnabled {
                allNotesOff()
            }
        }
    }
    
    // CC Settings
    var sendCC: Bool {
        didSet { UserDefaults.standard.set(sendCC, forKey: "MIDI_sendCC") }
    }
    
    var preset: MIDICCPreset {
        didSet {
            UserDefaults.standard.set(preset.rawValue, forKey: "MIDI_preset")
            if preset != .custom {
                ccNumber = preset.rawValue
            }
        }
    }
    
    var selectedPreset: MIDICCPreset {
        get { preset }
        set { preset = newValue }
    }
    
    var ccNumber: Int {
        didSet {
            let clamped = max(0, min(127, ccNumber))
            if ccNumber != clamped { ccNumber = clamped }
            UserDefaults.standard.set(ccNumber, forKey: "MIDI_ccNumber")
        }
    }
    
    var ccChannel: Int {
        didSet {
            let clamped = max(1, min(16, ccChannel))
            if ccChannel != clamped { ccChannel = clamped }
            UserDefaults.standard.set(ccChannel, forKey: "MIDI_ccChannel")
        }
    }
    
    var minAngle: Double {
        didSet { UserDefaults.standard.set(minAngle, forKey: "MIDI_minAngle") }
    }
    
    var maxAngle: Double {
        didSet { UserDefaults.standard.set(maxAngle, forKey: "MIDI_maxAngle") }
    }
    
    var minCCValue: Int {
        didSet {
            let clamped = max(0, min(127, minCCValue))
            if minCCValue != clamped { minCCValue = clamped }
            UserDefaults.standard.set(minCCValue, forKey: "MIDI_minCCValue")
        }
    }
    
    var maxCCValue: Int {
        didSet {
            let clamped = max(0, min(127, maxCCValue))
            if maxCCValue != clamped { maxCCValue = clamped }
            UserDefaults.standard.set(maxCCValue, forKey: "MIDI_maxCCValue")
        }
    }
    
    var invertCC: Bool {
        didSet { UserDefaults.standard.set(invertCC, forKey: "MIDI_invertCC") }
    }
    
    // Pitch Bend Settings
    var sendPitchBend: Bool {
        didSet {
            UserDefaults.standard.set(sendPitchBend, forKey: "MIDI_sendPitchBend")
            if !sendPitchBend {
                resetPitchBend()
            }
        }
    }
    
    var pitchBendMode: MIDIPitchBendMode {
        didSet { UserDefaults.standard.set(pitchBendMode.rawValue, forKey: "MIDI_pitchBendMode") }
    }
    
    var pitchBendCenterAngle: Double {
        didSet { UserDefaults.standard.set(pitchBendCenterAngle, forKey: "MIDI_pitchBendCenterAngle") }
    }
    
    var pitchBendDeadzone: Double {
        didSet { UserDefaults.standard.set(pitchBendDeadzone, forKey: "MIDI_pitchBendDeadzone") }
    }
    
    var invertPitchBend: Bool {
        didSet { UserDefaults.standard.set(invertPitchBend, forKey: "MIDI_invertPitchBend") }
    }
    
    // Secondary CC (Velocity)
    var sendVelocityCC: Bool {
        didSet { UserDefaults.standard.set(sendVelocityCC, forKey: "MIDI_sendVelocityCC") }
    }
    
    var velocityPreset: MIDICCPreset {
        didSet {
            UserDefaults.standard.set(velocityPreset.rawValue, forKey: "MIDI_velocityPreset")
            if velocityPreset != .custom {
                velocityCCNumber = velocityPreset.rawValue
            }
        }
    }
    
    var selectedVelocityPreset: MIDICCPreset {
        get { velocityPreset }
        set { velocityPreset = newValue }
    }
    
    var velocityCCNumber: Int {
        didSet {
            let clamped = max(0, min(127, velocityCCNumber))
            if velocityCCNumber != clamped { velocityCCNumber = clamped }
            UserDefaults.standard.set(velocityCCNumber, forKey: "MIDI_velocityCCNumber")
        }
    }
    
    var velocityMax: Double {
        didSet { UserDefaults.standard.set(velocityMax, forKey: "MIDI_velocityMax") }
    }
    
    // Note Settings
    var sendNotes: Bool {
        didSet {
            UserDefaults.standard.set(sendNotes, forKey: "MIDI_sendNotes")
            if !sendNotes {
                allNotesOff()
            }
        }
    }
    
    var noteScale: MIDIScale {
        didSet { UserDefaults.standard.set(noteScale.rawValue, forKey: "MIDI_noteScale") }
    }
    
    var rootNote: MIDINoteName {
        didSet { UserDefaults.standard.set(rootNote.rawValue, forKey: "MIDI_rootNote") }
    }
    
    var baseOctave: Int {
        didSet {
            let clamped = max(1, min(6, baseOctave))
            if baseOctave != clamped { baseOctave = clamped }
            UserDefaults.standard.set(baseOctave, forKey: "MIDI_baseOctave")
        }
    }
    
    var octaveSpan: Int {
        didSet {
            let clamped = max(1, min(4, octaveSpan))
            if octaveSpan != clamped { octaveSpan = clamped }
            UserDefaults.standard.set(octaveSpan, forKey: "MIDI_octaveSpan")
        }
    }
    
    var dynamicNoteVelocity: Bool {
        didSet { UserDefaults.standard.set(dynamicNoteVelocity, forKey: "MIDI_dynamicNoteVelocity") }
    }
    
    // Destination: -1 = Virtual Source Only, -2 = All Destinations, 0+ = specific index
    var selectedDestinationIndex: Int {
        didSet { UserDefaults.standard.set(selectedDestinationIndex, forKey: "MIDI_selectedDestinationIndex") }
    }
    
    // MARK: Live Published State for UI
    
    private(set) var lastSentCCNumber: Int = 1
    private(set) var lastSentCCValue: Int = 0
    private(set) var lastSentVelocityCCValue: Int = 0
    private(set) var lastSentPitchBendValue: Int = 8192
    private(set) var lastSentNoteName: String = "—"
    private(set) var isActivityActive: Bool = false
    private(set) var destinations: [MIDIDestinationItem] = []
    
    var formattedPitchBend: String {
        let offset = lastSentPitchBendValue - 8192
        if abs(offset) <= 50 {
            return "Center (0%)"
        }
        let percent = Double(offset) / 8192.0 * 100.0
        return String(format: "%+.0f%%", percent)
    }
    
    // MARK: CoreMIDI Internal State
    
    @ObservationIgnored nonisolated(unsafe) private var midiClient = MIDIClientRef()
    @ObservationIgnored nonisolated(unsafe) private var virtualSource = MIDIEndpointRef()
    @ObservationIgnored nonisolated(unsafe) private var outputPort = MIDIPortRef()
    @ObservationIgnored private var activeNoteNumber: UInt8? = nil
    @ObservationIgnored private var activityTimer: Timer?
    @ObservationIgnored private var lastSentRawCC: Int = -1
    @ObservationIgnored private var lastSentRawVelocityCC: Int = -1
    @ObservationIgnored private var lastSentRawPitchBend: Int = -1
    
    // MARK: Lifecycle
    
    init() {
        let def = UserDefaults.standard
        
        self.isEnabled = def.object(forKey: "MIDI_isEnabled") as? Bool ?? false
        self.sendCC = def.object(forKey: "MIDI_sendCC") as? Bool ?? true
        
        let presetRaw = def.object(forKey: "MIDI_preset") as? Int ?? MIDICCPreset.modWheel.rawValue
        let loadedPreset = MIDICCPreset(rawValue: presetRaw) ?? .modWheel
        self.preset = loadedPreset
        if loadedPreset != .custom {
            self.ccNumber = loadedPreset.rawValue
        } else {
            self.ccNumber = def.object(forKey: "MIDI_ccNumber") as? Int ?? 1
        }
        
        self.ccChannel = def.object(forKey: "MIDI_ccChannel") as? Int ?? 1
        self.minAngle = def.object(forKey: "MIDI_minAngle") as? Double ?? 0.0
        self.maxAngle = def.object(forKey: "MIDI_maxAngle") as? Double ?? 135.0
        self.minCCValue = def.object(forKey: "MIDI_minCCValue") as? Int ?? 0
        self.maxCCValue = def.object(forKey: "MIDI_maxCCValue") as? Int ?? 127
        self.invertCC = def.object(forKey: "MIDI_invertCC") as? Bool ?? false
        
        self.sendPitchBend = def.object(forKey: "MIDI_sendPitchBend") as? Bool ?? false
        let pbModeStr = def.string(forKey: "MIDI_pitchBendMode") ?? MIDIPitchBendMode.bipolarCenter.rawValue
        self.pitchBendMode = MIDIPitchBendMode(rawValue: pbModeStr) ?? .bipolarCenter
        self.pitchBendCenterAngle = def.object(forKey: "MIDI_pitchBendCenterAngle") as? Double ?? 90.0
        self.pitchBendDeadzone = def.object(forKey: "MIDI_pitchBendDeadzone") as? Double ?? 2.0
        self.invertPitchBend = def.object(forKey: "MIDI_invertPitchBend") as? Bool ?? false
        
        self.sendVelocityCC = def.object(forKey: "MIDI_sendVelocityCC") as? Bool ?? false
        let velPresetRaw = def.object(forKey: "MIDI_velocityPreset") as? Int ?? MIDICCPreset.expression.rawValue
        let loadedVelPreset = MIDICCPreset(rawValue: velPresetRaw) ?? .expression
        self.velocityPreset = loadedVelPreset
        if loadedVelPreset != .custom {
            self.velocityCCNumber = loadedVelPreset.rawValue
        } else {
            self.velocityCCNumber = def.object(forKey: "MIDI_velocityCCNumber") as? Int ?? 11
        }
        self.velocityMax = def.object(forKey: "MIDI_velocityMax") as? Double ?? 150.0
        
        self.sendNotes = def.object(forKey: "MIDI_sendNotes") as? Bool ?? false
        let scaleStr = def.string(forKey: "MIDI_noteScale") ?? MIDIScale.pentatonicMajor.rawValue
        self.noteScale = MIDIScale(rawValue: scaleStr) ?? .pentatonicMajor
        let rootRaw = def.object(forKey: "MIDI_rootNote") as? Int ?? 0
        self.rootNote = MIDINoteName(rawValue: rootRaw) ?? .c
        self.baseOctave = def.object(forKey: "MIDI_baseOctave") as? Int ?? 4
        self.octaveSpan = def.object(forKey: "MIDI_octaveSpan") as? Int ?? 2
        self.dynamicNoteVelocity = def.object(forKey: "MIDI_dynamicNoteVelocity") as? Bool ?? true
        
        self.selectedDestinationIndex = def.object(forKey: "MIDI_selectedDestinationIndex") as? Int ?? -1
        
        setupMIDI()
    }
    
    deinit {
        // Clean up MIDI endpoints
        if virtualSource != 0 {
            MIDIEndpointDispose(virtualSource)
        }
        if outputPort != 0 {
            MIDIPortDispose(outputPort)
        }
        if midiClient != 0 {
            MIDIClientDispose(midiClient)
        }
    }
    
    // MARK: MIDI Setup
    
    private func setupMIDI() {
        let clientName = "LidAngleSensorMIDIClient" as CFString
        var client = MIDIClientRef()
        let status = MIDIClientCreateWithBlock(clientName, &client) { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshDestinations()
            }
        }
        guard status == noErr else {
            print("[MIDI] Error creating MIDI client: \(status)")
            return
        }
        midiClient = client
        
        // 1. Create Virtual Source Endpoint: "Lid Angle Sensor"
        var source = MIDIEndpointRef()
        let sourceName = "Lid Angle Sensor" as CFString
        let srcStatus = MIDISourceCreate(midiClient, sourceName, &source)
        if srcStatus == noErr {
            virtualSource = source
        } else {
            print("[MIDI] Error creating virtual MIDI source: \(srcStatus)")
        }
        
        // 2. Create Output Port for external destinations
        var port = MIDIPortRef()
        let portName = "LidAngleSensorOutPort" as CFString
        let portStatus = MIDIOutputPortCreate(midiClient, portName, &port)
        if portStatus == noErr {
            outputPort = port
        } else {
            print("[MIDI] Error creating MIDI output port: \(portStatus)")
        }
        
        refreshDestinations()
    }
    
    func refreshDestinations() {
        var list: [MIDIDestinationItem] = []
        let count = MIDIGetNumberOfDestinations()
        for i in 0..<count {
            let endpoint = MIDIGetDestination(i)
            guard endpoint != 0 else { continue }
            
            var nameRef: Unmanaged<CFString>?
            var displayName = "Destination \(i + 1)"
            
            if MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &nameRef) == noErr, let nameRef {
                displayName = nameRef.takeRetainedValue() as String
            } else if MIDIObjectGetStringProperty(endpoint, kMIDIPropertyName, &nameRef) == noErr, let nameRef {
                displayName = nameRef.takeRetainedValue() as String
            }
            
            list.append(MIDIDestinationItem(id: Int(endpoint), index: i, name: displayName, endpoint: endpoint))
        }
        self.destinations = list
    }
    
    // MARK: Feed Sensor Data
    
    func feed(angle: Double, velocity: Double) {
        guard isEnabled else { return }
        
        // Process CC
        if sendCC {
            processAngleCC(angle: angle)
        }
        
        // Process Pitch Bend
        if sendPitchBend {
            processAnglePitchBend(angle: angle)
        }
        
        // Process Velocity CC
        if sendVelocityCC {
            processVelocityCC(velocity: velocity)
        }
        
        // Process Notes
        if sendNotes {
            processAngleNotes(angle: angle, velocity: velocity)
        }
    }
    
    // MARK: Control Change Processing
    
    private func processAngleCC(angle: Double) {
        let span = max(1.0, maxAngle - minAngle)
        let normalized = min(1.0, max(0.0, (angle - minAngle) / span))
        let target = invertCC ? (1.0 - normalized) : normalized
        
        let minVal = Double(minCCValue)
        let maxVal = Double(maxCCValue)
        let computed = minVal + target * (maxVal - minVal)
        let ccVal = Int(round(computed)).clamped(to: 0...127)
        
        if ccVal != lastSentRawCC {
            lastSentRawCC = ccVal
            lastSentCCNumber = ccNumber
            lastSentCCValue = ccVal
            
            sendControlChange(channel: UInt8(ccChannel), controller: UInt8(ccNumber), value: UInt8(ccVal))
            triggerActivityPulse()
        }
    }
    
    // MARK: Pitch Bend Processing
    
    private func processAnglePitchBend(angle: Double) {
        let pbVal: Int
        let span = max(1.0, maxAngle - minAngle)
        
        switch pitchBendMode {
        case .fullRange:
            let normalized = min(1.0, max(0.0, (angle - minAngle) / span))
            let target = invertPitchBend ? (1.0 - normalized) : normalized
            pbVal = Int(round(target * 16383.0)).clamped(to: 0...16383)
            
        case .bipolarCenter:
            let center = pitchBendCenterAngle
            let deadzone = pitchBendDeadzone
            let diff = angle - center
            
            if abs(diff) <= deadzone {
                pbVal = 8192
            } else if diff > 0 {
                let upperSpan = max(1.0, maxAngle - (center + deadzone))
                let norm = min(1.0, (diff - deadzone) / upperSpan)
                let delta = Int(round(norm * 8191.0))
                pbVal = invertPitchBend ? (8192 - delta) : (8192 + delta)
            } else {
                let lowerSpan = max(1.0, (center - deadzone) - minAngle)
                let norm = min(1.0, (abs(diff) - deadzone) / lowerSpan)
                let delta = Int(round(norm * 8192.0))
                pbVal = invertPitchBend ? (8192 + delta) : (8192 - delta)
            }
            
        case .unipolarUp:
            let normalized = min(1.0, max(0.0, (angle - minAngle) / span))
            let target = invertPitchBend ? (1.0 - normalized) : normalized
            pbVal = (8192 + Int(round(target * 8191.0))).clamped(to: 8192...16383)
            
        case .unipolarDown:
            let normalized = min(1.0, max(0.0, (angle - minAngle) / span))
            let target = invertPitchBend ? (1.0 - normalized) : normalized
            pbVal = (8192 - Int(round(target * 8192.0))).clamped(to: 0...8192)
        }
        
        let clampedPB = pbVal.clamped(to: 0...16383)
        // Check difference threshold (14-bit resolution is 16384 steps; send when changed by >= 32 to avoid micro-jitter)
        if abs(clampedPB - lastSentRawPitchBend) >= 16 || (clampedPB == 8192 && lastSentRawPitchBend != 8192) {
            lastSentRawPitchBend = clampedPB
            lastSentPitchBendValue = clampedPB
            
            sendPitchBend(channel: UInt8(ccChannel), value: clampedPB)
            triggerActivityPulse()
        }
    }
    
    private func processVelocityCC(velocity: Double) {
        let normalized = min(1.0, max(0.0, abs(velocity) / max(1.0, velocityMax)))
        let computed = normalized * 127.0
        let velVal = Int(round(computed)).clamped(to: 0...127)
        
        if velVal != lastSentRawVelocityCC {
            lastSentRawVelocityCC = velVal
            lastSentVelocityCCValue = velVal
            
            sendControlChange(channel: UInt8(ccChannel), controller: UInt8(velocityCCNumber), value: UInt8(velVal))
            triggerActivityPulse()
        }
    }
    
    // MARK: Note Processing
    
    private func processAngleNotes(angle: Double, velocity: Double) {
        let span = max(1.0, maxAngle - minAngle)
        let normalized = min(1.0, max(0.0, (angle - minAngle) / span))
        let target = invertCC ? (1.0 - normalized) : normalized
        
        // Construct note pool for scale across octaves
        let scaleIntervals = noteScale.intervals
        var pool: [UInt8] = []
        let baseRoot = (baseOctave + 1) * 12 + rootNote.rawValue
        
        for oct in 0..<octaveSpan {
            for interval in scaleIntervals {
                let noteVal = baseRoot + (oct * 12) + interval
                if noteVal >= 0 && noteVal <= 127 {
                    pool.append(UInt8(noteVal))
                }
            }
        }
        
        guard !pool.isEmpty else { return }
        
        let index = min(pool.count - 1, Int(target * Double(pool.count)))
        let targetNote = pool[index]
        
        if activeNoteNumber != targetNote {
            // Note changed!
            if let active = activeNoteNumber {
                sendNoteOff(channel: UInt8(ccChannel), note: active)
            }
            
            let noteVel: UInt8
            if dynamicNoteVelocity {
                let normVel = min(1.0, max(0.1, abs(velocity) / max(1.0, velocityMax)))
                noteVel = UInt8(round(normVel * 127.0)).clamped(to: 1...127)
            } else {
                noteVel = 100
            }
            
            activeNoteNumber = targetNote
            lastSentNoteName = noteDisplayName(for: targetNote)
            sendNoteOn(channel: UInt8(ccChannel), note: targetNote, velocity: noteVel)
            triggerActivityPulse()
        }
    }
    
    private func noteDisplayName(for note: UInt8) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let octave = Int(note) / 12 - 1
        let noteName = names[Int(note) % 12]
        return "\(noteName)\(octave)"
    }
    
    // MARK: CoreMIDI Transmission
    
    private func sendControlChange(channel: UInt8, controller: UInt8, value: UInt8) {
        let chan = (channel - 1) & 0x0F
        let status = 0xB0 | chan
        let bytes: [UInt8] = [status, controller & 0x7F, value & 0x7F]
        sendBytes(bytes)
    }
    
    private func sendPitchBend(channel: UInt8, value: Int) {
        let chan = (channel - 1) & 0x0F
        let status = 0xE0 | chan
        let clamped = value.clamped(to: 0...16383)
        let lsb = UInt8(clamped & 0x7F)
        let msb = UInt8((clamped >> 7) & 0x7F)
        let bytes: [UInt8] = [status, lsb, msb]
        sendBytes(bytes)
    }
    
    private func sendNoteOn(channel: UInt8, note: UInt8, velocity: UInt8) {
        let chan = (channel - 1) & 0x0F
        let status = 0x90 | chan
        let bytes: [UInt8] = [status, note & 0x7F, velocity & 0x7F]
        sendBytes(bytes)
    }
    
    private func sendNoteOff(channel: UInt8, note: UInt8) {
        let chan = (channel - 1) & 0x0F
        let status = 0x80 | chan
        let bytes: [UInt8] = [status, note & 0x7F, 0]
        sendBytes(bytes)
    }
    
    func resetPitchBend() {
        lastSentRawPitchBend = 8192
        lastSentPitchBendValue = 8192
        for ch in 1...16 {
            sendPitchBend(channel: UInt8(ch), value: 8192)
        }
    }
    
    func allNotesOff() {
        if let active = activeNoteNumber {
            sendNoteOff(channel: UInt8(ccChannel), note: active)
            activeNoteNumber = nil
        }
        
        // Send CC 123 (All Notes Off) and CC 120 (All Sound Off) on all channels
        for ch in 1...16 {
            sendControlChange(channel: UInt8(ch), controller: 123, value: 0)
            sendControlChange(channel: UInt8(ch), controller: 120, value: 0)
        }
        
        resetPitchBend()
        lastSentNoteName = "—"
    }
    
    func toggle() {
        isEnabled.toggle()
    }
    
    func resetToDefaults() {
        isEnabled = false
        sendCC = true
        preset = .modWheel
        ccNumber = 1
        ccChannel = 1
        minAngle = 0.0
        maxAngle = 135.0
        minCCValue = 0
        maxCCValue = 127
        invertCC = false
        sendPitchBend = false
        pitchBendMode = .bipolarCenter
        pitchBendCenterAngle = 90.0
        pitchBendDeadzone = 2.0
        invertPitchBend = false
        sendVelocityCC = false
        velocityPreset = .expression
        velocityCCNumber = 11
        velocityMax = 150.0
        sendNotes = false
        noteScale = .pentatonicMajor
        rootNote = .c
        baseOctave = 4
        octaveSpan = 2
        dynamicNoteVelocity = true
        selectedDestinationIndex = -1
        lastSentRawCC = -1
        lastSentRawVelocityCC = -1
        lastSentRawPitchBend = -1
        allNotesOff()
    }
    
    private func sendBytes(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        
        var packetListBuffer = [UInt8](repeating: 0, count: 256)
        packetListBuffer.withUnsafeMutableBytes { rawBuffer in
            guard let packetListPtr = rawBuffer.baseAddress?.assumingMemoryBound(to: MIDIPacketList.self) else { return }
            let curPacket = MIDIPacketListInit(packetListPtr)
            _ = MIDIPacketListAdd(packetListPtr, 256, curPacket, 0, bytes.count, bytes)
            
            // 1. Virtual Source Endpoint (broadcasts to all DAWs listening to "Lid Angle Sensor")
            if virtualSource != 0 {
                MIDIReceived(virtualSource, packetListPtr)
            }
            
            // 2. Direct send to external destination(s) if selected
            if outputPort != 0 {
                if selectedDestinationIndex == -2 {
                    // All external destinations
                    let count = MIDIGetNumberOfDestinations()
                    for i in 0..<count {
                        let dest = MIDIGetDestination(i)
                        if dest != 0 {
                            MIDISend(outputPort, dest, packetListPtr)
                        }
                    }
                } else if selectedDestinationIndex >= 0 && selectedDestinationIndex < destinations.count {
                    let dest = destinations[selectedDestinationIndex].endpoint
                    if dest != 0 {
                        MIDISend(outputPort, dest, packetListPtr)
                    }
                }
            }
        }
    }
    
    private func triggerActivityPulse() {
        isActivityActive = true
        activityTimer?.invalidate()
        activityTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                self?.isActivityActive = false
            }
        }
    }
}

// MARK: - Comparable Helper

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
