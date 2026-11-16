//
//  ParameterSlider.swift
//  LidAngleSensor
//
//  Created by Sam on 2026-03-22.
//

import SwiftUI

struct ParameterSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit = ""
    var fractionDigits = 1
    
    var body: some View {
        LabeledContent {
            Slider(value: $value, in: range)
        } label: {
            Text(label)
            Text(formattedValue)
        }
    }
    
    private var formattedValue: String {
        let number = value.formatted(.number.precision(.fractionLength(fractionDigits)))
        return unit.isEmpty ? number : "\(number) \(unit)"
    }
}

struct IntParameterSlider: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit = ""
    
    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Slider(
                    value: Binding(
                        get: { Double(value) },
                        set: { value = Int(round($0)) }
                    ),
                    in: Double(range.lowerBound)...Double(range.upperBound),
                    step: 1.0
                )
                Stepper("", value: $value, in: range)
                    .labelsHidden()
            }
        } label: {
            Text(label)
            Text(unit.isEmpty ? "\(value)" : "\(value) \(unit)")
        }
    }
}
