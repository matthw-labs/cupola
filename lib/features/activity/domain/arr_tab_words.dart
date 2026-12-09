import 'package:cupola/features/activity/domain/service_type.dart';

/// The four views of a service's Activity tab that can be empty.
enum ArrTabView { queue, history, missing, cutoff }

/// The title and message of a service tab's empty state. [service] is the
/// service's title (`ServiceKey.title`), so the words name it as the user knows
/// it.
({String title, String message}) arrTabEmptyWords(
  ArrTabView view,
  ServiceType type, {
  required String service,
}) {
  return switch (view) {
    ArrTabView.queue => (
      title: 'Nothing in the queue',
      message: 'What $service is downloading shows up here.',
    ),
    ArrTabView.history => (
      title: 'No history yet',
      message: 'What $service grabs, imports and removes is kept here.',
    ),
    ArrTabView.missing => (
      title: 'Nothing missing',
      message: switch (type) {
        ServiceType.series =>
          'Every monitored episode that has aired is in the library.',
        ServiceType.music =>
          'Every monitored album that is out is in the library.',
        ServiceType.books =>
          'Every monitored book that is out is in the library.',
        _ => 'Every monitored movie that is out is in the library.',
      },
    ),
    ArrTabView.cutoff => (
      title: 'Everything meets its cutoff',
      message: switch (type) {
        ServiceType.series => 'No episode is waiting for a better copy.',
        ServiceType.music => 'No album is waiting for a better copy.',
        ServiceType.books => 'No book is waiting for a better copy.',
        _ => 'No movie is waiting for a better copy.',
      },
    ),
  };
}
