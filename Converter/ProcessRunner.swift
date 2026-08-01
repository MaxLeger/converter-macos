import Foundation

struct ProcessResult: Equatable, Sendable {
    let terminationStatus: Int32
    let lines: [String]
}

protocol ProcessRunning: Sendable {
    func run(
        executable: String,
        arguments: [String],
        onLine: @escaping @Sendable (String) async -> Void
    ) async throws -> ProcessResult

    func cancel()
}

final class CancellableProcessRunner: ProcessRunning, @unchecked Sendable {
    private let state = ProcessState()

    func run(
        executable: String,
        arguments: [String],
        onLine: @escaping @Sendable (String) async -> Void = { _ in }
    ) async throws -> ProcessResult {
        try Task.checkCancellation()

        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe

        var environment = ProcessInfo.processInfo.environment
        let commonPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        environment["PATH"] = commonPaths.joined(separator: ":")
            + ":" + (environment["PATH"] ?? "")
        process.environment = environment
        state.set(process)

        let outputTask = Task.detached(priority: .utility) { () throws -> [String] in
            var lines: [String] = []
            for try await line in pipe.fileHandleForReading.bytes.lines {
                lines.append(line)
                await onLine(line)
            }
            return lines
        }

        do {
            let status = try await withTaskCancellationHandler {
                try await waitForExit(process, pipe: pipe)
            } onCancel: {
                self.state.terminate()
            }
            let lines = try await outputTask.value
            state.clear(process)
            try Task.checkCancellation()
            return ProcessResult(terminationStatus: status, lines: lines)
        } catch {
            state.terminate()
            state.clear(process)
            outputTask.cancel()
            if Task.isCancelled || error is CancellationError {
                throw CancellationError()
            }
            throw error
        }
    }

    func cancel() {
        state.terminate()
    }

    private func waitForExit(_ process: Process, pipe: Pipe) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            let gate = ContinuationGate()
            process.terminationHandler = { finished in
                gate.resume {
                    continuation.resume(returning: finished.terminationStatus)
                }
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                pipe.fileHandleForWriting.closeFile()
                gate.resume {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

private final class ProcessState: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?

    func set(_ process: Process) {
        lock.lock()
        self.process = process
        lock.unlock()
    }

    func clear(_ process: Process) {
        lock.lock()
        if self.process === process {
            self.process = nil
        }
        lock.unlock()
    }

    func terminate() {
        lock.lock()
        let process = self.process
        lock.unlock()
        if process?.isRunning == true {
            process?.terminate()
        }
    }
}

private final class ContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func resume(_ action: () -> Void) {
        lock.lock()
        guard !resumed else {
            lock.unlock()
            return
        }
        resumed = true
        lock.unlock()
        action()
    }
}
