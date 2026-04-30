import Foundation

public struct LargestFilesZipRecipe: Recipe {
    public let name = "LargestFilesZip"
    public let descriptor = RecipeDescriptor(
        name: "LargestFilesZip",
        displayName: "Zip Largest Files",
        summary: "find the largest files in a folder and zip them",
        examples: [
            "find the 3 largest files in ~/Downloads and zip them",
            "find the largest files in my Downloads folder",
            "zip the biggest files from downloads",
            "compress the huge files in ~/Desktop",
            "archive the top three space hogs from documents"
        ],
        intentKeywords: ["largest", "biggest", "heaviest", "large", "huge", "massive", "space hog", "file", "files", "zip", "archive", "compress", "downloads", "folder"],
        missingParameterMessage: "Include a readable folder hint, like `downloads`, `desktop`, or `in ~/Downloads`."
    )

    public init() {}

    public func prepare(prompt: String, context: AgentContext) throws -> PreparedTask? {
        let sizeIntent = PromptParsing.containsAny(["largest", "biggest", "heaviest", "heavy", "large", "huge", "big", "massive", "fattest", "space hog", "space hogs"], in: prompt)
        let fileIntent = PromptParsing.containsAny(["file", "files", "stuff", "items", "downloads", "documents", "docs"], in: prompt)
        let archiveIntent = PromptParsing.containsAny(["zip", "archive", "compress"], in: prompt)
        let folderToken = context.pathPolicy.folderCandidate(in: prompt)

        guard sizeIntent, fileIntent || archiveIntent || folderToken != nil else {
            return nil
        }

        guard let folderToken else {
            throw AgentError.invalidPrompt("I can find and zip the largest files, but I need a folder. Try: `find the largest files in downloads`.")
        }

        let folder = try context.pathPolicy.requireReadableFolder(folderToken)
        let count = max(1, PromptParsing.integer(in: prompt, default: 3))
        let candidates = try largestFiles(in: folder, count: count)

        guard candidates.count >= count else {
            throw AgentError.invalidPath("Found only \(candidates.count) regular files in \(folder.path), but the task asked for \(count).")
        }

        let id = UUID()
        let stamp = PromptParsing.fileTimestamp(context.dateProvider())
        let output = context.outputRoot
            .appendingPathComponent("largest-files-\(stamp)-\(PromptParsing.shortID(id))")
            .appendingPathExtension("zip")
        try context.pathPolicy.ensureAllowedOutput(output)

        let selected = Array(candidates.prefix(count))
        return PreparedTask(
            id: id,
            recipeName: name,
            prompt: prompt,
            inputSummary: [
                "Folder: \(folder.path)",
                "Files to include: \(selected.count)"
            ],
            outputPaths: [output],
            dryRunSummary: selected.map { "\($0.relativePath) (\(ByteCountFormatter.string(fromByteCount: Int64($0.size), countStyle: .file)))" },
            safetyWarnings: [
                "Will write one zip archive under \(context.outputRoot.path).",
                "Uses Info-ZIP Deflate compression; already-compressed media may not shrink much."
            ],
            stageLabels: ["Scan files", "Create zip", "Verify archive"],
            metadata: [
                "folderPath": folder.path,
                "count": String(count),
                "archivePath": output.path,
                "expectedEntries": PromptParsing.metadataList(selected.map(\.relativePath))
            ],
            createdAt: context.dateProvider()
        )
    }

    public func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        guard
            let folderPath = task.metadata["folderPath"],
            let archivePath = task.metadata["archivePath"]
        else {
            throw AgentError.executionFailed("Prepared task metadata is missing.")
        }

        let folder = URL(fileURLWithPath: folderPath)
        let archive = URL(fileURLWithPath: archivePath)
        let expectedEntries = PromptParsing.listFromMetadata(task.metadata["expectedEntries"])

        emit(TaskEvent(kind: .stageChanged, stage: "Scan files", message: "Using dry-run file ranking", progress: 0.25))

        try FileManager.default.createDirectory(
            at: archive.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: archive.path) {
            try FileManager.default.removeItem(at: archive)
        }

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Create zip",
            message: "Compressing \(expectedEntries.count) files into \(archive.lastPathComponent)",
            progress: 0.5
        ))
        let result = try ProcessRunner.run(
            "/usr/bin/zip",
            arguments: ["-9", "-q", archive.path] + expectedEntries,
            currentDirectory: folder
        )
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("zip failed: \(result.standardError.isEmpty ? result.standardOutput : result.standardError)")
        }

        emit(TaskEvent(kind: .stageChanged, stage: "Verify archive", message: "Checking archive contents", progress: 0.8))
        let compression = try verifyArchive(archive, expectedEntries: expectedEntries)

        emit(TaskEvent(
            kind: .verificationPassed,
            stage: "Verify archive",
            message: "Verified \(expectedEntries.count) archive entries; \(compression.summary)",
            progress: 1.0,
            artifactPaths: [archive]
        ))
        return [archive]
    }

    private func largestFiles(in folder: URL, count: Int) throws -> [FileCandidate] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        ) else {
            throw AgentError.invalidPath("Could not scan folder: \(folder.path)")
        }

        var files: [FileCandidate] = []
        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                continue
            }

            let size = values.fileSize ?? 0
            guard size > 0 else { continue }

            let relativePath = relativePath(from: folder, to: fileURL)
            files.append(FileCandidate(url: fileURL, relativePath: relativePath, size: size))
        }

        return files.sorted {
            if $0.size == $1.size {
                return $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
            }
            return $0.size > $1.size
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

    private func verifyArchive(_ archive: URL, expectedEntries: [String]) throws -> CompressionSummary {
        guard FileManager.default.fileExists(atPath: archive.path) else {
            throw AgentError.verificationFailed("Archive was not created: \(archive.path)")
        }

        let result = try ProcessRunner.run("/usr/bin/unzip", arguments: ["-Z1", archive.path])
        guard result.terminationStatus == 0 else {
            throw AgentError.verificationFailed("Could not inspect archive: \(result.standardError)")
        }

        let actualEntries = result.standardOutput
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }

        guard actualEntries.count == expectedEntries.count else {
            throw AgentError.verificationFailed("Archive contains \(actualEntries.count) entries, expected \(expectedEntries.count).")
        }

        guard Set(actualEntries) == Set(expectedEntries) else {
            throw AgentError.verificationFailed("Archive entries did not match the dry-run selection.")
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

    private struct FileCandidate {
        let url: URL
        let relativePath: String
        let size: Int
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

        var summary: String {
            guard originalBytes > 0 else {
                return "compression stats unavailable"
            }
            let saved = max(0, originalBytes - compressedBytes)
            let percent = Int((Double(saved) / Double(originalBytes) * 100).rounded())
            return "\(deflatedCount)/\(entryCount) entries deflated, \(percent)% smaller payload"
        }
    }
}
