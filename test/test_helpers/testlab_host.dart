/// Where the testlab answers, for the runs that talk to it.
///
/// The loopback by default: the lab of whoever runs the test. A lab on another
/// machine is named with `--dart-define=CUPOLA_TESTLAB_HOST=<address>`, which
/// `testlab.py journeys` passes by itself. A constant, so the addresses built
/// on it can stay constants.
const labHost = String.fromEnvironment(
  'CUPOLA_TESTLAB_HOST',
  defaultValue: '127.0.0.1',
);

/// Where the testlab answers away from home: a tailnet address, on a lab that
/// has one, and [labHost] on one that does not. The ports are never the ones
/// used at home, so the two roads are told apart either way.
const labAwayHost = String.fromEnvironment(
  'CUPOLA_TESTLAB_AWAY_HOST',
  defaultValue: labHost,
);
