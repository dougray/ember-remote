/// Waits until `done` is true, up to a limit far beyond what the work needs.
/// Tests wait for the thing they check rather than a fixed time, so a slow or
/// busy machine doesn't fail them.
func eventually(_ seconds: Double = 10, isolation: isolated (any Actor)? = #isolation,
                _ done: () async -> Bool) async {
    let end = ContinuousClock.now + .seconds(seconds)
    while await !done(), ContinuousClock.now < end {
        try? await Task.sleep(for: .milliseconds(5))
    }
}
