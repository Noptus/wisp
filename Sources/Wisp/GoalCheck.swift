/// Poll a read-only condition in the caller's task. Each probe must bound its own
/// I/O. A late observation is discarded, even if the probe ignored cancellation.
enum Readiness {
  static func wait<T>(
    seconds: Double, timeout: String, probe: () async throws -> T?
  ) async throws -> T {
    try Task.checkCancellation()
    guard seconds > 0, seconds < Double(Int64.max) else { throw Fault(timeout) }
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(seconds))
    var delay = Duration.milliseconds(40)

    while true {
      try Task.checkCancellation()
      guard clock.now < deadline else { throw Fault(timeout) }
      let result = try await probe()
      try Task.checkCancellation()
      let observed = clock.now
      guard observed < deadline else { throw Fault(timeout) }
      if let result { return result }
      try await clock.sleep(until: min(deadline, observed.advanced(by: delay)))
      delay = min(delay * 2, .milliseconds(200))
    }
  }

  static func check() async throws {
    var attempts = 0
    let value: Int = try await wait(seconds: 2, timeout: "third probe timed out") {
      attempts += 1
      return attempts == 3 ? 42 : nil
    }
    guard attempts == 3, value == 42 else { throw Fault("Readiness retried a match") }

    attempts = 0
    do {
      let _: Bool = try await wait(seconds: 1, timeout: "probe retried") {
        attempts += 1
        throw Fault("probe failed")
      }
      throw Fault("Readiness ignored probe failure")
    } catch let error as Fault where error.message == "probe failed" && attempts == 1 {}

    do {
      let _: Bool = try await wait(seconds: 0.02, timeout: "late") {
        try await Task.sleep(for: .milliseconds(40))
        return true
      }
      throw Fault("Readiness accepted a late result")
    } catch let error as Fault where error.message == "late" {}

    attempts = 0
    do {
      let _: Bool = try await wait(seconds: 0.02, timeout: "not ready") {
        attempts += 1
        return nil
      }
      throw Fault("Readiness accepted a missing result")
    } catch let error as Fault where error.message == "not ready" && attempts == 1 {}

    // Signal entry before cancelling the child. Simulate an API that swallows
    // cancellation and hands back an apparently successful observation.
    let (started, signal) = AsyncStream<Void>.makeStream()
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          defer { signal.finish() }
          let _: Bool = try await wait(seconds: 2, timeout: "cancellation timed out") {
            signal.yield(())
            try? await Task.sleep(for: .seconds(1))
            return true
          }
          throw Fault("Readiness accepted a cancelled result")
        }
        for await _ in started {
          group.cancelAll()
          break
        }
        try await group.waitForAll()
      }
      throw Fault("Readiness missed cancellation")
    } catch is CancellationError {
      try Task.checkCancellation()
    }
  }
}
