//
//  StatusCommand.swift
//  RockshotCLICore
//

import ArgumentParser
import RockshotCLIProtocol

struct StatusCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "status",
    abstract: "Show whether Rockshot can capture for this app."
  )

  @OptionGroup var global: GlobalOptions

  func run() async throws {
    try await CommandRunner.run(global) { client, renderer in
      let status = try client.call(.systemStatus, as: CLIStatus.self)
      try StandardStreams.write(renderer.render(status))
    }
  }
}
