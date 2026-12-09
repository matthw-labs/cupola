/// The two lists a Wanted tab shows: what is missing, and what is on disk below
/// its quality cutoff.
///
/// One definition for every Wanted surface, because the same state is spelled
/// in three places (this pill, the global Activity screen's pill and
/// `resolveWantedStatus`'s label) and a fourth copy is how they drift apart.
///
/// The labels are sentence case: Title Case here was the odd one out of an app
/// that capitalises a state like a sentence.
enum WantedSegment {
  missing('Missing'),
  cutoffUnmet('Cutoff unmet');

  final String label;

  const WantedSegment(this.label);
}
