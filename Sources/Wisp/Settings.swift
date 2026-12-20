import ServiceManagement
import SwiftUI

struct Settings: View {
  @ObservedObject var app: App
  @AppStorage("f6") var f6 = false
  @AppStorage("rightShift") var rightShift = true
  @AppStorage("hotkey") var shortcut = 0
  @AppStorage("device") var input = ""
  @AppStorage("timeout") var timeout = 180.0
  @AppStorage("silence") var silence = 320.0
  @AppStorage("speed") var speed = 440.0
  @AppStorage("scroll") var scroll = 300.0
  @AppStorage("ramp") var ramp = 0.36
  @AppStorage("snap") var snap = false
  @AppStorage("localPlanner") var planner = "auto"
  @AppStorage("monitor") var monitor = false
  @AppStorage("visual") var visual = false
  @AppStorage("venus") var venus = false
  @AppStorage("adaptive") var adaptive = true
  @AppStorage("french") var french = false
  @AppStorage("threshold") var threshold = 0.0015
  @AppStorage("gpuSpeech") var gpuSpeech = SecondPass.installed
  @AppStorage("tdt") var tdt = true
  @AppStorage("transcript") var transcript = true
  let pages = ["Start", "Voice", "Control", "Shortcuts", "Models"]
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 13) {
        Image(systemName: "waveform.and.mic").font(.system(size: 25, weight: .medium))
          .foregroundStyle(.white).frame(width: 48, height: 48).background(
            LinearGradient(
              colors: [.teal, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 13))
        VStack(alignment: .leading, spacing: 4) {
          Text("WhisperMouse").font(.title2.weight(.semibold))
          Text(app.ready ? "On-device voice control" : app.model).font(.callout).foregroundStyle(
            .secondary
          ).lineLimit(1)
        }
        Spacer()
        Button(app.live ? "Pause" : "Start conversation") { app.toggleSession() }.buttonStyle(
          .borderedProminent
        ).disabled(!app.ready)
      }.padding(.horizontal, 24).padding(.vertical, 17)
      Picker("Page", selection: $app.tab) {
        ForEach(pages.indices, id: \.self) { Text(pages[$0]).tag($0) }
      }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 22)
      Form {
        switch app.tab {
        case 0: start
        case 1: voice
        case 2: control
        case 3: shortcuts
        default: models
        }
      }.formStyle(.grouped)
      Divider()
      HStack {
        Circle().fill(app.live ? Color.green : Color.secondary).frame(width: 7, height: 7)
        Text(app.live ? "Microphone on" : "Microphone off")
        if monitor { Text(app.timing).foregroundStyle(.secondary) }
        Spacer()
        Text("Emergency stop").foregroundStyle(.secondary)
        Text("⌃⌥Esc").fontWeight(.semibold)
      }.padding(.horizontal, 23).frame(height: 40)
    }.frame(width: 580, height: 558)
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in app.diagnose() }
  }
  func permission(
    _ title: String, _ symbol: String, _ enabled: Bool, _ action: @escaping () -> Void
  ) -> some View {
    HStack {
      Label(title, systemImage: symbol)
      Spacer()
      if enabled {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        Text("Allowed").foregroundStyle(.secondary)
      } else {
        Button("Set up", action: action)
      }
    }
  }
  @ViewBuilder var start: some View {
    Section {
      permission("Microphone", "mic", app.microphone) { app.requestMic() }
      permission("Accessibility", "cursorarrow.click.2", app.permission) {
        app.privacy("Accessibility")
      }
      permission("Screen Recording  ·  optional", "viewfinder", app.screen) {
        app.privacy("ScreenCapture")
      }
    } header: {
      HStack {
        Text("Permissions")
        Spacer()
        Button("Check again") { app.diagnose() }.buttonStyle(.link)
      }
    }
    Section {
      Text(
        "Hold \(Hotkeys.choices[shortcut]). Wait for “Listening”, speak, then release. For hands-free control, \(rightShift ? "tap Right Shift" : "press ⌃⌥C") and say “pause listening” to finish."
      ).fixedSize(horizontal: false, vertical: true)
      Toggle("Practice without controlling other apps", isOn: $app.practice)
        .onChange(of: app.practice) { _, _ in
          app.resetPractice(drill: false)
        }
      if app.practice {
        let step = app.practiceStep
        let exercises = app.exercises
        HStack {
          Text(
            step >= exercises.count
              ? "Done!  \(step) matched  ·  \(app.missed) retries"
              : "\(step+1) of \(exercises.count)   •   Say “\(exercises[step])”"
          ).fontWeight(.medium)
          Spacer()
          Button(app.drill ? "Restart drill" : "Short command drill") {
            app.resetPractice(drill: true)
          }
        }
        if !app.coaching.isEmpty { Text(app.coaching).foregroundStyle(.secondary) }
        if transcript {
          HStack {
            Text(
              app.lastFinal.isEmpty
                ? (app.heard.isEmpty ? "Waiting for speech…" : app.heard) : app.lastFinal
            ).lineLimit(1)
            Spacer()
            if !app.lastFinal.isEmpty {
              Button("Correct…") {
                app.phrase = Parser.clean(app.lastFinal)
                app.command =
                  step < exercises.count && !app.coaching.hasPrefix("Matched")
                  ? exercises[step] : ""
                app.halt()
                app.tab = 3
              }
            }
          }
        }
        if !app.micStatus.isEmpty { Text(app.micStatus).foregroundStyle(.secondary) }
        if !app.recognizerTiming.isEmpty { Text(app.recognizerTiming).font(.caption) }
      } else {
        Text(
          "Try “Open Safari”, “Show numbers” or “Move left”. For a precise click, say “Show grid”, then “Six”, “Two”, and “Click”."
        ).foregroundStyle(.secondary)
      }
    } header: {
      Text("First commands")
    }
    Section("Recognition test") {
      Button("Open 50-command test…") { app.openPracticeTest() }.disabled(app.busy)
      Text(
        "Score one attempt per prompt. Save a private report of recognized words and timings. No audio is saved."
      ).foregroundStyle(.secondary)
    }
    Section("Local planner") {
      Picker("When a command is unclear", selection: $planner) {
        Text("Automatic").tag("auto")
        Text("Apple").tag("apple")
        Text("Qwen3 · MLX").tag("mlx")
        Text("Off").tag("off")
      }
      Text("Review suggestions and say “Confirm action” to proceed.").foregroundStyle(.secondary)
      Button("Test 50 browser tasks…") { app.openTaskBench() }
      Text("Compare local models on sample requests. This test never controls other apps.")
        .foregroundStyle(.secondary)
    }
    if !app.hotkeysReady {
      Text(
        !app.keys.registered(0)
          ? "Emergency shortcut unavailable. Listening is disabled."
          : !app.keys.registered(1)
            ? "Change your talk key under Voice."
            : "Conversation shortcut unavailable. Use Start conversation."
      ).foregroundStyle(.red)
    }
  }
  @ViewBuilder var voice: some View {
    Section("Listening") {
      Toggle("Tap Right Shift to start or pause listening", isOn: $rightShift)
        .onChange(of: rightShift) { _, value in app.keys.rightShiftEnabled = value }
      if rightShift { Text(app.keys.rightShiftStatus).font(.caption).foregroundStyle(.secondary) }
      Toggle("Also use F6 as a listening toggle", isOn: $f6)
        .onChange(of: f6) { _, value in
          app.keys.f6Enabled = value
          app.register()
        }
      if f6 && !app.keys.registered(3) {
        Text("F6 is in use. Try Right Shift or ⌃⌥C.").foregroundStyle(.orange)
      }
      Picker("Hold to talk", selection: $shortcut) {
        ForEach(Hotkeys.choices.indices, id: \.self) { Text(Hotkeys.choices[$0]).tag($0) }
      }.onChange(of: shortcut) { _, _ in app.register() }
      Picker("Input", selection: $input) {
        Text("System default").tag("")
        ForEach(app.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
      }
      Picker("Input sensitivity", selection: $threshold) {
        Text("Distant voice").tag(0.00065)
        Text("Balanced").tag(0.0015)
        Text("Noisy room").tag(0.005)
      }
      Toggle("Shorter pauses for brief commands", isOn: $adaptive)
      Toggle("Recognize basic French commands", isOn: $french).disabled(!tdt)
      Slider(value: $silence, in: 200...1000, step: 20) {
        Text("End pause  \(Int(silence)) ms").frame(width: 160, alignment: .leading)
      }
      Slider(value: $timeout, in: 30...900, step: 30) {
        Text("Idle timeout  \(Int(timeout)) s").frame(width: 160, alignment: .leading)
      }
    }.disabled(app.live)
    Section("Feedback") {
      Toggle("Show live transcript", isOn: $transcript)
      Toggle("Show dispatch time in menu", isOn: $monitor)
      if !app.micStatus.isEmpty { Text(app.micStatus).foregroundStyle(.secondary) }
      Text(
        "For room audio, use a headset or close microphone. Conversation mode can hear people and speakers nearby."
      ).foregroundStyle(.secondary)
    }
  }
  @ViewBuilder var control: some View {
    Section("Movement") {
      Slider(value: $speed, in: 80...1300, step: 20) {
        Text("Pointer  \(Int(speed)) pt/s").frame(width: 160, alignment: .leading)
      }
      Slider(value: $scroll, in: 60...1200, step: 20) {
        Text("Scroll  \(Int(scroll)) px/s").frame(width: 160, alignment: .leading)
      }
      Slider(value: $ramp, in: 0.05...1, step: 0.05) {
        Text("Acceleration  \(Int(ramp*1000)) ms").frame(width: 160, alignment: .leading)
      }
      Toggle("Assist landing within 10 points", isOn: $snap)
    }
    Section("General") {
      Toggle(
        "Launch at login",
        isOn: Binding(
          get: { app.launchAtLogin },
          set: { enabled in
            do {
              if enabled {
                try SMAppService.mainApp.register()
              } else {
                try SMAppService.mainApp.unregister()
              }
              app.launchAtLogin = SMAppService.mainApp.status == .enabled
            } catch { app.settingsError = error.localizedDescription }
          }))
      if !app.settingsError.isEmpty { Text(app.settingsError).foregroundStyle(.red) }
      Text(
        "Physical input takes over. Say “confirm action” only after checking the highlighted control."
      ).foregroundStyle(.secondary)
    }
  }
  @ViewBuilder var shortcuts: some View {
    Section("Personal vocabulary and corrections") {
      TextField("When I say", text: $app.phrase, prompt: Text("reading mode"))
      TextField("Do this", text: $app.command, prompt: Text("full screen and scroll down"))
      HStack {
        let plan = Parser.aliasPlan(Parser.clean(app.command))
        Text(plan.isEmpty ? "Use a supported command" : "\(plan.count) validated action(s)")
          .foregroundStyle(.secondary)
        Spacer()
        Button("Save") {
          app.add(app.phrase, app.command)
          app.phrase = ""
          app.command = ""
        }.disabled(
          plan.isEmpty || Parser.clean(app.phrase).isEmpty || Parser.clean(app.phrase).count > 60
            || Parser.interrupt(Parser.clean(app.phrase)) != nil
            || Parser.clean(app.phrase) == "confirm action")
      }
    }
    Section("Spelling in searches and dictated text") {
      TextField("Recognized words", text: $app.pronounced, prompt: Text("whisper mouse"))
      TextField("Write as", text: $app.written, prompt: Text("WhisperMouse"))
      Button("Save spelling") {
        app.spell(app.pronounced, as: app.written)
        app.pronounced = ""
        app.written = ""
      }.disabled(!Parser.validSpelling(app.pronounced) || !Parser.validSpelling(app.written))
      ForEach(app.spellings.keys.sorted(), id: \.self) { key in
        HStack {
          Text(key)
          Spacer()
          Text(app.spellings[key] ?? "").foregroundStyle(.secondary)
          Button("Remove") { app.spell(key, as: nil) }
        }
      }
    }
    Section("Saved phrases") {
      if app.aliases.isEmpty { Text("No saved phrases").foregroundStyle(.secondary) }
      ForEach(app.aliases.keys.sorted(), id: \.self) { key in
        HStack {
          Text(key)
          Spacer()
          Text(app.aliases[key] ?? "").foregroundStyle(.secondary)
          Button("Remove") { app.remove(key) }
        }
      }
    }
  }
  @ViewBuilder var models: some View {
    Section("Local speech") {
      Label("Parakeet Realtime EOU 120M  ·  English", systemImage: "waveform")
      Toggle("Use TDT v3 for final commands", isOn: $tdt).disabled(app.busy || app.live).onChange(
        of: tdt
      ) { _, _ in app.load() }
      Toggle("Recheck unclear speech on the GPU", isOn: $gpuSpeech)
        .disabled(!SecondPass.installed || app.busy || app.live || !tdt)
        .onChange(of: gpuSpeech) { _, _ in app.prepareRepair() }
      Text(
        SecondPass.installed ? app.gpuState : "Optional Qwen3-ASR · install with scripts/speech.sh"
      ).font(.caption).foregroundStyle(.secondary)
      if app.busy { ProgressView(value: app.progress) }
      Text(app.model).foregroundStyle(.secondary)
      HStack {
        Button("Download & verify") { app.load(download: true) }
        Button(app.ready ? "Unload" : "Load") { if app.ready { app.unload() } else { app.load() } }
      }.disabled(app.busy || app.live)
    }
    Section("Visual assistance") {
      Toggle("Try Apple Vision after accessibility search", isOn: $visual)
      Toggle("Try UI-Venus 2B for unlabeled controls", isOn: $venus).disabled(
        !visual || !Grounder.installed)
      Text(
        Grounder.installed
          ? "UI-Venus is installed. It loads only on demand."
          : "Run scripts/vision.sh to install the optional vision model."
      ).foregroundStyle(.secondary)
      Text("Visual results require confirmation. Screenshots stay in memory.").foregroundStyle(
        .secondary)
    }
  }
}
