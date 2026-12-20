import AVFoundation
import SwiftUI

struct PracticeView: View {
  @AppStorage("rightShift") var rightShift = true
  @ObservedObject var test: PracticeSession
  var run: PracticeRun { test.run }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        Image(systemName: "waveform.and.mic").font(.title).foregroundStyle(.white)
          .frame(width: 48, height: 48).background(
            .teal.gradient, in: RoundedRectangle(cornerRadius: 13))
        VStack(alignment: .leading, spacing: 3) {
          Text("Voice check").font(.title2.bold())
          Text("WhisperMouse  ·  50 commands  ·  Practice only").foregroundStyle(.secondary)
        }
        Spacer()
        if test.active {
          Button("Pause", action: { test.pause() }).keyboardShortcut(.cancelAction).controlSize(
            .large)
        } else if !run.complete {
          Button(test.consented ? "Resume test" : "Start & save results", action: test.start)
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(
              !test.ready || test.input.isEmpty || test.pendingPermission || !test.saveError.isEmpty
            )
        } else {
          Button("New test", action: test.reset).disabled(!test.saveError.isEmpty)
        }
      }
      HStack {
        Picker("Microphone", selection: $test.input) {
          ForEach(test.devices, id: \.uniqueID) { d in Text(d.localizedName).tag(d.uniqueID) }
        }.frame(maxWidth: 385).disabled(test.active || test.pendingPermission)
        Spacer()
        Text(test.gpuReady ? "Parakeet + Qwen" : "Parakeet").foregroundStyle(.secondary)
        Image(systemName: "lock.fill").foregroundStyle(.secondary)
        Text("On device").foregroundStyle(.secondary)
      }
      VStack(spacing: 8) {
        ProgressView(value: Double(run.rows.count), total: 50).tint(.teal)
        HStack {
          Text("\(run.rows.count) of 50 completed").fontWeight(.medium)
          Spacer()
          Text("\(run.matched) matched").foregroundStyle(.green)
          Text("·  \(run.rows.filter{!$0.matched && !$0.skipped}.count) missed")
          Text("·  \(run.rows.filter(\.skipped).count) skipped")
          Text("·  \(run.falseStartSummary)")
        }.monospacedDigit()
      }
      if test.review {
        results
      } else {
        prompt
      }
      HStack {
        Button("Undo last", action: test.undo).disabled(run.rows.isEmpty || test.pendingPermission)
        let lastID = run.rows.last?.id
        Button("That was noise") { test.rejectNoise(lastID: lastID) }
          .disabled(!run.canRejectNoise || test.pendingPermission)
          .help(
            "Remove the last answer from the report, count a false start and retry that prompt.")
        if !run.complete {
          Button("Mark missed", action: test.skip).disabled(!test.active || test.review)
        }
        Spacer()
        if !run.rows.isEmpty {
          Button(test.review ? "Back to prompts" : "Review results") {
            if test.active { test.pause() }
            test.review.toggle()
          }
        }
        if let file = test.report {
          Button("Show report") {
            if test.active { test.pause() }
            NSWorkspace.shared.activateFileViewerSelecting([file])
          }
        }
      }
      Divider()
      if test.saveError.isEmpty {
        Text(
          test.report == nil
            ? "Starting saves a local text report of prompts, transcripts, results and timing. No audio is saved. No desktop actions run."
            : "Saved on this Mac after each answer. \(rightShift ? "Tap Right Shift to pause or resume." : "Press Escape to pause.") No audio is saved."
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else {
        HStack {
          Text(test.saveError).lineLimit(2)
          Spacer()
          Button("Retry save", action: test.save)
        }
      }
    }.padding(28).frame(width: 780, height: 630)
  }

  var prompt: some View {
    VStack(spacing: 15) {
      HStack(spacing: 8) {
        Circle().fill(test.active ? Color.green : Color.secondary).frame(width: 9, height: 9)
        Text(test.status).font(.headline)
        if test.active {
          ProgressView(value: min(1, Double(test.level) * 13)).frame(width: 80).tint(.teal)
        }
      }
      Text(run.next ?? "Complete").font(.system(size: 44, weight: .semibold, design: .rounded))
        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, minHeight: 90)
      Text(
        test.partial.isEmpty
          ? "Say each phrase once. Wait for “Speak now” before the next one." : test.partial
      )
      .lineLimit(1).foregroundStyle(.secondary)
      Divider()
      if let row = run.rows.last {
        result(row)
      } else {
        Text("If a word never registers, choose Mark missed. Undo a false start with Undo last.")
          .foregroundStyle(.secondary).multilineTextAlignment(.center)
      }
    }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
  }

  var results: some View {
    VStack(alignment: .leading) {
      Text(run.summary).font(.headline).monospacedDigit()
      ScrollView {
        LazyVStack(spacing: 12) {
          ForEach(run.rows) { row in
            result(row)
            Divider()
          }
        }.padding(12)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  func result(_ row: PracticeTrial) -> some View {
    HStack(spacing: 10) {
      Image(systemName: row.matched ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
        .foregroundStyle(row.matched ? Color.green : .orange).font(.title3)
        .accessibilityLabel(row.matched ? "Matched" : row.skipped ? "Skipped" : "Missed")
      Text("\(row.id). \(row.expected)").fontWeight(.medium).lineLimit(2)
      Spacer()
      Text(
        row.skipped ? "Skipped" : row.heard.isEmpty ? "No words detected" : "Heard “\(row.heard)”"
      )
      .lineLimit(2).foregroundStyle(.secondary)
      if let time = row.elapsedMS {
        Text("\(Int(time.rounded())) ms").monospacedDigit().foregroundStyle(.secondary)
      }
    }
  }
}
