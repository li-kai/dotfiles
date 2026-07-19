import CoreAudio
import Foundation

private let serviceLabel = "com.kai.audio-input-priority"
private let systemObject = AudioObjectID(kAudioObjectSystemObject)
private let preferredInputName = "Elgato Wave:3"

private struct Configuration {
    var command: Command = .watch
}

private enum Command {
    case watch
    case once
    case list
    case selfTest
    case help
}

private struct AudioDevice: Equatable {
    let id: AudioDeviceID
    let name: String
    let uid: String
}

private enum DeviceMatch {
    case device(AudioDevice)
    case unavailable
    case ambiguous([AudioDevice])
}

private enum PriorityError: Error, CustomStringConvertible {
    case argument(String)
    case coreAudio(operation: String, status: OSStatus)
    case selfTest(String)

    var description: String {
        switch self {
        case let .argument(message):
            return message
        case let .coreAudio(operation, status):
            return "\(operation) failed: \(formatOSStatus(status))"
        case let .selfTest(message):
            return "self-test failed: \(message)"
        }
    }
}

private func log(_ message: String) {
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(timestamp)] \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
}

private func formatOSStatus(_ status: OSStatus) -> String {
    let value = UInt32(bitPattern: status)
    let bytes = [
        UInt8((value >> 24) & 0xff),
        UInt8((value >> 16) & 0xff),
        UInt8((value >> 8) & 0xff),
        UInt8(value & 0xff),
    ]

    if bytes.allSatisfy({ $0 >= 32 && $0 <= 126 }),
       let code = String(bytes: bytes, encoding: .ascii)
    {
        return "'\(code)' (\(status))"
    }

    return String(status)
}

private func propertyAddress(
    _ selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: scope,
        mElement: kAudioObjectPropertyElementMain
    )
}

private func readStringProperty(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector
) -> String? {
    var address = propertyAddress(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    let status = withUnsafeMutablePointer(to: &value) { pointer in
        AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
    }
    guard status == noErr, let value else { return nil }
    return value.takeRetainedValue() as String
}

private func hasInputStreams(_ deviceID: AudioDeviceID) -> Bool {
    var address = propertyAddress(
        kAudioDevicePropertyStreams,
        scope: kAudioDevicePropertyScopeInput
    )
    var size: UInt32 = 0
    let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
    return status == noErr && size >= UInt32(MemoryLayout<AudioStreamID>.size)
}

private func inputDevices() throws -> [AudioDevice] {
    var deviceIDs: [AudioDeviceID] = []
    var lastStatus: OSStatus = noErr
    var capturedSnapshot = false

    // The list can change between the size and data calls during a hot-plug.
    // Retry the snapshot instead of losing the event that should trigger us.
    for _ in 0 ..< 3 {
        var address = propertyAddress(kAudioHardwarePropertyDevices)
        var allocatedSize: UInt32 = 0
        lastStatus = AudioObjectGetPropertyDataSize(
            systemObject,
            &address,
            0,
            nil,
            &allocatedSize
        )
        guard lastStatus == noErr else { continue }

        let allocatedCount = Int(allocatedSize) / MemoryLayout<AudioDeviceID>.size
        if allocatedCount == 0 { return [] }

        var candidateIDs = [AudioDeviceID](repeating: kAudioObjectUnknown, count: allocatedCount)
        var returnedSize = allocatedSize
        lastStatus = candidateIDs.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return noErr }
            return AudioObjectGetPropertyData(
                systemObject,
                &address,
                0,
                nil,
                &returnedSize,
                baseAddress
            )
        }
        guard lastStatus == noErr, returnedSize <= allocatedSize else { continue }

        let returnedCount = Int(returnedSize) / MemoryLayout<AudioDeviceID>.size
        deviceIDs = Array(candidateIDs.prefix(returnedCount))
        capturedSnapshot = true
        break
    }

    guard capturedSnapshot else {
        if lastStatus == noErr {
            lastStatus = kAudioHardwareBadPropertySizeError
        }
        throw PriorityError.coreAudio(operation: "read audio-device list", status: lastStatus)
    }

    return deviceIDs.compactMap { deviceID in
        guard hasInputStreams(deviceID),
              let name = readStringProperty(objectID: deviceID, selector: kAudioObjectPropertyName),
              let uid = readStringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID)
        else {
            return nil
        }

        return AudioDevice(id: deviceID, name: name, uid: uid)
    }
}

private func readDefaultDevice(
    selector: AudioObjectPropertySelector
) throws -> AudioDeviceID {
    var address = propertyAddress(selector)
    var deviceID = AudioDeviceID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(
        systemObject,
        &address,
        0,
        nil,
        &size,
        &deviceID
    )
    guard status == noErr else {
        throw PriorityError.coreAudio(operation: "read default audio device", status: status)
    }
    return deviceID
}

private func setDefaultDevice(
    _ deviceID: AudioDeviceID,
    selector: AudioObjectPropertySelector
) throws {
    var address = propertyAddress(selector)
    var mutableDeviceID = deviceID
    let size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectSetPropertyData(
        systemObject,
        &address,
        0,
        nil,
        size,
        &mutableDeviceID
    )
    guard status == noErr else {
        throw PriorityError.coreAudio(operation: "set default audio device", status: status)
    }
}

private func matchDevice(
    in devices: [AudioDevice],
    preferredName: String
) -> DeviceMatch {
    let exactMatches = devices.filter {
        $0.name.compare(preferredName, options: [.caseInsensitive]) == .orderedSame
    }
    if exactMatches.count == 1, let device = exactMatches.first {
        return .device(device)
    }
    if exactMatches.count > 1 {
        return .ambiguous(exactMatches)
    }

    let requestedName = preferredName.folding(
        options: [.caseInsensitive, .diacriticInsensitive],
        locale: .current
    )
    let partialMatches = devices.filter { device in
        let candidate = device.name.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        )
        return candidate.contains(requestedName)
    }

    if partialMatches.count == 1, let device = partialMatches.first {
        return .device(device)
    }
    if partialMatches.count > 1 {
        return .ambiguous(partialMatches)
    }
    return .unavailable
}

private enum EnforcementResult {
    case unchanged(AudioDevice)
    case changed(AudioDevice)
    case unavailable
    case ambiguous([AudioDevice])
}

@discardableResult
private func enforce() throws -> EnforcementResult {
    let devices = try inputDevices()
    switch matchDevice(in: devices, preferredName: preferredInputName) {
    case .unavailable:
        return .unavailable
    case let .ambiguous(matches):
        return .ambiguous(matches)
    case let .device(preferred):
        if try readDefaultDevice(selector: kAudioHardwarePropertyDefaultInputDevice) != preferred.id {
            try setDefaultDevice(preferred.id, selector: kAudioHardwarePropertyDefaultInputDevice)
            return .changed(preferred)
        }
        return .unchanged(preferred)
    }
}

private final class AudioInputPriorityAgent: @unchecked Sendable {
    private let queue = DispatchQueue(label: "\(serviceLabel).coreaudio")
    private var pendingEnforcement: DispatchWorkItem?
    private var lastUnavailableMessage: String?
    private var listener: AudioObjectPropertyListenerBlock!

    func start() throws {
        listener = { [weak self] count, addresses in
            guard let self else { return }

            var serviceRestarted = false
            for index in 0 ..< Int(count) {
                if addresses[index].mSelector == kAudioHardwarePropertyServiceRestarted {
                    serviceRestarted = true
                }
            }

            if serviceRestarted {
                log("CoreAudio service restarted; restoring property listeners")
                // Run after this callback returns so listener removal cannot
                // wait on the callback that is currently executing.
                self.queue.async { [weak self] in
                    self?.restoreListeners(attempt: 1)
                }
            }
            self.scheduleEnforcement(after: 0.2)
        }

        try registerListeners()
        queue.async { [weak self] in
            self?.scheduleEnforcement(after: 0)
        }
    }

    private func registerListeners() throws {
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyServiceRestarted,
        ]

        var addedSelectors: [AudioObjectPropertySelector] = []
        for selector in selectors {
            var address = propertyAddress(selector)
            let status = AudioObjectAddPropertyListenerBlock(
                systemObject,
                &address,
                queue,
                listener
            )
            guard status == noErr else {
                for addedSelector in addedSelectors {
                    removeListener(for: addedSelector)
                }
                throw PriorityError.coreAudio(
                    operation: "register CoreAudio listener",
                    status: status
                )
            }
            addedSelectors.append(selector)
        }
    }

    private func removeListener(for selector: AudioObjectPropertySelector) {
        var address = propertyAddress(selector)
        _ = AudioObjectRemovePropertyListenerBlock(
            systemObject,
            &address,
            queue,
            listener
        )
    }

    private func restoreListeners(attempt: Int) {
        do {
            // A CoreAudio reset invalidates listener state. Removing first also
            // makes retries and duplicate restart notifications idempotent.
            for selector in [
                kAudioHardwarePropertyDevices,
                kAudioHardwarePropertyDefaultInputDevice,
                kAudioHardwarePropertyServiceRestarted,
            ] {
                removeListener(for: selector)
            }
            try registerListeners()
            scheduleEnforcement(after: 0.2)
        } catch {
            let delay = min(pow(2.0, Double(attempt - 1)), 30)
            log("Could not restore CoreAudio listeners: \(error); retrying in \(Int(delay))s")
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.restoreListeners(attempt: attempt + 1)
            }
        }
    }

    private func scheduleEnforcement(after delay: TimeInterval) {
        pendingEnforcement?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingEnforcement = nil
            self?.runEnforcement()
        }
        pendingEnforcement = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func runEnforcement() {
        do {
            switch try enforce() {
            case let .changed(device):
                lastUnavailableMessage = nil
                log("Selected \(device.name) [\(device.uid)] as the default input")
            case .unchanged:
                lastUnavailableMessage = nil
            case .unavailable:
                reportUnavailable("Preferred input is not connected")
            case let .ambiguous(devices):
                let descriptions = devices.map { "\($0.name) [\($0.uid)]" }.joined(separator: ", ")
                reportUnavailable("Preferred input name is ambiguous: \(descriptions)")
            }
        } catch {
            log("Enforcement failed: \(error)")
        }
    }

    private func reportUnavailable(_ message: String) {
        guard message != lastUnavailableMessage else { return }
        lastUnavailableMessage = message
        log(message)
    }
}

private func parseArguments(_ arguments: [String]) throws -> Configuration {
    var configuration = Configuration()
    var index = 0

    while index < arguments.count {
        switch arguments[index] {
        case "--once":
            configuration.command = .once
        case "--list":
            configuration.command = .list
        case "--self-test":
            configuration.command = .selfTest
        case "-h", "--help":
            configuration.command = .help
        default:
            throw PriorityError.argument("unknown argument: \(arguments[index])")
        }
        index += 1
    }

    return configuration
}

private func printUsage() {
    print("""
    Usage: audio-input-priority [options]

      --once                Enforce once and exit
      --list                List connected input devices and exit
      --self-test           Run device-matching tests and exit
      -h, --help            Show this help
    """)
}

private func listInputDevices() throws {
    let defaultInput = try readDefaultDevice(selector: kAudioHardwarePropertyDefaultInputDevice)
    let devices = try inputDevices().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    if devices.isEmpty {
        print("No input devices found.")
        return
    }

    for device in devices {
        let suffix = device.id == defaultInput ? " (default)" : ""
        print("\(device.name)\(suffix)\n  UID: \(device.uid)")
    }
}

private func runSelfTests() throws {
    let wave = AudioDevice(id: 1, name: "Wave:3", uid: "wave-uid")
    let elgatoWave = AudioDevice(id: 2, name: "Elgato Wave:3", uid: "elgato-wave-uid")
    let airPods = AudioDevice(id: 3, name: "Kai's AirPods Pro", uid: "airpods-uid")

    func selectedID(_ result: DeviceMatch) -> AudioDeviceID? {
        guard case let .device(device) = result else { return nil }
        return device.id
    }

    guard selectedID(matchDevice(in: [wave, airPods], preferredName: "wave:3")) == 1 else {
        throw PriorityError.selfTest("case-insensitive exact name did not match")
    }

    guard selectedID(matchDevice(in: [elgatoWave, airPods], preferredName: "wave:3")) == 2 else {
        throw PriorityError.selfTest("unique name fragment did not match")
    }

    guard case .ambiguous = matchDevice(
        in: [wave, elgatoWave, airPods],
        preferredName: "Wave"
    ) else {
        throw PriorityError.selfTest("ambiguous name fragment was not rejected")
    }

    guard case .unavailable = matchDevice(in: [airPods], preferredName: "Wave") else {
        throw PriorityError.selfTest("missing preferred device was not reported")
    }

    print("Self-tests passed.")
}

do {
    let configuration = try parseArguments(Array(CommandLine.arguments.dropFirst()))
    switch configuration.command {
    case .help:
        printUsage()
    case .list:
        try listInputDevices()
    case .selfTest:
        try runSelfTests()
    case .once:
        switch try enforce() {
        case let .changed(device):
            print("Selected \(device.name) [\(device.uid)].")
        case let .unchanged(device):
            print("Already selected \(device.name) [\(device.uid)].")
        case .unavailable:
            throw PriorityError.argument("preferred input is not connected")
        case let .ambiguous(devices):
            let values = devices.map { "\($0.name) [\($0.uid)]" }.joined(separator: ", ")
            throw PriorityError.argument("preferred input name is ambiguous: \(values)")
        }
    case .watch:
        let agent = AudioInputPriorityAgent()
        try agent.start()
        log("Watching for preferred input name '\(preferredInputName)'")
        dispatchMain()
    }
} catch {
    FileHandle.standardError.write(Data("audio-input-priority: \(error)\n".utf8))
    exit(1)
}
