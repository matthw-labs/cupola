/// How long a pull holds its spinner for one read that will not come back.
///
/// The receive deadline of the HTTP clients (15 s): a read still out past it
/// has failed, and the page draws what it has rather than spinning on.
const pullPatience = Duration(seconds: 15);

/// Waits for [pending] on behalf of a pull, so the spinner stays down until
/// what the pull re-read has come back.
///
/// A failure is the page's own to draw, so it is swallowed here rather than
/// retracting the spinner early or raising from `onRefresh`. A read still out
/// past [pullPatience] stops holding the spinner. Callers pass the
/// `ref.read(provider.future)` of each provider they invalidated.
Future<void> settlePull(Future<Object?> pending) async {
  try {
    await pending.timeout(pullPatience);
  } catch (_) {}
}
