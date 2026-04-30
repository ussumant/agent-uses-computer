import Foundation

public struct ActionDefinition: Equatable {
    public let id: String
    public let displayName: String
    public let summary: String
    public let requiredArguments: [String]
    public let writesManagedOutput: Bool

    public init(
        id: String,
        displayName: String,
        summary: String,
        requiredArguments: [String],
        writesManagedOutput: Bool
    ) {
        self.id = id
        self.displayName = displayName
        self.summary = summary
        self.requiredArguments = requiredArguments
        self.writesManagedOutput = writesManagedOutput
    }
}

public struct ActionRegistry: Equatable {
    public let definitions: [ActionDefinition]

    public init(definitions: [ActionDefinition] = ActionRegistry.fileWorkflowDefinitions) {
        self.definitions = definitions
    }

    public static let fileWorkflowDefinitions: [ActionDefinition] = [
        ActionDefinition(
            id: "listFiles",
            displayName: "List Files",
            summary: "List readable files from a user-selected folder.",
            requiredArguments: ["folderPath"],
            writesManagedOutput: false
        ),
        ActionDefinition(
            id: "filterFiles",
            displayName: "Filter Files",
            summary: "Filter the current file list by extension, size, or both.",
            requiredArguments: [],
            writesManagedOutput: false
        ),
        ActionDefinition(
            id: "sortFiles",
            displayName: "Sort Files",
            summary: "Sort the current file list by size, name, extension, or path.",
            requiredArguments: [],
            writesManagedOutput: false
        ),
        ActionDefinition(
            id: "selectFiles",
            displayName: "Select Files",
            summary: "Select all or the first N files from the current file list.",
            requiredArguments: [],
            writesManagedOutput: false
        ),
        ActionDefinition(
            id: "zipFiles",
            displayName: "Zip Files",
            summary: "Create a zip archive under the managed output folder.",
            requiredArguments: ["folderPath", "outputPath"],
            writesManagedOutput: true
        ),
        ActionDefinition(
            id: "convertDocxToPdf",
            displayName: "Convert DOCX to PDF",
            summary: "Convert DOCX files to PDF under the managed output folder.",
            requiredArguments: ["outputDirectory"],
            writesManagedOutput: true
        ),
        ActionDefinition(
            id: "writeMarkdownSummary",
            displayName: "Write Markdown Summary",
            summary: "Write a Markdown report under the managed output folder.",
            requiredArguments: ["outputPath"],
            writesManagedOutput: true
        ),
        ActionDefinition(
            id: "writeJSONSummary",
            displayName: "Write JSON Summary",
            summary: "Write a JSON report under the managed output folder.",
            requiredArguments: ["outputPath"],
            writesManagedOutput: true
        ),
        ActionDefinition(
            id: "revealPath",
            displayName: "Reveal Path",
            summary: "Ask macOS to reveal a managed output path.",
            requiredArguments: ["path"],
            writesManagedOutput: false
        )
    ]

    public var actionIDs: [String] {
        definitions.map(\.id)
    }

    public func definition(for id: String) -> ActionDefinition? {
        definitions.first { $0.id == id }
    }

    public func validate(plan: ExecutionPlan, context: AgentContext) throws {
        guard !plan.steps.isEmpty else {
            throw AgentError.invalidPrompt("The planner did not return any executable steps.")
        }

        for step in plan.steps {
            guard let definition = definition(for: step.actionID) else {
                throw AgentError.unsupportedPromptWithSuggestion(
                    "The planner returned unsupported action `\(step.actionID)`. M3 can only compose file workflow actions: \(actionIDs.joined(separator: ", "))."
                )
            }

            for required in definition.requiredArguments where step.arguments[required]?.isNull != false {
                throw AgentError.invalidPrompt("The planner omitted required argument `\(required)` for action `\(step.actionID)`.")
            }

            try validatePaths(in: step, context: context)
        }
    }

    private func validatePaths(in step: PlanStep, context: AgentContext) throws {
        if let folderPath = step.arguments.string("folderPath") {
            _ = try context.pathPolicy.requireReadableFolder(folderPath)
        }

        if let itemPath = step.arguments.string("path") {
            let item = context.pathPolicy.expandUserPath(itemPath)
            if step.actionID == "revealPath" {
                try context.pathPolicy.ensureAllowedOutput(item)
            } else {
                _ = try context.pathPolicy.requireReadableItem(itemPath)
            }
        }

        if let outputPath = step.arguments.string("outputPath") {
            try context.pathPolicy.ensureAllowedOutput(URL(fileURLWithPath: outputPath).standardizedFileURL)
        }

        if let outputDirectory = step.arguments.string("outputDirectory") {
            try context.pathPolicy.ensureAllowedOutput(URL(fileURLWithPath: outputDirectory, isDirectory: true).standardizedFileURL)
        }
    }
}
