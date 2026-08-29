//
//  ContentView.swift
//  LidAngleSensor
//
//  Created by Sam on 2026-03-22.
//

import SwiftUI

enum InspectorTab: String, CaseIterable, Identifiable {
    case audio = "Audio"
    case midi = "MIDI"
    var id: Self { self }
}

struct ContentView: View {
    @Environment(\.lidAngleSensor) private var sensor
    @Environment(\.audioController) private var audioController
    @Environment(\.midiController) private var midiController

    @State private var inspectorShown = true
    @State private var selectedTab: InspectorTab = .audio

    var body: some View {
        @Bindable var controller = audioController
        @Bindable var creak = audioController.creakEngine
        @Bindable var theremin = audioController.thereminEngine
        @Bindable var midi = midiController

        NavigationStack {
            VStack(spacing: 8) {
                if sensor.isAvailable {
                    Text("\(sensor.angle, format: .number)°")
                        .foregroundStyle(.blue)
                        .font(.system(size: 144, weight: .thin))
                        .tracking(-3)

                    Group {
                        Text("Velocity: \(String(format: "%02d", Int(sensor.velocity.rounded()))) deg/s")
                        Text(sensor.status)
                    }
                    .foregroundStyle(.secondary)
                    
                    if midiController.isEnabled {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(midiController.isActivityActive ? Color.green : Color.secondary.opacity(0.4))
                                .frame(width: 8, height: 8)
                                .shadow(color: midiController.isActivityActive ? .green : .clear, radius: 4)
                            
                            if midiController.sendCC {
                                Text("CC \(midiController.ccNumber): \(midiController.lastSentCCValue)")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                            }
                            
                            if midiController.sendPitchBend {
                                Text("• PB: \(midiController.formattedPitchBend)")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.purple)
                            }
                            
                            if midiController.sendVelocityCC {
                                Text("• Vel CC \(midiController.velocityCCNumber): \(midiController.lastSentVelocityCCValue)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            
                            if midiController.sendNotes {
                                Text("• Note: \(midiController.lastSentNoteName)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 10)
                        .transition(.opacity.combined(with: .scale))
                    }
                } else {
                    Text("Not Available")
                        .foregroundStyle(.red)
                        .font(.system(size: 56, weight: .light))

                    Text(sensor.status)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 400)
                        .padding(.top, 4)
                }
            }
            .monospacedDigit()
            .onAppear {
                sensor.start()
            }
            .onChange(of: sensor.tick) {
                audioController.feed(angle: sensor.angle, velocity: sensor.velocity)
                midiController.feed(angle: sensor.angle, velocity: sensor.velocity)
            }
            .toolbar {
                ToolbarItemGroup {
                    Button(
                        audioController.isPlaying ? "Stop Audio" : "Play Audio",
                        systemImage: audioController.isPlaying ? "speaker.wave.3.fill" : "speaker.wave.2"
                    ) {
                        audioController.toggle()
                    }
                    .symbolVariant(audioController.isPlaying ? .fill : .none)
                    .disabled(!sensor.isAvailable)
                    .keyboardShortcut(.space, modifiers: [])

                    Button(
                        midiController.isEnabled ? "MIDI Active" : "MIDI Off",
                        systemImage: midiController.isEnabled ? "pianokeys" : "pianokeys"
                    ) {
                        midiController.toggle()
                    }
                    .tint(midiController.isEnabled ? .purple : nil)
                    .symbolVariant(midiController.isEnabled ? .fill : .none)
                    .disabled(!sensor.isAvailable)

                    Button {
                        inspectorShown.toggle()
                    } label: {
                        Label("Controls", systemImage: "slider.horizontal.3")
                    }
                }
            }
            .inspector(isPresented: $inspectorShown) {
                Form {
                    Section {
                        Picker("Inspector Section", selection: $selectedTab) {
                            Label("Audio", systemImage: "speaker.wave.2").tag(InspectorTab.audio)
                            Label("MIDI", systemImage: "pianokeys").tag(InspectorTab.midi)
                        }
                        .pickerStyle(.segmented)
                    }

                    switch selectedTab {
                    case .audio:
                        audioInspectorContent(controller: controller, creak: creak, theremin: theremin)
                    case .midi:
                        midiInspectorContent(midi: midi)
                    }
                }
                .inspectorColumnWidth(min: 260, ideal: 310, max: 400)
                .disabled(!sensor.isAvailable)
            }
        }
        .frame(minWidth: 800, minHeight: 400)
        .frame(idealWidth: 920, idealHeight: 680)
    }

    // MARK: - Audio Inspector
    
    @ViewBuilder
    private func audioInspectorContent(
        controller: AudioController,
        creak: CreakAudioEngine,
        theremin: ThereminAudioEngine
    ) -> some View {
        @Bindable var bController = controller
        @Bindable var bCreak = creak
        @Bindable var bTheremin = theremin
        
        Section {
            Picker("Audio Mode", selection: $bController.mode) {
                ForEach(AudioMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }

            switch audioController.mode {
            case .creak:
                LabeledContent("Gain", value: audioController.creakEngine.gain, format: .number.precision(.fractionLength(2)))
                LabeledContent("Rate", value: audioController.creakEngine.rate, format: .number.precision(.fractionLength(2)))
            case .theremin:
                LabeledContent("Frequency", value: audioController.thereminEngine.frequency, format: .number.precision(.fractionLength(1)))
                LabeledContent("Volume", value: audioController.thereminEngine.volume, format: .number.precision(.fractionLength(2)))
            }
        }

        switch audioController.mode {
        case .creak:
            Section("Velocity") {
                ParameterSlider(label: "Full Volume", value: $bCreak.velocityFull, range: 1...100, unit: "deg/s", fractionDigits: 0)
                ParameterSlider(label: "Quiet", value: $bCreak.velocityQuiet, range: 10...300, unit: "deg/s", fractionDigits: 0)
            }
            Section("Pitch") {
                ParameterSlider(label: "Min Rate", value: $bCreak.minRate, range: 0.5...1.0, unit: "×", fractionDigits: 2)
                ParameterSlider(label: "Max Rate", value: $bCreak.maxRate, range: 1.0...2.0, unit: "×", fractionDigits: 2)
            }
            Section("Ramping") {
                ParameterSlider(label: "Gain", value: $bCreak.gainRampMs, range: 10...500, unit: "ms", fractionDigits: 0)
                ParameterSlider(label: "Rate", value: $bCreak.rateRampMs, range: 10...500, unit: "ms", fractionDigits: 0)
            }
        case .theremin:
            Section("Frequency") {
                ParameterSlider(label: "Min", value: $bTheremin.minFrequency, range: 55...880, unit: "Hz", fractionDigits: 0)
                ParameterSlider(label: "Max", value: $bTheremin.maxFrequency, range: 110...2000, unit: "Hz", fractionDigits: 0)
            }
            Section("Volume") {
                ParameterSlider(label: "Base", value: $bTheremin.baseVolume, range: 0...1, fractionDigits: 2)
                ParameterSlider(label: "Velocity Boost", value: $bTheremin.velocityVolumeBoost, range: 0...1, fractionDigits: 2)
            }
            Section("Vibrato") {
                ParameterSlider(label: "Rate", value: $bTheremin.vibratoFreq, range: 0...20, unit: "Hz", fractionDigits: 1)
                ParameterSlider(label: "Depth", value: $bTheremin.vibratoDepth, range: 0...0.15, fractionDigits: 3)
            }
            Section("Ramping") {
                ParameterSlider(label: "Frequency", value: $bTheremin.frequencyRampMs, range: 5...300, unit: "ms", fractionDigits: 0)
                ParameterSlider(label: "Volume", value: $bTheremin.volumeRampMs, range: 5...300, unit: "ms", fractionDigits: 0)
            }
        }

        Section {
            Button("Reset Audio to Defaults") {
                audioController.activeEngine.resetToDefaults()
            }
        }
    }

    // MARK: - MIDI Inspector
    
    @ViewBuilder
    private func midiInspectorContent(midi: MIDIController) -> some View {
        @Bindable var bMidi = midi

        Section {
            Toggle("Enable MIDI Output", isOn: $bMidi.isEnabled)
            
            if midiController.isEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    if midiController.sendCC {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("CC \(midiController.ccNumber)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(midiController.lastSentCCValue) / 127")
                                    .font(.caption.monospacedDigit())
                                    .bold()
                                Circle()
                                    .fill(midiController.isActivityActive ? Color.green : Color.secondary.opacity(0.3))
                                    .frame(width: 7, height: 7)
                            }
                            ProgressView(value: Double(midiController.lastSentCCValue), total: 127.0)
                                .tint(.purple)
                        }
                    }
                    
                    if midiController.sendPitchBend {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Pitch Bend")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(midiController.formattedPitchBend)
                                    .font(.caption.monospacedDigit())
                                    .bold()
                            }
                            ProgressView(value: Double(midiController.lastSentPitchBendValue), total: 16383.0)
                                .tint(.indigo)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }

        Section("Control Change (CC)") {
            Toggle("Send Angle CC", isOn: $bMidi.sendCC)

            Picker("CC Preset", selection: $bMidi.selectedPreset) {
                ForEach(MIDICCPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }

            if midi.selectedPreset == .custom {
                IntParameterSlider(label: "Custom CC Number", value: $bMidi.ccNumber, range: 0...127)
            }

            Picker("MIDI Channel", selection: $bMidi.ccChannel) {
                ForEach(1...16, id: \.self) { ch in
                    Text("Channel \(ch)").tag(ch)
                }
            }

            Toggle("Invert Direction", isOn: $bMidi.invertCC)
        }

        Section("Pitch Bend") {
            Toggle("Send Pitch Bend", isOn: $bMidi.sendPitchBend)

            if midi.sendPitchBend {
                Picker("Mode", selection: $bMidi.pitchBendMode) {
                    ForEach(MIDIPitchBendMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                if midi.pitchBendMode == .bipolarCenter {
                    ParameterSlider(label: "Center Angle", value: $bMidi.pitchBendCenterAngle, range: 20...150, unit: "°", fractionDigits: 0)
                    ParameterSlider(label: "Center Deadzone", value: $bMidi.pitchBendDeadzone, range: 0...10, unit: "°", fractionDigits: 1)
                }

                Toggle("Invert Direction", isOn: $bMidi.invertPitchBend)

                Button {
                    midiController.resetPitchBend()
                } label: {
                    Label("Reset Pitch Bend (Center)", systemImage: "arrow.counterclockwise")
                }
            }
        }

        Section("Angle Mapping Range") {
            ParameterSlider(label: "Min Angle", value: $bMidi.minAngle, range: 0...180, unit: "°", fractionDigits: 0)
            ParameterSlider(label: "Max Angle", value: $bMidi.maxAngle, range: 0...180, unit: "°", fractionDigits: 0)
        }

        Section("CC Output Range") {
            IntParameterSlider(label: "Min Value", value: $bMidi.minCCValue, range: 0...127)
            IntParameterSlider(label: "Max Value", value: $bMidi.maxCCValue, range: 0...127)
        }

        Section("Velocity to CC (Speed)") {
            Toggle("Send Velocity to CC", isOn: $bMidi.sendVelocityCC)

            if midi.sendVelocityCC {
                Picker("Velocity CC", selection: $bMidi.selectedVelocityPreset) {
                    ForEach(MIDICCPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }

                if midi.selectedVelocityPreset == .custom {
                    IntParameterSlider(label: "Custom CC Number", value: $bMidi.velocityCCNumber, range: 0...127)
                }

                ParameterSlider(label: "Max Speed", value: $bMidi.velocityMax, range: 20...500, unit: "deg/s", fractionDigits: 0)
            }
        }

        Section("Musical Notes") {
            Toggle("Send Musical Notes", isOn: $bMidi.sendNotes)

            if midi.sendNotes {
                Picker("Scale", selection: $bMidi.noteScale) {
                    ForEach(MIDIScale.allCases) { scale in
                        Text(scale.rawValue).tag(scale)
                    }
                }

                Picker("Root Key", selection: $bMidi.rootNote) {
                    ForEach(MIDINoteName.allCases) { root in
                        Text(root.name).tag(root)
                    }
                }

                Picker("Base Octave", selection: $bMidi.baseOctave) {
                    ForEach(1...6, id: \.self) { oct in
                        Text("C\(oct)").tag(oct)
                    }
                }

                IntParameterSlider(label: "Octave Span", value: $bMidi.octaveSpan, range: 1...4, unit: "oct")
                Toggle("Dynamic Velocity", isOn: $bMidi.dynamicNoteVelocity)

                if midiController.isEnabled {
                    LabeledContent("Active Note", value: midiController.lastSentNoteName)
                }
            }
        }

        Section("Routing & Destinations") {
            LabeledContent("Virtual Source") {
                Text("Lid Angle Sensor")
                    .foregroundStyle(.secondary)
            }

            Picker("Destination", selection: $bMidi.selectedDestinationIndex) {
                Text("Virtual Source Only (DAWs)").tag(-1)
                Text("All External Destinations").tag(-2)
                ForEach(midi.destinations) { dest in
                    Text(dest.name).tag(dest.index)
                }
            }

            Button {
                midiController.refreshDestinations()
            } label: {
                Label("Rescan MIDI Devices", systemImage: "arrow.clockwise")
            }

            Button {
                midiController.allNotesOff()
            } label: {
                Label("Panic / All Notes Off", systemImage: "exclamationmark.triangle")
            }
        }

        Section {
            Button("Reset MIDI to Defaults") {
                midiController.resetToDefaults()
            }
        }
    }
}

#Preview {
    ContentView()
}
