import ArgumentParser

@main
struct Unaru: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "unaru",
        abstract: "Connect to Kite from the terminal.",
        subcommands: [Auth.self]
    )
}
