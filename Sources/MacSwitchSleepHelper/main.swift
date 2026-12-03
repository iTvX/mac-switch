import CSystemNotify
import Darwin
import Foundation
import MachO
import Security
import SleepHelperCore

struct HelperFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Runs the fixed system tool with fixed arguments chosen by the caller in this file.
/// Nothing a client sends reaches the command line.
func runPmset(_ arguments: [String], timeoutMessage: String, failureMessage: String) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = arguments
    process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in done.signal() }
    try process.run()
    if done.wait(timeout: .now() + 5) != .success {
        process.terminate()
        if done.wait(timeout: .now() + 1) != .success { kill(process.processIdentifier, SIGKILL) }
        throw HelperFailure(message: timeoutMessage)
    }
    guard process.terminationStatus == 0 else { throw HelperFailure(message: failureMessage) }
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}

struct SystemSleepPower: SleepPowerControlling {
    private func run(_ arguments: [String]) throws -> String {
        try runPmset(arguments, timeoutMessage: "The system sleep request timed out.", failureMessage: "macOS rejected the sleep setting.")
    }

    func isSleepDisabled() throws -> Bool {
        if let disabled = SleepPowerState.parse(try run(["-g", "live"])) { return disabled }
        throw HelperFailure(message: "macOS did not report its sleep setting.")
    }

    func setSleepDisabled(_ disabled: Bool) throws {
        _ = try run(["-a", "disablesleep", disabled ? "1" : "0"])
        guard try isSleepDisabled() == disabled else { throw HelperFailure(message: "macOS did not confirm the sleep setting.") }
    }
}

struct RecoveryStore: SleepRecoveryStoring {
    // Fixed root-owned location. There are no client-provided paths or shell commands.
    private let directory = URL(fileURLWithPath: "/var/db/com.maxyu.macswitch.sleep-helper", isDirectory: true)
    private var file: URL { directory.appendingPathComponent("recovery") }
    private func validateDirectory() throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              attributes[.ownerAccountID] as? Int == 0,
              (attributes[.posixPermissions] as? Int ?? 0) & 0o022 == 0 else {
            throw HelperFailure(message: "The sleep recovery directory is not secure.")
        }
    }
    func needsRecovery() throws -> Bool {
        guard FileManager.default.fileExists(atPath: directory.path) else { return false }
        try validateDirectory()
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              attributes[.ownerAccountID] as? Int == 0 else {
            throw HelperFailure(message: "The sleep recovery record is not secure.")
        }
        return true
    }
    func setNeedsRecovery(_ value: Bool) throws {
        if value {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try validateDirectory()
            try Data("1".utf8).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } else if try needsRecovery() {
            try FileManager.default.removeItem(at: file)
        }
    }
}

/// PowerUIAgent's own preferences, in root's domain: the agent runs as root and reads no other.
/// Two fixed keys in one fixed domain; no client-provided names, paths, or commands.
struct RootChargePreferences: ChargePreferenceStoring {
    private var domain: CFString { "com.apple.smartcharging.topoffprotection" as CFString }
    private var featureKey: CFString { "MCLFeatureState" as CFString }
    private var limitKey: CFString { "mclLimitValue" as CFString }
    private var reloadNotification: String { "com.apple.smartcharging.defaultschanged" }
    private var user: CFString { kCFPreferencesCurrentUser }

    private func requireRoot() throws {
        guard geteuid() == 0 else { throw ChargeLimitFailure.notSaved }
    }

    /// A by-host copy shadows the any-host one for the agent, so it is read first here too.
    private func number(_ key: CFString) -> NSNumber? {
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            if let value = CFPreferencesCopyValue(key, domain, user, host) { return value as? NSNumber }
        }
        return nil
    }

    private func set(_ key: CFString, _ value: Int) {
        CFPreferencesSetValue(key, value as CFNumber, domain, user, kCFPreferencesAnyHost)
        // Another tool may have left a by-host copy. Keep it in step so it cannot win.
        if CFPreferencesCopyValue(key, domain, user, kCFPreferencesCurrentHost) != nil {
            CFPreferencesSetValue(key, value as CFNumber, domain, user, kCFPreferencesCurrentHost)
        }
    }

    /// The any-host copy is the one written here, so it alone decides success.
    private func synchronize() -> Bool {
        _ = CFPreferencesSynchronize(domain, user, kCFPreferencesCurrentHost)
        return CFPreferencesSynchronize(domain, user, kCFPreferencesAnyHost)
    }

    func read() throws -> ChargePreferenceState {
        try requireRoot()
        _ = synchronize()
        let limit = number(limitKey)?.intValue
        return ChargePreferenceState(
            featureEnabled: number(featureKey).map { $0.intValue == 1 },
            limit: limit.flatMap { (1...100).contains($0) ? $0 : nil }
        )
    }

    func write(limit: Int) throws {
        try requireRoot()
        guard (ChargeLimitPolicy.minimum...ChargeLimitPolicy.maximum).contains(limit) else { throw ChargeLimitFailure.invalidLimit }
        set(featureKey, 1)
        set(limitKey, limit)
        guard synchronize(), MSNotifyPost(reloadNotification) == 0 else { throw ChargeLimitFailure.notSaved }
    }

    func writeStoredLimit(_ limit: Int) throws {
        try requireRoot()
        guard (ChargeLimitPolicy.systemMinimum...ChargeLimitPolicy.maximum).contains(limit) else { throw ChargeLimitFailure.invalidLimit }
        set(limitKey, limit)
        guard synchronize() else { throw ChargeLimitFailure.notSaved }
    }
}

struct PmsetChargeRegistration: ChargeRegistrationReading {
    func registration() throws -> ChargeLimitRegistration {
        let output = try runPmset(["-g", "battlimit"], timeoutMessage: ChargeLimitFailure.unreadable.message, failureMessage: ChargeLimitFailure.unreadable.message)
        guard let registration = ChargeLimitRegistration.parse(output) else { throw ChargeLimitFailure.unreadable }
        return registration
    }
}

/// The installed helper replaces itself with a newer signed build. Fixed system paths only.
/// Removal is done by the app with the administrator password, never over XPC.
struct InstalledHelperMaintenance: HelperMaintaining {
    let helperRequirement: String

    private static func isRootOwnedDirectory(_ path: String, mode: mode_t = 0o022) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFDIR && info.st_uid == 0 && (info.st_mode & mode) == 0
    }

    /// Copies a regular file into a new root-only file. A symlink as the last component is refused,
    /// and the source is opened without blocking, so a FIFO or device cannot hang the helper.
    private func copy(from source: String, to destination: String) throws {
        let input = open(source, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard input >= 0 else { throw HelperMaintenanceFailure.copyFailed }
        defer { close(input) }
        var info = stat()
        guard fstat(input, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0, info.st_size < 64 * 1024 * 1024 else { throw HelperMaintenanceFailure.invalidSource }
        let output = open(destination, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o700)
        guard output >= 0 else { throw HelperMaintenanceFailure.copyFailed }
        defer { close(output) }
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = read(input, &buffer, buffer.count)
            if count == 0 { break }
            guard count > 0, write(output, buffer, count) == count else { throw HelperMaintenanceFailure.copyFailed }
        }
        guard fsync(output) == 0 else { throw HelperMaintenanceFailure.copyFailed }
    }

    func replace(withBundledExecutable path: String) throws -> Bool {
        guard HelperSourcePath.isAcceptable(path) else { throw HelperMaintenanceFailure.invalidSource }
        guard Self.isRootOwnedDirectory(SleepHelperIdentity.installDirectory) else { throw HelperMaintenanceFailure.copyFailed }
        let installed = URL(fileURLWithPath: SleepHelperIdentity.installedExecutablePath)
        // A fresh name each time: the installer script uses its own, so neither can move the other's copy.
        let candidate = URL(fileURLWithPath: SleepHelperIdentity.installDirectory + "/." + SleepHelperIdentity.launchLabel + "." + UUID().uuidString)
        defer { unlink(candidate.path) }
        try copy(from: path, to: candidate.path)
        // Checked after copying: only root can change the copy, so what was checked is what is installed.
        guard HelperCodeCheck.satisfies(candidate, requirement: helperRequirement) else { throw HelperMaintenanceFailure.notOurs }
        switch HelperUpdateDecision(
            installed: HelperCodeCheck.signingTimestamp(installed),
            candidate: HelperCodeCheck.signingTimestamp(candidate)
        ) {
        case .upToDate: return false
        case .refuse: throw HelperMaintenanceFailure.older
        case .replace: break
        }
        guard chmod(candidate.path, 0o755) == 0, rename(candidate.path, installed.path) == 0 else {
            throw HelperMaintenanceFailure.copyFailed
        }
        return true
    }
}

func executablePath() -> String? {
    var pathSize: UInt32 = 0
    _ = _NSGetExecutablePath(nil, &pathSize)
    var pathBuffer = [CChar](repeating: 0, count: Int(pathSize))
    guard _NSGetExecutablePath(&pathBuffer, &pathSize) == 0 else { return nil }
    let bytes = pathBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    return URL(fileURLWithPath: String(decoding: bytes, as: UTF8.self)).resolvingSymlinksInPath().path
}

guard getuid() == 0,
      let team = SleepHelperIdentity.ownTeam(),
      let requirement = SleepHelperIdentity.requirement(identifier: SleepHelperIdentity.appIdentifier, team: team),
      let helperRequirement = HelperCodeCheck.requirement(team: team),
      let ownPath = executablePath() else { exit(78) }
// Started from inside the app by the SMAppService registration of 1.1.21–1.1.25: stay idle
// until the app removes that registration, instead of exiting into a KeepAlive restart loop.
guard ownPath == SleepHelperIdentity.installedExecutablePath else { dispatchMain() }
do {
    let coordinator = try SleepLeaseCoordinator(power: SystemSleepPower(), recovery: RecoveryStore())
    let chargeLimit = ChargeLimitController(
        agent: PowerUIChargeAgent(clientName: "MacSwitch"),
        preferences: RootChargePreferences(),
        registration: PmsetChargeRegistration(),
        isSupportedSystem: {
            ChargeLimitPolicy.isSupportedSystem(
                majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                isAppleSilicon: ChargeLimitPolicy.isAppleSilicon,
                hasInternalBattery: BatteryPowerSource.hasInternalBattery
            )
        },
        canReleaseOnThisSystem: {
            ChargeLimitPolicy.canRelease(
                majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                isAppleSilicon: ChargeLimitPolicy.isAppleSilicon,
                hasInternalBattery: BatteryPowerSource.hasInternalBattery
            )
        }
    )
    let maintenance = InstalledHelperMaintenance(helperRequirement: helperRequirement)
    let server = SleepHelperServer(coordinator: coordinator, requirement: requirement, chargeLimit: chargeLimit, maintenance: maintenance)
    let listener = NSXPCListener(machServiceName: SleepHelperIdentity.machServiceName)
    listener.delegate = server
    server.start()
    let replacementMonitor = try ExecutableReplacementMonitor(urls: [URL(fileURLWithPath: ownPath)]) { server.stopForUpdate() }
    listener.resume()
    withExtendedLifetime((server, listener, replacementMonitor)) { dispatchMain() }
} catch { exit(1) }
