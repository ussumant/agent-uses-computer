import Foundation

public struct DocxToPdfRecipe: Recipe {
    public let name = "DocxToPdf"
    public let descriptor = RecipeDescriptor(
        name: "DocxToPdf",
        displayName: "DOCX to PDF",
        summary: "convert .docx files in a folder to .pdf",
        examples: [
            "convert all .docx to .pdf in ~/Desktop/docs",
            "turn my Word docs on Desktop into PDFs",
            "make PDFs from docx files in documents",
            "pdf the Word files in ~/Documents",
            "export the docs on my Desktop as PDFs"
        ],
        intentKeywords: ["convert", "turn", "make", "export", "docx", ".docx", "pdf", ".pdf", "word", "document", "documents", "docs", "word files"],
        missingParameterMessage: "Mention Word/DOCX, PDF, and a readable folder hint like `desktop` or `in ~/Desktop/docs`."
    )

    public init() {}

    public func prepare(prompt: String, context: AgentContext) throws -> PreparedTask? {
        let actionIntent = PromptParsing.containsAny(["convert", "turn", "make", "export", "create", "save", "render", "generate"], in: prompt)
        let sourceIntent = PromptParsing.containsAny(["docx", ".docx", "word", "word file", "word files", "word doc", "word docs", "word document", "word documents", "document", "documents", "doc", "docs"], in: prompt)
        let pdfIntent = PromptParsing.containsAny(["pdf", ".pdf", "pdfs"], in: prompt)
        let sourceScore = PromptParsing.matchCount(["docx", ".docx", "word", "document", "documents", "doc", "docs"], in: prompt)

        guard pdfIntent, sourceIntent, actionIntent || sourceScore > 0 else {
            return nil
        }

        guard let folderToken = context.pathPolicy.folderCandidate(in: prompt) else {
            throw AgentError.invalidPrompt("I can convert Word/DOCX files to PDF, but I need a folder. Try: `turn my Word docs on Desktop into PDFs`.")
        }

        let input = try resolveDocxInput(folderToken, context: context)
        let docxFiles = input.files
        guard !docxFiles.isEmpty else {
            throw AgentError.invalidPath("No .docx files found directly inside \(input.displayPath).")
        }

        let id = UUID()
        let stamp = PromptParsing.fileTimestamp(context.dateProvider())
        let outputDirectory = context.outputRoot
            .appendingPathComponent("docx-to-pdf-\(stamp)-\(PromptParsing.shortID(id))", isDirectory: true)
        try context.pathPolicy.ensureAllowedOutput(outputDirectory)

        let outputPaths = docxFiles.map {
            outputDirectory
                .appendingPathComponent($0.deletingPathExtension().lastPathComponent)
                .appendingPathExtension("pdf")
        }

        var warnings = ["Will write converted PDFs under \(outputDirectory.path)."]
        if isMockConverter(context.docConverter) {
            warnings.append("Using the documented mock PDF converter because LibreOffice is unavailable or mock mode was requested. Output files are demo PDFs, not true rendered documents.")
        } else if !context.docConverter.isAvailable {
            warnings.append("LibreOffice is not installed; Run will fail unless AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1 is set.")
        }

        return PreparedTask(
            id: id,
            recipeName: name,
            prompt: prompt,
            inputSummary: [
                "\(input.displayKind): \(input.displayPath)",
                "DOCX files: \(docxFiles.count)",
                "Converter: \(context.docConverter.modeDescription)"
            ],
            outputPaths: outputPaths,
            dryRunSummary: docxFiles.map { $0.lastPathComponent },
            safetyWarnings: warnings,
            stageLabels: ["Find DOCX files", "Convert to PDF", "Verify PDFs"],
            metadata: [
                "inputPath": input.displayPath,
                "inputKind": input.displayKind,
                "docxPaths": PromptParsing.metadataList(docxFiles.map(\.path)),
                "outputDirectory": outputDirectory.path,
                "expectedPdfPaths": PromptParsing.metadataList(outputPaths.map(\.path))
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
            let outputDirectoryPath = task.metadata["outputDirectory"],
            let expectedPdfMetadata = task.metadata["expectedPdfPaths"]
        else {
            throw AgentError.executionFailed("Prepared task metadata is missing.")
        }

        guard context.docConverter.isAvailable else {
            throw AgentError.missingDependency(
                "LibreOffice is required for .docx to .pdf conversion. Install it with `brew install --cask libreoffice`, or set AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1 for a demo-only mock."
            )
        }

        let docxFiles = PromptParsing.listFromMetadata(task.metadata["docxPaths"])
            .map { URL(fileURLWithPath: $0) }
        let outputDirectory = URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
        let expectedPDFs = PromptParsing.listFromMetadata(expectedPdfMetadata)
            .map { URL(fileURLWithPath: $0) }

        emit(TaskEvent(kind: .stageChanged, stage: "Find DOCX files", message: "Using dry-run file list", progress: 0.2))

        try FileManager.default.createDirectory(
            at: outputDirectory,
            withIntermediateDirectories: true
        )

        emit(TaskEvent(kind: .stageChanged, stage: "Convert to PDF", message: "Converting \(docxFiles.count) documents", progress: 0.45))
        var converted: [URL] = []
        for (index, file) in docxFiles.enumerated() {
            let output = try context.docConverter.convertDocxToPdf(
                input: file,
                outputDirectory: outputDirectory
            )
            converted.append(output)
            emit(TaskEvent(
                kind: .progress,
                stage: "Convert to PDF",
                message: "Converted \(file.lastPathComponent)",
                progress: 0.45 + (0.35 * Double(index + 1) / Double(docxFiles.count)),
                artifactPaths: [output]
            ))
        }

        emit(TaskEvent(kind: .stageChanged, stage: "Verify PDFs", message: "Checking generated PDF files", progress: 0.85))
        try verifyPDFs(expectedPDFs)

        emit(TaskEvent(
            kind: .verificationPassed,
            stage: "Verify PDFs",
            message: "Verified \(converted.count) PDFs",
            progress: 1.0,
            artifactPaths: expectedPDFs
        ))
        return expectedPDFs
    }

    private func resolveDocxInput(_ rawPath: String, context: AgentContext) throws -> DocxInput {
        let candidate = context.pathPolicy.expandUserPath(rawPath)
        if candidate.pathExtension.lowercased() == "docx" {
            let file = try context.pathPolicy.requireReadableItem(rawPath)
            let values = try file.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else {
                throw AgentError.invalidPath("DOCX path is not a regular file: \(file.path)")
            }
            guard !file.lastPathComponent.hasPrefix("~$") else {
                throw AgentError.invalidPath("That looks like a temporary Word lock file, not a document: \(file.path)")
            }
            return DocxInput(displayKind: "File", displayPath: file.path, files: [file])
        }

        let folder = try context.pathPolicy.requireReadableFolder(rawPath)
        return DocxInput(displayKind: "Folder", displayPath: folder.path, files: try directDocxFiles(in: folder))
    }

    private func isMockConverter(_ converter: any DocConverter) -> Bool {
        converter.modeDescription.localizedCaseInsensitiveContains("mock")
    }

    private func directDocxFiles(in folder: URL) throws -> [URL] {
        let contents = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        return try contents
            .filter {
                let values = try $0.resourceValues(forKeys: [.isRegularFileKey])
                return values.isRegularFile == true
                    && $0.pathExtension.lowercased() == "docx"
                    && !$0.lastPathComponent.hasPrefix("~$")
            }
            .sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
    }

    private struct DocxInput {
        let displayKind: String
        let displayPath: String
        let files: [URL]
    }

    private func verifyPDFs(_ pdfs: [URL]) throws {
        for pdf in pdfs {
            guard FileManager.default.fileExists(atPath: pdf.path) else {
                throw AgentError.verificationFailed("Missing PDF: \(pdf.path)")
            }

            let attributes = try FileManager.default.attributesOfItem(atPath: pdf.path)
            let size = attributes[.size] as? NSNumber
            guard size?.intValue ?? 0 > 0 else {
                throw AgentError.verificationFailed("PDF is empty: \(pdf.path)")
            }

            let handle = try FileHandle(forReadingFrom: pdf)
            defer { try? handle.close() }
            let data = handle.readDataToEndOfFile()
            let header = String(data: data.prefix(4), encoding: .utf8)
            guard header == "%PDF" else {
                throw AgentError.verificationFailed("PDF header check failed: \(pdf.path)")
            }
            let text = String(data: data, encoding: .isoLatin1) ?? ""
            guard text.contains("startxref"), text.contains("%%EOF") else {
                throw AgentError.verificationFailed("PDF structure check failed: \(pdf.path)")
            }
        }
    }
}
