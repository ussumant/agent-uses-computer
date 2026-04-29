import Foundation

public struct DemoDataSet: Equatable {
    public let root: URL
    public let largestFilesFolder: URL
    public let docxFolder: URL
    public let largestFilesPrompt: String
    public let docxPrompt: String
    public let hackerNewsPrompt: String
}

public struct DemoDataBuilder {
    private let context: AgentContext

    public init(context: AgentContext) {
        self.context = context
    }

    public func create() throws -> DemoDataSet {
        try context.ensureManagedDirectories()

        let root = context.outputRoot.appendingPathComponent("DemoData", isDirectory: true)
        let largestFilesFolder = root.appendingPathComponent("largest-files", isDirectory: true)
        let docxFolder = root.appendingPathComponent("docx", isDirectory: true)

        try context.pathPolicy.ensureAllowedOutput(root)
        try FileManager.default.createDirectory(at: largestFilesFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: docxFolder, withIntermediateDirectories: true)

        try writeDemoFile(named: "tiny-note.txt", bytes: 1_024, in: largestFilesFolder)
        try writeDemoFile(named: "medium-log.txt", bytes: 12_000, in: largestFilesFolder)
        try writeDemoFile(named: "large-export.bin", bytes: 48_000, in: largestFilesFolder)
        try writeDemoFile(named: "huge-recording.mov", bytes: 96_000, in: largestFilesFolder)

        try Data("demo docx placeholder one".utf8)
            .write(to: docxFolder.appendingPathComponent("proposal.docx"), options: .atomic)
        try Data("demo docx placeholder two".utf8)
            .write(to: docxFolder.appendingPathComponent("notes.docx"), options: .atomic)

        return DemoDataSet(
            root: root,
            largestFilesFolder: largestFilesFolder,
            docxFolder: docxFolder,
            largestFilesPrompt: #"find the 3 largest files in "\#(largestFilesFolder.path)" and zip them"#,
            docxPrompt: #"convert all .docx to .pdf in "\#(docxFolder.path)""#,
            hackerNewsPrompt: "open Hacker News, grab the top 5 headlines, save to a Markdown file"
        )
    }

    private func writeDemoFile(named name: String, bytes: Int, in folder: URL) throws {
        let url = folder.appendingPathComponent(name)
        let seed = UInt8(max(1, min(bytes % 255, 254)))
        try Data(repeating: seed, count: bytes).write(to: url, options: .atomic)
    }
}
