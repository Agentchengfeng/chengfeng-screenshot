//
//  AnnotateAgentCLIAdapter.swift
//  Rockshot
//
//  What differs between agent CLIs: how to start one headless with only
//  Rockshot's MCP server (no shell, file or web tools), and how to read its
//  event stream. Verified against Claude Code 2.1, Codex CLI 0.169, OpenCode 2.1.
//

import Foundation

/// How the agent starts `rockshot mcp`.
nonisolated struct AnnotateAgentMCPLaunch: Equatable {
  /// Absolute path of the embedded helper (`Rockshot.app/Contents/Helpers/rockshot`).
  let helperPath: String
  let token: String
  /// `ROCKSHOT_SOCKET` when the app runs with an override (tests, long home paths).
  var socketOverride: String?

  static let serverName = "rockshot"

  var environment: [String: String] {
    var environment = ["ROCKSHOT_AGENT_SESSION": token]
    if let socketOverride { environment["ROCKSHOT_SOCKET"] = socketOverride }
    return environment
  }

  var arguments: [String] { ["mcp"] }
}

nonisolated struct AnnotateAgentCLIInvocation: Equatable {
  var arguments: [String]
  /// Added to the process environment.
  var environment: [String: String] = [:]
  /// Written into the working directory before launch (file name → contents), removed after.
  var files: [String: String] = [:]
  /// Sent on stdin instead of argv: no `E2BIG` for big scenes, and the screenshot's
  /// text stays out of `ps`. `nil` = /dev/null.
  var stdin: String?
}

nonisolated struct AnnotateAgentCLIRunInput: Equatable {
  /// Full prompt text (instructions are in `systemPrompt` where the CLI supports one).
  let prompt: String
  let systemPrompt: String
  let resumeSessionID: String?
  let model: String?
  /// Reasoning effort ("low", "high"…); `nil` = the CLI's default.
  var effort: String? = nil
  let mcp: AnnotateAgentMCPLaunch
  /// The CLI's private working directory. Stable per CLI, because Claude Code keys
  /// saved conversations by working directory and `--resume` must find them.
  let directory: String
  /// Unique per run, for file names in the shared working directory.
  var runID: String = "run"
  /// Screenshot JPEG to attach, for CLIs that take image files.
  let imagePath: String?
}

nonisolated enum AnnotateAgentCLIEvent: Equatable {
  case session(String)
  /// Assistant text; the last one is the reply.
  case message(String)
  case failure(String)
}

nonisolated enum AnnotateAgentCLIAdapter {
  static func mcpConfigFileName(_ runID: String) -> String { "rockshot-mcp-\(runID).json" }
  /// Not `opencode.json`: OpenCode would also load that from the working directory.
  static func openCodeConfigFileName(_ runID: String) -> String { "rockshot-opencode-\(runID).json" }

  static func invocation(for kind: AnnotateAgentCLIKind, _ input: AnnotateAgentCLIRunInput) -> AnnotateAgentCLIInvocation {
    switch kind {
    case .claudeCode: claudeCode(input)
    case .codex: codex(input)
    case .antigravity: antigravity(input)
    case .gemini: geminiLike(input, configFolder: ".gemini")
    case .qwen: geminiLike(input, configFolder: ".qwen")
    case .kimi: kimi(input)
    case .openCode: openCode(input)
    }
  }

  // MARK: Claude Code

  private static func claudeCode(_ input: AnnotateAgentCLIRunInput) -> AnnotateAgentCLIInvocation {
    let server: [String: Any] = [
      "type": "stdio",
      "command": input.mcp.helperPath,
      "args": input.mcp.arguments,
      "env": input.mcp.environment,
    ]
    let config = json(["mcpServers": [AnnotateAgentMCPLaunch.serverName: server]])
    let configName = mcpConfigFileName(input.runID)
    let configPath = (input.directory as NSString).appendingPathComponent(configName)
    var arguments = [
      "-p",
      "--output-format", "stream-json",
      "--verbose",
      "--mcp-config", configPath,
      "--strict-mcp-config",
      // No built-in tools (Bash, Read, Edit, WebFetch…): only Rockshot's.
      "--tools", "",
      "--allowedTools", "mcp__\(AnnotateAgentMCPLaunch.serverName)",
      "--permission-mode", "dontAsk",
      "--append-system-prompt", input.systemPrompt,
    ]
    if let resume = input.resumeSessionID { arguments += ["--resume", resume] }
    if let model = input.model { arguments += ["--model", model] }
    if let effort = input.effort { arguments += ["--effort", effort] }
    // `-p` with no prompt argument reads it from stdin.
    return AnnotateAgentCLIInvocation(arguments: arguments, files: [configName: config], stdin: input.prompt)
  }

  // MARK: Codex

  private static func codex(_ input: AnnotateAgentCLIRunInput) -> AnnotateAgentCLIInvocation {
    let name = AnnotateAgentMCPLaunch.serverName
    let env = input.mcp.environment
      .sorted { $0.key < $1.key }
      .map { "\($0.key)=\(toml($0.value))" }
      .joined(separator: ", ")
    let overrides = [
      "mcp_servers.\(name).command=\(toml(input.mcp.helperPath))",
      "mcp_servers.\(name).args=[\(input.mcp.arguments.map(toml).joined(separator: ", "))]",
      "mcp_servers.\(name).env={\(env)}",
      "mcp_servers.\(name).default_tools_approval_mode=\"approve\"",
      "sandbox_mode=\"read-only\"",
      "approval_policy=\"never\"",
    ]
    var arguments = ["exec"]
    if let resume = input.resumeSessionID { arguments += ["resume"] }
    arguments += ["--json", "--skip-git-repo-check"]
    for override in overrides { arguments += ["-c", override] }
    if let model = input.model { arguments += ["--model", model] }
    if let effort = input.effort { arguments += ["-c", "model_reasoning_effort=\(toml(effort))"] }
    if let image = input.imagePath { arguments += ["--image", image] }
    if let resume = input.resumeSessionID { arguments += [resume] }
    // `-` = prompt from stdin. Instructions lead the first message; a resumed thread has them.
    arguments += ["-"]
    return AnnotateAgentCLIInvocation(arguments: arguments, stdin: firstMessage(input))
  }

  // MARK: OpenCode

  private static func openCode(_ input: AnnotateAgentCLIRunInput) -> AnnotateAgentCLIInvocation {
    let server: [String: Any] = [
      "type": "local",
      "command": [input.mcp.helperPath] + input.mcp.arguments,
      "environment": input.mcp.environment,
    ]
    let config = json([
      "$schema": "https://opencode.ai/config.json",
      "mcp": ["servers": [AnnotateAgentMCPLaunch.serverName: server]],
      // Everything built in that reaches files, the shell or the web.
      "permission": Dictionary(uniqueKeysWithValues: openCodeDeniedTools.map { ($0, "deny") }),
    ])
    let configName = openCodeConfigFileName(input.runID)
    let configPath = (input.directory as NSString).appendingPathComponent(configName)
    // --standalone: a private server that reads OPENCODE_CONFIG; the shared background
    // service would ignore it. OpenCode has no system prompt flag, so instructions lead the message.
    var arguments = ["run", "--standalone", "--format", "json"]
    if let resume = input.resumeSessionID { arguments += ["--session", resume] }
    // Effort is the model's variant (`provider/model#high`); it needs an explicit model.
    if var model = input.model {
      if let effort = input.effort, !model.contains("#") { model += "#\(effort)" }
      arguments += ["--model", model]
    }
    if let image = input.imagePath { arguments += ["--file", image] }
    arguments += ["--", firstMessage(input)]
    return AnnotateAgentCLIInvocation(
      arguments: arguments,
      environment: ["OPENCODE_CONFIG": configPath],
      files: [configName: config]
    )
  }

  // MARK: Antigravity / Gemini / Qwen / Kimi

  private static func antigravity(_ input: AnnotateAgentCLIRunInput) -> AnnotateAgentCLIInvocation {
    let server: [String: Any] = [
      "command": input.mcp.helperPath,
      "args": input.mcp.arguments,
      "env": input.mcp.environment,
    ]
    let settings = json(["mcpServers": [AnnotateAgentMCPLaunch.serverName: server]])
    var arguments = [
      "-p", firstMessage(input),
      "--output-format", "json",
      "--disable-slash-commands",
      "--mode", "plan",
      "--settings", settings,
    ]
    if let resume = input.resumeSessionID { arguments += ["--resume", resume] }
    if let model = input.model { arguments += ["--model", model] }
    if let effort = input.effort { arguments += ["--effort", effort] }
    return AnnotateAgentCLIInvocation(
      arguments: arguments,
      environment: ["AGY_CLI_DISABLE_AUTO_UPDATE": "1"]
    )
  }

  private static func geminiLike(_ input: AnnotateAgentCLIRunInput, configFolder: String) -> AnnotateAgentCLIInvocation {
    let server: [String: Any] = [
      "command": input.mcp.helperPath,
      "args": input.mcp.arguments,
      "env": input.mcp.environment,
    ]
    let settings = json(["mcpServers": [AnnotateAgentMCPLaunch.serverName: server]])
    let relPath = "\(configFolder)/settings.json"
    var arguments = [
      "-p", firstMessage(input),
      "--approval-mode", "plan",
      "--allowed-mcp-server-names", AnnotateAgentMCPLaunch.serverName,
      "--output-format", "json",
    ]
    if let model = input.model { arguments += ["-m", model] }
    return AnnotateAgentCLIInvocation(arguments: arguments, files: [relPath: settings])
  }

  private static func kimi(_ input: AnnotateAgentCLIRunInput) -> AnnotateAgentCLIInvocation {
    var arguments = [
      "--plan",
      "--output-format", "text",
      "-p", firstMessage(input),
    ]
    if let resume = input.resumeSessionID { arguments += ["--session", resume] }
    if let model = input.model { arguments += ["-m", model] }
    return AnnotateAgentCLIInvocation(arguments: arguments)
  }

  // MARK: Text only

  /// A one-shot text task (translation): no MCP server, no built-in tools, no image.
  /// The prompt carries its own instructions, so every CLI gets the same text.
  static func textInvocation(
    for kind: AnnotateAgentCLIKind,
    prompt: String,
    model: String?,
    effort: String?,
    directory: String,
    runID: String
  ) -> AnnotateAgentCLIInvocation {
    switch kind {
    case .claudeCode:
      // --strict-mcp-config with no --mcp-config = no MCP servers at all.
      var arguments = [
        "-p",
        "--output-format", "stream-json",
        "--verbose",
        "--strict-mcp-config",
        "--tools", "",
        "--permission-mode", "dontAsk",
      ]
      if let model { arguments += ["--model", model] }
      if let effort { arguments += ["--effort", effort] }
      return AnnotateAgentCLIInvocation(arguments: arguments, stdin: prompt)
    case .codex:
      var arguments = [
        "exec", "--json", "--skip-git-repo-check",
        "-c", "sandbox_mode=\"read-only\"",
        "-c", "approval_policy=\"never\"",
      ]
      if let model { arguments += ["--model", model] }
      if let effort { arguments += ["-c", "model_reasoning_effort=\(toml(effort))"] }
      arguments += ["-"]
      return AnnotateAgentCLIInvocation(arguments: arguments, stdin: prompt)
    case .openCode:
      let config = json([
        "$schema": "https://opencode.ai/config.json",
        "permission": Dictionary(uniqueKeysWithValues: openCodeDeniedTools.map { ($0, "deny") }),
      ])
      let configName = openCodeConfigFileName(runID)
      let configPath = (directory as NSString).appendingPathComponent(configName)
      var arguments = ["run", "--standalone", "--format", "json"]
      if var model {
        if let effort, !model.contains("#") { model += "#\(effort)" }
        arguments += ["--model", model]
      }
      arguments += ["--", prompt]
      return AnnotateAgentCLIInvocation(
        arguments: arguments,
        environment: ["OPENCODE_CONFIG": configPath],
        files: [configName: config]
      )
    case .antigravity:
      let agentDef = """
      ---
      name: rockshot-text
      description: Answers in text only
      mainAgent: true
      subagent: false
      tools: []
      inheritMcp: false
      inheritCustomizations: false
      excludeDefaultComponents: true
      ---
      Answer in text only. You have no tools.
      """
      var arguments = [
        "-p", prompt,
        "--output-format", "json",
        "--disable-slash-commands",
        "--mode", "plan",
        "--agent", "rockshot-text",
      ]
      if let model { arguments += ["--model", model] }
      if let effort { arguments += ["--effort", effort] }
      return AnnotateAgentCLIInvocation(
        arguments: arguments,
        environment: ["AGY_CLI_DISABLE_AUTO_UPDATE": "1"],
        files: [".agents/agents/rockshot-text/agent.md": agentDef]
      )
    case .gemini, .qwen:
      var arguments = [
        "-p", prompt,
        "--approval-mode", "plan",
        "--output-format", "json",
      ]
      if let model { arguments += ["-m", model] }
      return AnnotateAgentCLIInvocation(arguments: arguments)
    case .kimi:
      var arguments = [
        "--plan",
        "--output-format", "text",
        "-p", prompt,
      ]
      if let model { arguments += ["-m", model] }
      return AnnotateAgentCLIInvocation(arguments: arguments)
    }
  }

  static let openCodeDeniedTools = ["bash", "edit", "webfetch", "websearch", "read", "grep", "glob", "list", "task", "codesearch"]

  private static func firstMessage(_ input: AnnotateAgentCLIRunInput) -> String {
    input.resumeSessionID == nil ? input.systemPrompt + "\n\n" + input.prompt : input.prompt
  }

  // MARK: Events

  /// Events in one stdout line. Lines that are not JSON (banners, warnings) yield nothing.
  static func events(in line: String, kind: AnnotateAgentCLIKind) -> [AnnotateAgentCLIEvent] {
    if kind == .kimi {
      let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? [] : [.message(trimmed)]
    }
    guard let data = line.data(using: .utf8),
          let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return [] }
    switch kind {
    case .claudeCode:
      guard let type = object["type"] as? String else { return [] }
      return claudeEvents(object, type: type)
    case .codex:
      guard let type = object["type"] as? String else { return [] }
      return codexEvents(object, type: type)
    case .openCode:
      guard let type = object["type"] as? String else { return [] }
      return openCodeEvents(object, type: type)
    case .antigravity, .gemini, .qwen:
      return singleJSONObjectEvents(object)
    case .kimi:
      return []
    }
  }

  /// Parses full stdout when a CLI pretty-prints a multi-line JSON response (`gemini`/`qwen`/`agy`) or plain text (`kimi`).
  static func events(inFullOutput fullOutput: String, kind: AnnotateAgentCLIKind) -> [AnnotateAgentCLIEvent] {
    let trimmed = fullOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }
    if kind == .kimi {
      return [.message(trimmed)]
    }
    if let start = trimmed.firstIndex(of: "{"),
       let end = trimmed.lastIndex(of: "}"),
       end >= start,
       let data = String(trimmed[start ... end]).data(using: .utf8),
       let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
      let parsed = singleJSONObjectEvents(object)
      if !parsed.isEmpty { return parsed }
    }
    if kind == .antigravity || kind == .gemini || kind == .qwen {
      return [.message(trimmed)]
    }
    return []
  }

  private static func singleJSONObjectEvents(_ object: [String: Any]) -> [AnnotateAgentCLIEvent] {
    var events: [AnnotateAgentCLIEvent] = []
    if let sid = (object["session_id"] as? String) ?? (object["conversation_id"] as? String) ?? (object["sessionId"] as? String),
       !sid.isEmpty {
      events.append(.session(sid))
    }
    let status = (object["status"] as? String)?.uppercased()
    if status == "ERROR" || status == "FAILED" {
      let errText = (object["error"] as? String)
        ?? ((object["error"] as? [String: Any])?["message"] as? String)
        ?? "CLI reported an error"
      events.append(.failure(errText))
      return events
    }
    if let errObj = object["error"] {
      if let errStr = errObj as? String, !errStr.isEmpty {
        events.append(.failure(errStr))
        return events
      }
      if let errDict = errObj as? [String: Any], let msg = errDict["message"] as? String, !msg.isEmpty {
        events.append(.failure(msg))
        return events
      }
    }
    for key in ["response", "result", "text", "output", "message"] {
      if let text = object[key] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        events.append(.message(text))
        return events
      }
    }
    return events
  }

  private static func claudeEvents(_ object: [String: Any], type: String) -> [AnnotateAgentCLIEvent] {
    var events: [AnnotateAgentCLIEvent] = []
    if let session = object["session_id"] as? String, !session.isEmpty, type == "system" || type == "result" {
      events.append(.session(session))
    }
    switch type {
    case "assistant":
      let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
      let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
      if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { events.append(.message(text)) }
    case "result":
      let result = object["result"] as? String
      let isError = object["is_error"] as? Bool ?? false
      let subtype = object["subtype"] as? String ?? ""
      if isError || subtype.hasPrefix("error") {
        let detail = result?.isEmpty == false ? result! : (object["errors"] as? [String])?.first ?? subtype
        events.append(.failure(detail))
      } else if let result, !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        events.append(.message(result))
      }
    default:
      break
    }
    return events
  }

  private static func codexEvents(_ object: [String: Any], type: String) -> [AnnotateAgentCLIEvent] {
    switch type {
    case "thread.started":
      return (object["thread_id"] as? String).map { [.session($0)] } ?? []
    case "item.completed":
      guard let item = object["item"] as? [String: Any] else { return [] }
      let itemType = item["type"] as? String ?? item["item_type"] as? String
      guard itemType == "agent_message" || itemType == "assistant_message",
            let text = item["text"] as? String,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
      return [.message(text)]
    case "turn.failed":
      let message = (object["error"] as? [String: Any])?["message"] as? String
      return [.failure(message ?? "Codex could not finish")]
    case "error":
      return [.failure(object["message"] as? String ?? "Codex reported an error")]
    default:
      return []
    }
  }

  private static func openCodeEvents(_ object: [String: Any], type: String) -> [AnnotateAgentCLIEvent] {
    var events: [AnnotateAgentCLIEvent] = []
    if let session = object["sessionID"] as? String, !session.isEmpty {
      events.append(.session(session))
    }
    switch type {
    case "text":
      if let text = (object["part"] as? [String: Any])?["text"] as? String,
         !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        events.append(.message(text))
      }
    case "error":
      let error = object["error"] as? [String: Any]
      let data = error?["data"] as? [String: Any]
      let message = data?["message"] as? String ?? error?["message"] as? String ?? error?["name"] as? String
      events.append(.failure(message ?? "OpenCode reported an error"))
    default:
      break
    }
    return events
  }

  // MARK: Helpers

  private static func json(_ object: [String: Any]) -> String {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
    return String(decoding: data, as: UTF8.self)
  }

  /// A TOML basic string.
  static func toml(_ value: String) -> String {
    var escaped = ""
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\\": escaped += "\\\\"
      case "\"": escaped += "\\\""
      case "\n": escaped += "\\n"
      case "\r": escaped += "\\r"
      case "\t": escaped += "\\t"
      default:
        if scalar.value < 0x20 || scalar.value == 0x7F {
          escaped += String(format: "\\u%04X", scalar.value)
        } else {
          escaped.unicodeScalars.append(scalar)
        }
      }
    }
    return "\"\(escaped)\""
  }
}
