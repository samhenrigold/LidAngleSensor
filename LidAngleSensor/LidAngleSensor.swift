//
//  LidAngleSensor.swift
//  LidAngleSensor
//
//  Created by Sam on 2026-03-22.
//

import IOKit
import SwiftUI

extension EnvironmentValues {
    @Entry var lidAngleSensor: LidAngleSensor = .init()
}

enum RefreshRate: String, CaseIterable {
    case automatic = "Automatic"
    case low = "2 Hz"
    case medium = "10 Hz"
    case high = "30 Hz"

    func hertz(audio: Bool, active: Bool) -> Int {
        if audio { return 30 }
        switch self {
        case .automatic: return active ? 30 : 2
        case .low: return 2
        case .medium: return 10
        case .high: return 30
        }
    }
}

// Track motion separately from timer and device ownership.
private struct Activity {
    private var anchor: Double?
    private var lastChange: TimeInterval = 0
    private var activeUntil: TimeInterval = 0

    mutating func update(_ angle: Double, previous: Double, at now: TimeInterval) -> Bool {
        if anchor == nil { lastChange = now }
        let center = anchor ?? angle
        let distance = abs(angle - center)
        if anchor == nil || distance >= 2 {
            // Center a three-value band so jitter cannot keep it awake.
            anchor = distance == 2 ? (center + angle) / 2 : angle
            activeUntil = now + 5
        } else if angle != previous && now - lastChange >= 5 {
            activeUntil = now + 1
        }
        if angle != previous { lastChange = now }
        if now - lastChange >= 5 { anchor = angle }
        return now < activeUntil
    }
}

// MARK: - Sensor

@Observable
final class LidAngleSensor {
    
    // MARK: Published State
    
    // 120 is completely arbitrary, but it's the angle that my laptop is currently at so it doesn't animate from zero.
    private(set) var angle = 120.0
    private(set) var velocity = Double.zero
    private(set) var isAvailable = false
    private(set) var tick = UInt.zero
    
    /// Full diagnostic report from hardware detection.
    @ObservationIgnored private(set) var diagnostic: LASDiagnostic?
    
    var status: String {
        guard isAvailable else {
            return diagnostic?.statusMessage ?? "Sensor not available"
        }
        return switch angle {
        case ..<5: "Lid is closed"
        case ..<45: "Lid slightly open"
        case ..<90: "Lid partially open"
        case ..<120: "Lid mostly open"
        default: "Lid fully open"
        }
    }
    
    // MARK: HID State
    //
    // nonisolated(unsafe) so deinit can access these from its unisolated context.
    // The cleanup in deinit is safe in practice: the object is being torn down, so no
    // concurrent main-actor access can occur.
    
    @ObservationIgnored nonisolated(unsafe) private var hidDevice: IOHIDDevice?
    @ObservationIgnored nonisolated(unsafe) private var isDeviceOpen = false
    @ObservationIgnored nonisolated(unsafe) private var timer: Timer?
    
    private static let refreshKey = "sensorRefreshRate"
    var refreshRate: RefreshRate = UserDefaults.standard.string(forKey: refreshKey)
        .flatMap(RefreshRate.init(rawValue:)) ?? .automatic {
        didSet {
            UserDefaults.standard.set(refreshRate.rawValue, forKey: Self.refreshKey)
            restartCadence()
        }
    }
    var audioActive = false {
        didSet {
            isFirstUpdate = true
            restartCadence()
        }
    }
    @ObservationIgnored private var activity = Activity()
    @ObservationIgnored private var currentHz = 0
    @ObservationIgnored private var history: [(time: TimeInterval, angle: Double)] = []
    @ObservationIgnored private var lastStep = Double.zero
    @ObservationIgnored private var lastStepTime: TimeInterval = 0
    @ObservationIgnored private var reversing = false

    // Include sleep in gap detection, without relying on wall clock adjustments.
    private let origin = ContinuousClock.now
    private func timestamp() -> TimeInterval {
        let duration = origin.duration(to: .now).components
        return Double(duration.seconds) + Double(duration.attoseconds) * 1e-18
    }

    // MARK: Velocity Calculation State
    
    @ObservationIgnored private var hidReport = [UInt8](repeating: 0, count: 8)

    @ObservationIgnored private var lastAngle = Double.zero
    @ObservationIgnored private var smoothedAngle = Double.zero
    @ObservationIgnored private var smoothedVelocity = Double.zero
    @ObservationIgnored private var lastUpdateTime: TimeInterval = 0
    @ObservationIgnored private var lastMovementTime: TimeInterval = 0
    @ObservationIgnored private var isFirstUpdate = true
    
    // MARK: Constants
    //
    // nonisolated so the static let is accessible from deinit and static methods.
    
    nonisolated private static let noOptions = IOOptionBits(kIOHIDOptionsTypeNone)
    private static let angleSmoothingFactor = 0.05
    private static let velocitySmoothingFactor = 0.3
    private static let movementThreshold = 0.5
    private static let movementTimeout: TimeInterval = 0.05
    private static let velocityDecay = 0.5
    private static let additionalDecay = 0.8
    
    // MARK: Lifecycle
    
    init() {
        let diag = LASDiagnostic.run()
        diagnostic = diag
        
        if case .foundStandard(let device) = diag.probeResult {
            hidDevice = device
            isAvailable = true
            // Device is opened in start(), not here. Temporary LidAngleSensor instances
            // that SwiftUI creates (and discards) as @State initial-value expressions must
            // never touch the device handle; otherwise their deinit would close it out from
            // under the real sensor instance.
        }
    }
    
    deinit {
        timer?.invalidate()
        timer = nil
        if isDeviceOpen, let device = hidDevice {
            IOHIDDeviceClose(device, Self.noOptions)
        }
    }
    
    // MARK: Control
    
    func start() {
        guard isAvailable, timer == nil, let device = hidDevice else { return }
        guard IOHIDDeviceOpen(device, Self.noOptions) == kIOReturnSuccess else { return }
        isDeviceOpen = true
        isFirstUpdate = true
        restartCadence()
    }

    private func restartCadence() {
        activity = Activity()
        schedule(active: true)
    }

    private func schedule(active: Bool) {
        guard isDeviceOpen else { return }
        let hz = refreshRate.hertz(audio: audioActive, active: active)
        guard timer == nil || currentHz != hz else { return }
        currentHz = hz
        timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: 1.0 / Double(hz), repeats: true) { [weak self] _ in
            // The timer is scheduled on the main run loop, so this callback fires
            // on the main thread — safe to assume main-actor isolation.
            MainActor.assumeIsolated { self?.poll() }
        }
    }
    
    func stop() {
        timer?.invalidate()
        timer = nil
        if isDeviceOpen, let device = hidDevice {
            IOHIDDeviceClose(device, Self.noOptions)
            isDeviceOpen = false
        }
    }
    
    // MARK: Polling
    
    private func poll() {
        guard let device = hidDevice else { return }
        
        var length = CFIndex(hidReport.count)
        
        let result = IOHIDDeviceGetReport(
            device,
            kIOHIDReportTypeFeature,
            1,
            &hidReport,
            &length
        )
        
        guard result == kIOReturnSuccess, length >= 3 else { return }
        
        let rawValue = UInt16(hidReport[2]) << 8 | UInt16(hidReport[1])
        let rawAngle = Double(rawValue)
        
        let now = timestamp()
        let dt = now - lastUpdateTime
        // Allow a lost 2 Hz sample without discarding the next movement.
        if dt <= 0 || dt >= max(1, 3 / Double(currentHz)) {
            isFirstUpdate = true
            activity = Activity()
        }
        if refreshRate == .automatic && !audioActive {
            schedule(active: activity.update(rawAngle, previous: angle, at: now))
        }
        updateVelocity(from: rawAngle, at: now)
        angle = rawAngle
        tick &+= 1
    }
    
    // MARK: Velocity Calculation
    
    private func updateVelocity(from rawAngle: Double, at now: TimeInterval) {
        guard !isFirstUpdate else {
            velocity = 0
            smoothedVelocity = 0
            lastStep = 0
            reversing = false
            history = [(now, rawAngle)]
            lastAngle = rawAngle
            smoothedAngle = rawAngle
            lastUpdateTime = now
            lastMovementTime = now
            isFirstUpdate = false
            return
        }
        
        if !audioActive {
            velocity = displaySpeed(rawAngle, at: now)
            lastUpdateTime = now
            return
        }

        // Preserve the original fixed-rate audio filter.
        let dt = now - lastUpdateTime
        smoothedAngle =
        Self.angleSmoothingFactor * rawAngle
        + (1 - Self.angleSmoothingFactor) * smoothedAngle
        
        let delta = smoothedAngle - lastAngle
        let instantVelocity: Double
        
        if abs(delta) < Self.movementThreshold {
            instantVelocity = 0
        } else {
            instantVelocity = abs(delta / dt)
            lastAngle = smoothedAngle
        }
        
        if instantVelocity > 0 {
            smoothedVelocity =
            Self.velocitySmoothingFactor * instantVelocity
            + (1 - Self.velocitySmoothingFactor) * smoothedVelocity
            lastMovementTime = now
        } else {
            smoothedVelocity *= Self.velocityDecay
        }
        
        if now - lastMovementTime > Self.movementTimeout {
            smoothedVelocity *= Self.additionalDecay
        }
        
        lastUpdateTime = now
        velocity = smoothedVelocity
    }

    private func displaySpeed(_ rawAngle: Double, at now: TimeInterval) -> Double {
        // Averaging over 0.5 s avoids turning every integer
        // step into a spike. Interpolate at the window edge for uneven ticks.
        let cutoff = now - 0.5
        while history.count > 1 && history[1].time <= cutoff {
            history.removeFirst()
        }
        let first = history[0]
        history.append((now, rawAngle))
        let next = history[1]
        let start = max(cutoff, first.time)
        let part = (start - first.time) / (next.time - first.time)
        let reference = first.angle + part * (next.angle - first.angle)
        // Commit a turn only after moving more than one degree from the
        // extreme. Repeated one-degree corrections add no extra travel.
        var turn = reference, extreme = reference, travel = 0.0
        var low = reference, high = reference
        for sample in history.dropFirst() {
            low = min(low, sample.angle)
            high = max(high, sample.angle)
            let delta = sample.angle - extreme
            if (extreme - turn) * delta < 0 {
                guard abs(delta) > 1 else { continue }
                travel += abs(extreme - turn)
                turn = extreme
            }
            extreme = sample.angle
        }
        travel += abs(rawAngle - turn)
        let net = abs(rawAngle - reference)
        let distance = high - low > 2 && travel > net + 2 ? travel : net
        let speed = distance / (now - start)
        // A rapid one-degree round trip can be quantization chatter.
        // Only suppress the speed indication. Always publish the raw angle.
        let step = rawAngle - lastAngle
        if step != 0 {
            reversing = abs(step) == 1 && step == -lastStep && now - lastStepTime <= 0.6
            lastStep = step
            lastStepTime = now
        }
        lastAngle = rawAngle
        // A small correction must not erase a larger movement in the window.
        let chatter = reversing && high - rawAngle <= 1 && rawAngle - low <= 1
        return chatter || speed < 0.01 ? 0 : speed
    }
}
