import Foundation
import Darwin

struct ProcessResult {
    let terminationStatus: Int32
    let standardOutput: String
    let standardError: String
}

enum ProcessRunner {
    static func run(
        _ executablePath: String,
        arguments: [String],
        currentDirectory: URL? = nil,
        environment: [String: String]? = nil,
        standardInput: String? = nil
    ) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectory
        process.environment = environment

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let stdin = standardInput.map { _ in Pipe() }
        if let stdin {
            process.standardInput = stdin
        }

        try process.run()
        if let standardInput, let stdin {
            stdin.fileHandleForWriting.write(Data(standardInput.utf8))
            try? stdin.fileHandleForWriting.close()
        }

        while process.isRunning {
            if Task.isCancelled {
                process.terminate()
                for _ in 0..<50 where process.isRunning {
                    Thread.sleep(forTimeInterval: 0.02)
                }
                if process.isRunning {
                    Darwin.kill(process.processIdentifier, SIGKILL)
                }
                throw CancellationError()
            }
            Thread.sleep(forTimeInterval: 0.02)
        }

        let outputData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errorData = stderr.fileHandleForReading.readDataToEndOfFile()

        return ProcessResult(
            terminationStatus: process.terminationStatus,
            standardOutput: String(data: outputData, encoding: .utf8) ?? "",
            standardError: String(data: errorData, encoding: .utf8) ?? ""
        )
    }
}
