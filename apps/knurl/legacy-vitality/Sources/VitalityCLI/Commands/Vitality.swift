import ArgumentParser

public struct Vitality: AsyncParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "vitality",
        abstract: "Apple Health + WorkoutKit CLI for AI agents",
        version: "1.0.0",
        subcommands: [
            ReadCommand.self,
            WriteCommand.self,
            WorkoutCommand.self,
            StatsCommand.self,
            StatusCommand.self,
            AuthorizeCommand.self,
        ]
    )

    public init() {}
}
