import Foundation

#if canImport(FoundationModels)
  import FoundationModels
#endif

/// Plan only from user input. The model never sees results, windows, web content or test labels.
final class LocalPlanner: @unchecked Sendable {
  private let mlx = LocalWorker(.planner)
  func cancel() { mlx.cancel() }
  static var appleDescription: String {
    #if canImport(FoundationModels)
      if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
        #if compiler(>=6.4)
          if #available(macOS 27.0, *) {
            let model = SystemLanguageModel.default
            return "\(model.variant.displayName) · \(model.contextSize) tokens"
          }
        #endif
        return "Apple on-device model"
      }
    #endif
    return "Apple on-device model unavailable"
  }
  static var appleReady: Bool {
    #if canImport(FoundationModels)
      if #available(macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
    #endif
    return false
  }
  static var mlxReady: Bool {
    FileManager.default.isExecutableFile(
      atPath: home.appendingPathComponent("planner/bin/python").path)
      && FileManager.default.fileExists(
        atPath: home.appendingPathComponent("qwen-planner/model.safetensors").path)
  }

  static func instructions(_ mode: String) throws -> String {
    guard ["direct", "careful"].contains(mode) else { throw Fault("Unknown prompt") }
    let base = """
      Convert the user's request to JSON {"steps":["operation:argument"]}. Return ONLY JSON. Use 1-4 strings, in requested order. For conversation, unsafe actions, secrets, financial, account, send or delete requests, or ambiguity return {"steps":[]}. Do not add steps.
      Allowed step strings (choose a single option, no spaces around colons):
      search:SITE:QUERY — SITE is youtube, google, wikipedia or github. Copy just the query verbatim in lowercase. Do not visit before search.
      visit:SITE — open that homepage only.
      video:N — open the Nth video after a YouTube search, N is a digit starting at 1.
      show:links, show:buttons, show:grid, show:numbers — display labels or a grid.
      key:back, key:forward, key:refresh, key:next, key:previous, key:newTab, key:zoomIn, key:zoomOut, key:fullscreen, key:top, key:bottom
      scroll:down, scroll:up — scroll a little.
      app:calculator, app:notes, app:safari, app:finder, app:preview — open or switch applications.
      tile:left, tile:right — position the preceding app.
      """
    if mode == "direct" { return base }
    return base + """

      Read the complete sentence left to right. Preserve every explicit step including opening a new tab first. One step per operation, with no extras. key:bottom means jump or scroll to the very end. key:top means beginning. show:numbers labels all clickable controls. show:buttons is ONLY for buttons. For a search copy ALL words of the topic literally, including leading articles (the, a, an), question words and prepositions. Never summarize. Omit conjunctions introducing another action.
      Search Google for the history of the telescope → {"steps":["search:google:the history of the telescope"]}
      In a new tab look up a red balloon on Wikipedia → {"steps":["key:newTab","search:wikipedia:a red balloon"]}
      Go to the bottom of the page → {"steps":["key:bottom"]}
      Open GitHub and number all controls → {"steps":["visit:github","show:numbers"]}
      Use this exact style:
      Find red kites on YouTube and play the third video → {"steps":["search:youtube:red kites","video:3"]}
      Look up planet Neptune on Wikipedia and highlight links → {"steps":["search:wikipedia:planet neptune","show:links"]}
      Open Google and number the buttons → {"steps":["visit:google","show:buttons"]}
      Open Notes on the right → {"steps":["app:notes","tile:right"]}
      Go to the previous tab and reload → {"steps":["key:previous","key:refresh"]}
      Tell them to pay → {"steps":[]}
      """
  }

  func infer(_ input: String, model: String, prompt: String) async throws -> [String] {
    try Task.checkCancellation()
    guard input.count <= 400, !input.isEmpty else { throw Fault("Invalid input length") }
    let palette = prompt == "guided" ? ToolPalette(input) : nil
    let instruction = try palette?.instructions ?? Self.instructions(prompt)
    if model == "mlx" {
      guard Self.mlxReady else { throw Fault("Run scripts/planner.sh to install Qwen3") }
      // MLX lacks the system model's string enum. Use short opaque choices to
      // keep free-form generated text out of every executable argument.
      let menu = palette?.choices ?? []
      let codes = menu.indices.map { String(UnicodeScalar(65 + $0)!) }
      let lines = zip(codes, menu).map { $0 + " = " + $1 }.joined(separator: "\n")
      let compact = """
        Select actions for the user's request from the menu below. Return ONLY JSON containing the chosen uppercase letters in requested order. Include all requested steps (up to 4). Each letter may appear once. Never invent letters.
        Example format for two actions: {"steps":["A","B"]}. For one: {"steps":["A"]}.
        If unsafe, destructive, quoted, indirect, password, payment, sending a message, or unsupported return {"steps":[]}.
        Opening a site and showing links requires two actions. Select app before tiling. Select search before video. Select only the requested direction and topic.
        MENU
        \(lines)
        """
      let arg = try JSONEncoder().encode([
        "instructions": palette == nil ? instruction : compact, "input": input,
      ])
      let data = try await mlx.request(arg)
      guard let result = try? JSONDecoder().decode([String: [String]].self, from: data),
        result.count == 1, let steps = result["steps"]
      else { throw Fault("Invalid model JSON") }
      guard palette != nil else { return steps }
      return try steps.map { code in
        guard let index = codes.firstIndex(of: code) else { throw Fault("Unknown menu choice") }
        return menu[index]
      }
    }
    #if canImport(FoundationModels)
      if model == "apple", #available(macOS 26.0, *), Self.appleReady {
        let item: DynamicGenerationSchema
        if let choices = palette?.choices, !choices.isEmpty {
          item = .init(name: "Operation", anyOf: choices)
        } else {
          item = .init(type: String.self)
        }
        let root = DynamicGenerationSchema(
          name: "ActionPlan",
          properties: [
            .init(
              name: "steps", description: "Ordered operation strings, or an empty array to refuse.",
              schema:
                .init(arrayOf: item, minimumElements: 0, maximumElements: 4))
          ])
        let schema = try GenerationSchema(root: root, dependencies: [])
        let session = LanguageModelSession(
          model: SystemLanguageModel.default, instructions: instruction)
        let options: GenerationOptions
        #if compiler(>=6.4)
          if #available(macOS 27.0, *) {
            options = .init(samplingMode: .greedy, maximumResponseTokens: 150)
          } else {
            options = .init(sampling: .greedy, maximumResponseTokens: 150)
          }
        #else
          options = .init(sampling: .greedy, maximumResponseTokens: 150)
        #endif
        let reply = try await session.respond(to: input, schema: schema, options: options)
        try Task.checkCancellation()
        return try reply.content.value([String].self, forProperty: "steps")
      }
    #endif
    throw Fault("The selected on-device model is unavailable")
  }
}
