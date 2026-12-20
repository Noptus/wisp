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
        if run.active {
          Button("Stop", action: run.stop).keyboardShortcut(.cancelAction).controlSize(.large)
        } else {
          Button("Start test", action: run.start)
            .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            .controlSize(.large).disabled(!run.ready)
        }
      }
      configuration.disabled(run.active)
      progress
      Divider()
      HStack {
        Text("Results").font(.headline)
        Text(verbatim: run.summary).monospacedDigit().foregroundStyle(.secondary)
          .lineLimit(2).help(run.summary)
        Spacer()
        Toggle("Failures only", isOn: $run.failuresOnly).toggleStyle(.checkbox).fixedSize()
      }
      results
      HStack(spacing: 12) {
        Image(systemName: "lock.fill").foregroundStyle(.secondary).accessibilityHidden(true)
        Text(
          "Only test phrases are used. Plans must match exactly. The test never uses the microphone, opens websites or controls the desktop."
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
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
          Text(run.mlxReady ? "MLX" : "MLX (unavailable)").tag("mlx")
        }.labelsHidden().pickerStyle(.menu)
      }.frame(width: 205)
      VStack(alignment: .leading, spacing: 5) {
        Text("Prompt").fontWeight(.medium)
        Picker("Prompt", selection: $run.prompt) {
          Text("Direct").tag("direct")
          Text("Careful").tag("careful")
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
        Text("\(run.rows.count) of \(run.total) tested").monospacedDigit().fixedSize()
      }
      ProgressView(value: Double(min(run.rows.count, run.total)), total: Double(max(1, run.total)))
        .tint(.teal).accessibilityLabel("Phrases tested")
      if !run.error.isEmpty {
        Text(verbatim: run.error).foregroundStyle(.red).lineLimit(2).textSelection(.enabled)
          .help(run.error)
      } else if run.active && !run.current.isEmpty {
        Text(verbatim: run.current).foregroundStyle(.secondary).lineLimit(1).help(run.current)
      }
    }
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
