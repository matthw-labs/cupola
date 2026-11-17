import 'package:cupola/core/status/media_status.dart' show StatusTone;

/// One fact under a fault, in a cell of its own: `Pool` · `Healthy` with a
/// green dot, `Errors on sdd` · `8`. [tone] paints a dot before the value;
/// null draws none.
typedef FaultFact = ({String label, String value, StatusTone? tone});
