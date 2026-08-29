//
//  MenuBarView.swift
//  LidAngleSensor
//
//  Created by Sam on 2026-03-22.
//

import SwiftUI

struct MenuBarView: View {
    @Environment(\.lidAngleSensor) private var sensor
    @Environment(\.audioController) private var audioController
    @Environment(\.midiController) private var midiController
    
    var body: some View {
        @Bindable var controller = audioController
        @Bindable var midi = midiController
        
        if !sensor.isAvailable {
            Text("Sensor Not Available")
        }
        
        Section("Audio") {
            Picker("Sound Mode", selection: $controller.mode) {
                ForEach(AudioMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.inline)
            
            Button(audioController.isPlaying ? "Stop Audio" : "Start Audio") {
                audioController.toggle()
            }
        }
        .disabled(!sensor.isAvailable)
        
        Section("MIDI Output") {
            Button(midiController.isEnabled ? "Disable MIDI Output" : "Enable MIDI Output") {
                midiController.toggle()
            }
            
            if midiController.isEnabled {
                if midiController.sendCC {
                    Text("CC \(midiController.ccNumber): \(midiController.lastSentCCValue)")
                }
                if midiController.sendPitchBend {
                    Text("Pitch Bend: \(midiController.formattedPitchBend)")
                }
                if midiController.sendNotes {
                    Text("Note: \(midiController.lastSentNoteName)")
                }
            }
            
            Picker("Quick CC", selection: $midi.selectedPreset) {
                ForEach(MIDICCPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
            .pickerStyle(.inline)
            
            Toggle("Send Pitch Bend", isOn: $midi.sendPitchBend)
            
            Button("Panic / All Notes Off") {
                midiController.allNotesOff()
            }
        }
        .disabled(!sensor.isAvailable)
        
        Divider()
        
        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
    }
}
