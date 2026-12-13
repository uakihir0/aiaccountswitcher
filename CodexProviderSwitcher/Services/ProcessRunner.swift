import Foundation

public struct ProcessResult: Sendable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
    public var timedOut: Bool

    public var succeeded: Bool { exitCode == 0 && !timedOut }
}

/// Runs an executable directly (never through a shell) with a timeout.
public enum ProcessRunner {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var out = Data()
        var err = Data()
        var timedOut = false
        let process = Process()
    }

    public static func run(
        _ executable: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        timeout: TimeInterval
    ) async throws -> ProcessResult {
        let state = State()
        let process = state.process
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.standardInput = FileHandle.nullDevice
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            state.lock.withLock { state.out.append(data) }
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            state.lock.withLock { state.err.append(data) }
        }

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                let restOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                let restErr = errPipe.fileHandleForReading.readDataToEndOfFile()
                let result: ProcessResult = state.lock.withLock {
                    state.out.append(restOut)
                    state.err.append(restErr)
                    return ProcessResult(
                        exitCode: proc.terminationStatus,
                        stdout: String(decoding: state.out, as: UTF8.self),
                        stderr: String(decoding: state.err, as: UTF8.self),
                        timedOut: state.timedOut
                    )
                }
                continuation.resume(returning: result)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if state.process.isRunning {
                    state.lock.withLock { state.timedOut = true }
                    state.process.terminate()
                }
            }
        }
    }
}
