import Foundation

public struct DynamicFileWorkflowRecipe: Recipe {
    public let name = PlanningPipeline.dynamicRecipeName
    public let descriptor = RecipeDescriptor(
        name: PlanningPipeline.dynamicRecipeName,
        displayName: "Dynamic File Workflow",
        summary: "compose safe file workflow actions like list, filter, zip, and summarize",
        examples: [
            "find PDFs over 10MB in ~/Downloads and zip them",
            "summarize files in ~/Desktop by extension"
        ],
        intentKeywords: ["file", "files", "folder", "zip", "archive", "summarize", "summary", "extension", "pdf", "docx"],
        missingParameterMessage: "Include a readable folder and a safe file action."
    )

    public init() {}

    public func prepare(prompt: String, context: AgentContext) throws -> PreparedTask? {
        nil
    }

    public func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        guard let plan = task.executionPlan else {
            throw AgentError.executionFailed("Dynamic workflow is missing its execution plan.")
        }

        var state = FileWorkflowState()
        let total = max(plan.steps.count, 1)

        for (index, step) in plan.steps.enumerated() {
            let progress = min(0.88, 0.1 + (Double(index) / Double(total)) * 0.78)
            emit(TaskEvent(
                kind: .stageChanged,
                stage: step.title,
                message: step.title,
                progress: progress
            ))

            try execute(step: step, state: &state, context: context)

            emit(TaskEvent(
                kind: .progress,
                stage: step.title,
                message: step.expectedResult,
                progress: min(0.9, progress + 0.08),
                artifactPaths: state.artifacts
            ))
        }

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Verify outputs",
            message: "Checking managed outputs",
            progress: 0.94,
            artifactPaths: state.artifacts
        ))

        let artifacts = state.artifacts.isEmpty ? task.outputPaths : state.artifacts
        try verifyOutputs(artifacts)

        let verifierMessage = artifacts.isEmpty
            ? "Verified dynamic workflow completed without file writes"
            : "Verified \(artifacts.count) managed output\(artifacts.count == 1 ? "" : "s")"

        emit(TaskEvent(
            kind: .verificationPassed,
            stage: "Verify outputs",
            message: verifierMessage,
            progress: 1.0,
            artifactPaths: artifacts
        ))

        return artifacts
    }

    private func execute(
        step: PlanStep,
        state: inout FileWorkflowState,
        context: AgentContext
    ) throws {
        switch step.actionID {
        case "listFiles":
            let folder = try readableFolder(from: step)
            let recursive = step.arguments.bool("recursive", default: true)
            state.files = try listFiles(in: folder, recursive: recursive)
            state.selectedFiles = state.files

        case "filterFiles":
            let extensions = normalizedExtensions(from: step)
            let minBytes = step.arguments.int("minBytes")
            state.files = state.files.filter { file in
                let extensionMatches = extensions.isEmpty || extensions.contains(file.fileExtension)
                let sizeMatches = minBytes.map { file.size >= $0 } ?? true
                return extensionMatches && sizeMatches
            }
            state.selectedFiles = state.files

        case "sortFiles":
            let sortBy = step.arguments.string("sortBy") ?? "name"
            let descending = step.arguments.bool("descending", default: sortBy == "size")
            state.files = sorted(state.files, by: sortBy, descending: descending)
            state.selectedFiles = state.files

        case "selectFiles":
            if let count = step.arguments.int("count"), count > 0 {
                state.selectedFiles = Array(state.files.prefix(count))
            } else {
                state.selectedFiles = state.files
            }

        case "zipFiles":
            let output = try outputURL(from: step, key: "outputPath", context: context)
            let folder = try readableFolder(from: step)
            let archive = try zip(files: state.selectedOrAll, rootedAt: folder, output: output)
            state.artifacts.append(archive)

        case "convertDocxToPdf":
            guard context.docConverter.isAvailable else {
                throw AgentError.missingDependency(
                    "LibreOffice is required for .docx to .pdf conversion. Install it with `brew install --cask libreoffice`, or set AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1 for demo-only mock conversion."
                )
            }
            let outputDirectory = try outputURL(from: step, key: "outputDirectory", context: context)
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            let docxFiles = state.selectedOrAll.filter { $0.fileExtension == "docx" }
            guard !docxFiles.isEmpty else {
                throw AgentError.invalidPath("No .docx files were selected for conversion.")
            }
            for file in docxFiles {
                let pdf = try context.docConverter.convertDocxToPdf(input: file.url, outputDirectory: outputDirectory)
                state.artifacts.append(pdf)
            }

        case "writeMarkdownSummary":
            let output = try outputURL(from: step, key: "outputPath", context: context)
            try writeMarkdownSummary(
                files: state.selectedOrAll,
                output: output,
                title: step.arguments.string("title") ?? "File Summary",
                groupBy: step.arguments.string("groupBy") ?? "extension"
            )
            state.artifacts.append(output)

        case "writeJSONSummary":
            let output = try outputURL(from: step, key: "outputPath", context: context)
            try writeJSONSummary(files: state.selectedOrAll, output: output)
            state.artifacts.append(output)

        case "revealPath":
            guard let path = step.arguments.string("path") else {
                throw AgentError.invalidPrompt("revealPath requires a managed output path.")
            }
            let url = URL(fileURLWithPath: path).standardizedFileURL
            try context.pathPolicy.ensureAllowedOutput(url)
            try context.urlPresenter.open(url)

        default:
            throw AgentError.unsupportedPromptWithSuggestion("Unsupported dynamic action: \(step.actionID)")
        }
    }

    private func readableFolder(from step: PlanStep) throws -> URL {
        guard let folderPath = step.arguments.string("folderPath") else {
            throw AgentError.invalidPrompt("\(step.actionID) requires folderPath.")
        }
        return URL(fileURLWithPath: folderPath, isDirectory: true).standardizedFileURL
    }

    private func outputURL(from step: PlanStep, key: String, context: AgentContext) throws -> URL {
        guard let outputPath = step.arguments.string(key) else {
            throw AgentError.invalidPrompt("\(step.actionID) requires \(key).")
        }
        let output = URL(fileURLWithPath: outputPath).standardizedFileURL
        try context.pathPolicy.ensureAllowedOutput(output)
        return output
    }

    private func normalizedExtensions(from step: PlanStep) -> Set<String> {
        var values = step.arguments.stringArray("extensions")
        if let value = step.arguments.string("extension") {
            values.append(value)
        }
        return Set(values.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) })
    }

    private func listFiles(in folder: URL, recursive: Bool) throws -> [FileWorkflowFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let urls: [URL]

        if recursive {
            guard let enumerator = FileManager.default.enumerator(
                at: folder,
                includingPropertiesForKeys: keys,
                options: [.skipsPackageDescendants, .skipsHiddenFiles]
            ) else {
                throw AgentError.invalidPath("Could not scan folder: \(folder.path)")
            }
            urls = enumerator.compactMap { $0 as? URL }
        } else {
            urls = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            )
        }

        return try urls.compactMap { url in
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                return nil
            }
            let size = values.fileSize ?? 0
            return FileWorkflowFile(
                url: url,
                relativePath: relativePath(from: folder, to: url),
                size: size
            )
        }
        .sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    private func sorted(
        _ files: [FileWorkflowFile],
        by sortBy: String,
        descending: Bool
    ) -> [FileWorkflowFile] {
        files.sorted { lhs, rhs in
            let comparison: ComparisonResult
            switch sortBy {
            case "size":
                if lhs.size == rhs.size {
                    comparison = lhs.relativePath.localizedStandardCompare(rhs.relativePath)
                } else {
                    return descending ? lhs.size > rhs.size : lhs.size < rhs.size
                }
            case "extension":
                comparison = lhs.fileExtension.localizedStandardCompare(rhs.fileExtension)
            case "path":
                comparison = lhs.relativePath.localizedStandardCompare(rhs.relativePath)
            default:
                comparison = lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent)
            }
            return descending ? comparison == .orderedDescending : comparison == .orderedAscending
        }
    }

    private func zip(files: [FileWorkflowFile], rootedAt folder: URL, output: URL) throws -> URL {
        guard !files.isEmpty else {
            throw AgentError.invalidPath("No files matched the dynamic plan filters.")
        }

        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.removeItem(at: output)
        }

        let entries = files.map(\.relativePath)
        let result = try ProcessRunner.run(
            "/usr/bin/zip",
            arguments: ["-9", "-q", output.path] + entries,
            currentDirectory: folder
        )
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("zip failed: \(result.standardError.isEmpty ? result.standardOutput : result.standardError)")
        }

        _ = try verifyArchive(output, expectedEntries: entries)
        return output
    }

    private func writeMarkdownSummary(
        files: [FileWorkflowFile],
        output: URL,
        title: String,
        groupBy: String
    ) throws {
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let grouped = Dictionary(grouping: files) { file in
            groupBy == "extension" ? file.displayExtension : "files"
        }

        var lines = ["# \(title)", "", "Total files: \(files.count)", ""]
        for key in grouped.keys.sorted() {
            let groupFiles = grouped[key] ?? []
            lines.append("## \(key) (\(groupFiles.count))")
            for file in groupFiles.sorted(by: { $0.relativePath < $1.relativePath }).prefix(20) {
                lines.append("- `\(file.relativePath)` - \(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))")
            }
            lines.append("")
        }

        try lines.joined(separator: "\n").write(to: output, atomically: true, encoding: .utf8)
    }

    private func writeJSONSummary(files: [FileWorkflowFile], output: URL) throws {
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let payload: [String: Any] = [
            "totalFiles": files.count,
            "files": files.map {
                [
                    "path": $0.relativePath,
                    "extension": $0.displayExtension,
                    "size": $0.size
                ] as [String: Any]
            }
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output)
    }

    private func verifyOutputs(_ artifacts: [URL]) throws {
        for artifact in artifacts {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: artifact.path, isDirectory: &isDirectory) else {
                throw AgentError.verificationFailed("Missing output: \(artifact.path)")
            }
            if !isDirectory.boolValue {
                let attributes = try FileManager.default.attributesOfItem(atPath: artifact.path)
                let size = attributes[.size] as? NSNumber
                guard size?.intValue ?? 0 > 0 else {
                    throw AgentError.verificationFailed("Output is empty: \(artifact.path)")
                }
            }
        }
    }

    private func verifyArchive(_ archive: URL, expectedEntries: [String]) throws -> CompressionSummary {
        let result = try ProcessRunner.run("/usr/bin/unzip", arguments: ["-Z1", archive.path])
        guard result.terminationStatus == 0 else {
            throw AgentError.verificationFailed("Could not inspect archive: \(result.standardError)")
        }

        let actualEntries = result.standardOutput
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }

        guard Set(actualEntries) == Set(expectedEntries) else {
            throw AgentError.verificationFailed("Archive entries did not match selected files.")
        }

        let integrity = try ProcessRunner.run("/usr/bin/unzip", arguments: ["-tqq", archive.path])
        guard integrity.terminationStatus == 0 else {
            throw AgentError.verificationFailed("Archive integrity check failed: \(integrity.standardError)")
        }

        return try compressionSummary(for: archive, expectedEntries: expectedEntries)
    }

    private func compressionSummary(for archive: URL, expectedEntries: [String]) throws -> CompressionSummary {
        let result = try ProcessRunner.run("/usr/bin/unzip", arguments: ["-lv", archive.path])
        guard result.terminationStatus == 0 else {
            throw AgentError.verificationFailed("Could not inspect archive compression: \(result.standardError)")
        }

        let entries = parseCompressionEntries(from: result.standardOutput)
            .filter { expectedEntries.contains($0.name) }
        guard entries.count == expectedEntries.count else {
            throw AgentError.verificationFailed("Could not read compression stats for every archive entry.")
        }

        let originalBytes = entries.reduce(0) { $0 + $1.uncompressedSize }
        let compressedBytes = entries.reduce(0) { $0 + $1.compressedSize }
        let deflatedCount = entries.filter { $0.method.lowercased().hasPrefix("defl") }.count
        return CompressionSummary(
            originalBytes: originalBytes,
            compressedBytes: compressedBytes,
            deflatedCount: deflatedCount,
            entryCount: entries.count
        )
    }

    private func parseCompressionEntries(from output: String) -> [CompressionEntry] {
        output
            .split(separator: "\n")
            .compactMap { line -> CompressionEntry? in
                let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
                guard parts.count >= 8,
                      let uncompressedSize = Int(parts[0]),
                      parts[3].hasSuffix("%"),
                      let compressedSize = Int(parts[2]) else {
                    return nil
                }
                return CompressionEntry(
                    name: parts.dropFirst(7).joined(separator: " "),
                    method: parts[1],
                    uncompressedSize: uncompressedSize,
                    compressedSize: compressedSize
                )
            }
    }

    private func relativePath(from folder: URL, to fileURL: URL) -> String {
        let folderPath = folder.standardizedFileURL.path
        let filePath = fileURL.standardizedFileURL.path
        let prefix = folderPath.hasSuffix("/") ? folderPath : folderPath + "/"
        guard filePath.hasPrefix(prefix) else {
            return fileURL.lastPathComponent
        }
        return String(filePath.dropFirst(prefix.count))
    }

    private struct FileWorkflowState {
        var files: [FileWorkflowFile] = []
        var selectedFiles: [FileWorkflowFile] = []
        var artifacts: [URL] = []

        var selectedOrAll: [FileWorkflowFile] {
            selectedFiles.isEmpty ? files : selectedFiles
        }
    }

    private struct FileWorkflowFile {
        let url: URL
        let relativePath: String
        let size: Int

        var fileExtension: String {
            url.pathExtension.lowercased()
        }

        var displayExtension: String {
            fileExtension.isEmpty ? "(none)" : ".\(fileExtension)"
        }
    }

    private struct CompressionEntry {
        let name: String
        let method: String
        let uncompressedSize: Int
        let compressedSize: Int
    }

    private struct CompressionSummary {
        let originalBytes: Int
        let compressedBytes: Int
        let deflatedCount: Int
        let entryCount: Int
    }
}
