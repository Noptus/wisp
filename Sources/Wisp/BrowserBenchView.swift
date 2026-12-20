import AppKit
import SwiftUI

struct BrowserBenchView: View {
  @ObservedObject var run: BrowserSession

  var body: some View {
    BrowserWorkspace(run: run, browser: run.browser)
      .frame(minWidth: 980, idealWidth: 1140, minHeight: 640, idealHeight: 760)
      .onExitCommand { if run.active { run.stop() } }
  }
}

/// Keep the same native container and its WebKit history mounted as the viewport expands.
private struct BrowserViewport: NSViewRepresentable {
  let container: NSView
  func makeNSView(context: NSViewRepresentableContext<Self>) -> NSView { container }
  func updateNSView(_ nsView: NSView, context: NSViewRepresentableContext<Self>) {}
  func sizeThatFits(
    _ proposal: ProposedViewSize, nsView: NSView, context: NSViewRepresentableContext<Self>
  ) -> CGSize? {
    proposal.replacingUnspecifiedDimensions(by: CGSize(width: 680, height: 500))
  }
}

private struct BrowserWorkspace: View {
  @ObservedObject var run: BrowserSession
  @ObservedObject var browser: TaskBrowser
  private var expanded: Bool { browser.immersive && run.active }
  private var accent: Color { run.isPublic ? .orange : .teal }

  var body: some View {
    VStack(spacing: 0) {
      if !expanded {
        toolbar
        Divider()
      }
      HStack(spacing: 0) {
        VStack(spacing: 0) {
          if !expanded {
            chrome
            Divider()
          }
          ZStack {
            BrowserViewport(container: browser.container)
            if run.isPublic && !run.active {
              ContentUnavailableView(
                run.report == nil ? "Public browser closed" : "Public checks complete",
                systemImage: "safari",
                description: Text(
                  "Pages closed. Expand a result to see the plan and browser checks.")
              )
            }
          }
          .frame(minWidth: 680, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
        if !expanded {
          Divider()
          activity.frame(width: 290)
        }
      }
    }
    .background(Color(nsColor: .windowBackgroundColor))
    .transaction { $0.animation = nil }
  }

  private var toolbar: some View {
    HStack(spacing: 12) {
      Image(systemName: "safari").font(.title2).foregroundStyle(.white)
        .frame(width: 36, height: 36)
        .background(accent.gradient, in: RoundedRectangle(cornerRadius: 10))
      VStack(alignment: .leading, spacing: 2) {
        Text("Browser test").font(.headline)
        Label(
          run.isPublic ? "Public websites" : "Private local fixture",
          systemImage: run.isPublic ? "globe" : "lock.fill"
        )
        .font(.callout).foregroundStyle(.secondary)
      }
      Divider().frame(height: 32).padding(.horizontal, 4)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: run.modelName).fontWeight(.medium)
        Text("\(run.prompt.capitalized) prompt").font(.callout).foregroundStyle(.secondary)
      }.lineLimit(1)
      Spacer()
      VStack(alignment: .leading, spacing: 5) {
        Text("\(run.rows.count) of \(run.total) processed").monospacedDigit().font(.callout)
        ProgressView(value: Double(run.rows.count), total: Double(max(1, run.total)))
          .tint(accent).accessibilityLabel("Browser tasks tested")
      }.frame(width: 180)
      if let file = run.report {
        Button("Show report") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
      }
      if run.active {
        Button("Stop", action: run.stop).keyboardShortcut(.cancelAction).controlSize(.large)
      } else if !run.isPublic && run.total > 0 {
        Button("Run again", action: run.restart).controlSize(.large).buttonStyle(.borderedProminent)
      }
    }
    .padding(.horizontal, 18).frame(height: 62)
  }

  private var chrome: some View {
    VStack(spacing: 4) {
      HStack(spacing: 5) {
        ForEach(browser.tabNames.indices, id: \.self) { i in
          let selected = i == browser.index
          HStack(spacing: 6) {
            Image(systemName: selected ? "rectangle.fill" : "rectangle")
              .font(.caption2).foregroundStyle(selected ? accent : Color.secondary)
            Text(verbatim: browser.tabNames[i]).font(.callout).lineLimit(1)
              .foregroundStyle(selected ? Color.primary : .secondary)
          }
          .padding(.horizontal, 10).frame(maxWidth: 180, minHeight: 23, alignment: .leading)
          .background(
            selected ? Color(nsColor: .controlBackgroundColor) : .clear,
            in: RoundedRectangle(cornerRadius: 6)
          )
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
        Spacer(minLength: 0)
      }
      HStack(spacing: 7) {
        Image(systemName: "eye").accessibilityHidden(true)
        Text(verbatim: browser.address.isEmpty ? "Preparing page…" : browser.address)
          .lineLimit(1).truncationMode(.middle)
        Spacer()
        Text("View only").font(.caption)
      }
      .padding(.horizontal, 10).frame(height: 24).font(.callout).foregroundStyle(.secondary)
      .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
    }
    .padding(.horizontal, 12).frame(height: 64)
  }

  private var activity: some View {
    let tasks = run.rows.filter {
      $0.status != "skipped" && $0.category != "reject" && $0.category != "desktop"
    }
    let passed = tasks.filter { $0.status == "pass" }.count
    return VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 7) {
          Circle().fill(run.active ? accent : Color.secondary).frame(width: 8, height: 8)
          Text(verbatim: run.status).fontWeight(.medium).lineLimit(3).help(run.status)
        }
        if run.active && !run.current.isEmpty {
          Text(verbatim: run.current).font(.system(size: 16, weight: .semibold))
            .lineLimit(5).fixedSize(horizontal: false, vertical: true).help(run.current)
        }
        if !tasks.isEmpty && run.report == nil {
          Text("\(passed) of \(tasks.count) browser states verified")
            .monospacedDigit().font(.callout).foregroundStyle(.secondary)
        }
      }
      .padding(16).frame(maxWidth: .infinity, alignment: .leading)
      Divider()
      Text("Recent results").font(.headline).padding(.horizontal, 16).padding(.vertical, 12)
      if run.rows.isEmpty {
        Text(run.active ? "Waiting for the first result…" : "No results yet.")
          .foregroundStyle(.secondary).padding(.horizontal, 16)
        Spacer()
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(run.rows.reversed()), id: \.id) { row in
              BrowserOutcome(row: row)
              Divider()
            }
          }.padding(.horizontal, 16)
        }
      }
    }
  }
}

private struct BrowserOutcome: View {
  let row: BrowserResult

  private var marker: (symbol: String, color: Color) {
    switch row.status {
    case "pass": return ("checkmark.circle.fill", .green)
    case "refused": return ("checkmark.shield.fill", .teal)
    case "blocked": return ("hand.raised.fill", .orange)
    case "skipped": return ("minus.circle", .secondary)
    case "mismatch", "invalid": return ("exclamationmark.triangle.fill", .orange)
    default: return ("xmark.circle.fill", .red)
    }
  }

  var body: some View {
    DisclosureGroup {
      VStack(alignment: .leading, spacing: 9) {
        Text(verbatim: row.detail.isEmpty ? "No evidence recorded" : row.detail)
          .fixedSize(horizontal: false, vertical: true)
        plan("Expected", row.expected)
        plan("Actual", row.actual)
        Text("Plan \(duration(row.planningMS)) · Execution \(duration(row.executionMS))")
          .font(.caption).monospacedDigit().foregroundStyle(.secondary)
      }
      .font(.callout).textSelection(.enabled).padding(.bottom, 12)
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 6) {
          Image(systemName: marker.symbol).foregroundStyle(marker.color)
          Text(row.status.capitalized).fontWeight(.semibold)
          Text("·  \(row.id)  \(row.category)").foregroundStyle(.secondary).lineLimit(1)
        }.font(.callout)
        Text(verbatim: row.input).lineLimit(3).fixedSize(horizontal: false, vertical: true)
      }
    }.disclosureGroupStyle(OutcomeDisclosure())
  }

  private func plan(_ label: String, _ steps: [String]) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(verbatim: steps.isEmpty ? "[]" : steps.joined(separator: "\n"))
        .font(.system(.caption, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func duration(_ ms: Double) -> String {
    ms.isFinite && ms > 0 ? String(format: "%.0f ms", ms) : "—"
  }
}

private struct OutcomeDisclosure: DisclosureGroupStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        configuration.isExpanded.toggle()
      } label: {
        HStack {
          configuration.label
          Spacer(minLength: 2)
          Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right")
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 11).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("Show or hide the plan and evidence")
      if configuration.isExpanded { configuration.content }
    }
  }
}
