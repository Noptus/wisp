import AppKit
import SwiftUI

/// Displays test data only. The session owns model availability, progress and scores.
struct TaskBenchView: View {
  @ObservedObject var run: TaskBenchSession

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 14) {
        Image(systemName: "checklist").font(.title).foregroundStyle(.white)
          .frame(width: 48, height: 48)
          .background(.teal.gradient, in: RoundedRectangle(cornerRadius: 13))
        VStack(alignment: .leading, spacing: 3) {
          Text("Command planner test").font(.title2.bold())
          Text("WhisperMouse  ·  Local models").foregroundStyle(.secondary)
        }
        Spacer()
        Button(run.browserRun == nil ? "Browser test" : "Show browser") {
          run.browserTest()
        }.controlSize(.large).disabled(!run.canTestBrowser)
          .help(
            "Run selected tasks in a private WebKit window using local test pages. Replaces a single run."
          )
        Button("Compare all", action: run.compareAll).controlSize(.large)
          .disabled(!run.canCompare)
          .help(
            run.active
              ? "Stop the current test and compare all available models and prompts."
              : "Run the selected phrases with each available model and all three prompts.")
        if run.active {
          Button("Stop", action: run.stop).keyboardShortcut(.cancelAction).controlSize(.large)
        } else {
          Button("Start test", action: run.start)
            .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            .controlSize(.large).disabled(!run.ready)
        }
      }
      configuration.disabled(run.active || run.browserRun != nil)
      progress
      Divider()
      if run.comparing && run.selectedID == nil {
        HStack {
          Text("Leaderboard").font(.headline)
          Spacer()
          Text("Select a column to sort. Times in milliseconds.").foregroundStyle(.secondary)
        }
        leaderboard
      } else {
        HStack {
          if run.comparing, let reviewed = run.reviewed {
            Button {
              run.review(nil)
            } label: {
              Label("All runs", systemImage: "chevron.left")
            }
            Text(reviewed.title).font(.headline)
          } else {
            Text("Results").font(.headline)
          }
          Text(verbatim: run.summary).monospacedDigit().foregroundStyle(.secondary)
            .lineLimit(2).help(run.summary)
          Spacer()
          Toggle("Failures only", isOn: $run.failuresOnly).toggleStyle(.checkbox).fixedSize()
        }
        results
      }
      HStack(spacing: 12) {
        Image(systemName: "lock.fill").foregroundStyle(.secondary).accessibilityHidden(true)
        Text(
          "Browser test uses local pages. Public checks ask first. No microphone or desktop access."
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button("Public sites…") { run.confirmWeb = true }
          .fixedSize().disabled(!run.canTestBrowser || run.browserRun != nil)
          .alert("Run six checks on public sites?", isPresented: $run.confirmWeb) {
            Button("Cancel", role: .cancel) {}
            Button("Run checks") { run.browserTest(isPublic: true) }
          } message: {
            Text(
              "This stops the current planner test. Wisp uses a private window to open the Wikipedia and GitHub homepages and send these four searches.\n\nYouTube — the roman empire\nGoogle — how to photograph the northern lights\nWikipedia — the antikythera mechanism\nGitHub — offline trail maps\n\nSites receive normal web requests. Wisp leaves sign-in and consent prompts untouched."
            )
          }
        if let file = run.report {
          Button("Show report") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            .fixedSize()
        }
      }
    }.padding(26).frame(width: 840, height: 650)
  }

  private var configuration: some View {
    HStack(spacing: 20) {
      VStack(alignment: .leading, spacing: 5) {
        Text("Model").fontWeight(.medium)
        Picker("Model", selection: $run.model) {
          Text(run.appleReady ? "Apple" : "Apple (unavailable)").tag("apple")
          Text(run.mlxReady ? "Qwen3 1.7B · MLX" : "MLX (unavailable)").tag("mlx")
        }.labelsHidden().pickerStyle(.menu).help(LocalPlanner.appleDescription)
      }.frame(width: 205)
      VStack(alignment: .leading, spacing: 5) {
        Text("Prompt").fontWeight(.medium)
        Picker("Prompt", selection: $run.prompt) {
          Text("Direct").tag("direct")
          Text("Careful").tag("careful")
          Text("Guided").tag("guided")
        }.labelsHidden().pickerStyle(.segmented)
      }.frame(width: 215)
      VStack(alignment: .leading, spacing: 5) {
        Text("Test phrases").fontWeight(.medium)
        Picker("Test phrases", selection: $run.suite) {
          Text("1–50").tag(0)
          Text("51–100").tag(1)
          Text("All 100").tag(2)
        }.labelsHidden().pickerStyle(.segmented)
      }
    }
  }

  private var progress: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(verbatim: run.status).fontWeight(.medium).lineLimit(1).help(run.status)
        Spacer()
        Text("\(run.tested) of \(run.planned) tested").monospacedDigit().fixedSize()
      }
      ProgressView(value: Double(run.tested), total: Double(run.planned))
        .tint(.teal).accessibilityLabel("Phrases tested")
      if !run.error.isEmpty {
        Text(verbatim: run.error).foregroundStyle(.red).lineLimit(2).textSelection(.enabled)
          .help(run.error)
      } else if run.active && !run.current.isEmpty {
        Text(verbatim: run.current).foregroundStyle(.secondary).lineLimit(1).help(run.current)
      }
    }
  }

  private var leaderboard: some View {
    Table(run.leaderboard, sortOrder: $run.sortOrder) {
      TableColumn("Model", value: \.modelName).width(min: 86, ideal: 96, max: 116)
      TableColumn("Prompt", value: \.prompt) { item in Text(item.prompt.capitalized) }.width(74)
      TableColumn("Exact", value: \.rank) { item in
        Text(item.rows.isEmpty ? "—" : "\(item.passed)/\(item.rows.count)").monospacedDigit()
      }.width(70)
      TableColumn("p50", value: \.p50) { item in time(item.p50) }.width(72)
      TableColumn("p95", value: \.p95) { item in time(item.p95) }.width(72)
      TableColumn("Max", value: \.maximum) { item in time(item.maximum) }.width(75)
      TableColumn("Status", value: \.state) { item in
        Text(item.state).foregroundStyle(item.error.isEmpty ? Color.secondary : .red)
          .help(item.error.isEmpty ? item.state : item.error)
      }.width(85)
      TableColumn("Details") { item in
        Button("Review") { run.review(item.id) }
          .disabled(item.rows.isEmpty && item.error.isEmpty)
          .accessibilityLabel("Review \(item.title)")
      }.width(75)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func time(_ value: Double) -> some View {
    Text(value.isFinite ? String(format: "%.1f", value) : "—").monospacedDigit()
  }

  private var results: some View {
    let rows = run.failuresOnly ? run.rows.filter { !$0.passed } : run.rows
    return Group {
      if rows.isEmpty {
        VStack(spacing: 8) {
          Image(systemName: run.rows.isEmpty ? "list.bullet" : "checkmark.circle").font(.title)
          if run.rows.isEmpty {
            Text(run.active ? "Waiting for the first plan…" : "Results will appear here.")
          } else {
            Text("No failures in the tested phrases.")
          }
        }
        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        List(rows) { row in result(row) }
          .listStyle(.inset).scrollContentBackground(.hidden).textSelection(.enabled)
      }
    }
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
  }

  private func result(_ row: TaskScore) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: row.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
        .font(.title3).foregroundStyle(row.passed ? Color.green : .orange)
        .accessibilityLabel(row.passed ? "Passed" : "Failed")
      VStack(alignment: .leading, spacing: 5) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text("\(row.id). \(row.input)").fontWeight(.semibold)
          Spacer()
          Text(verbatim: row.category).font(.callout).foregroundStyle(.secondary)
          Text(row.ms.isFinite && row.ms >= 0 ? String(format: "%.1f ms", row.ms) : "—")
            .monospacedDigit().frame(width: 92, alignment: .trailing)
        }
        plan("Expected", row.expected)
        plan("Actual", row.actual)
      }
    }.padding(.vertical, 7)
  }

  private func plan(_ label: String, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(label).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
      Text(verbatim: text.isEmpty ? "—" : text).font(.system(.callout, design: .monospaced))
        .fixedSize(horizontal: false, vertical: true)
    }.font(.callout)
  }
}
