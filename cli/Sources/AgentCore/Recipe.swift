import Foundation

public protocol Recipe {
    var name: String { get }
    var descriptor: RecipeDescriptor { get }

    func prepare(prompt: String, context: AgentContext) throws -> PreparedTask?

    func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL]
}
