# StackReadout

The Stack's readout: one row a service that has a connection, grouped in a slab per domain, and one foot row that says what is not set up.

Rendered from `lib/features/services/presentation/service_matrix.dart` by `test/design_catalog/stack_readout_catalog_test.dart`. The fault clause comes from `lib/features/services/domain/stack_row_fault.dart`, the foot row's line from `lib/features/services/domain/services_semantics.dart` (`addServiceLine`). The catalog's household is sample data.

- Rows: only services with a connection. A domain with none has no band. Each row is the service's mark, its name, a dot and its state, then its figures. The figures are a sentence: the primary, a dot separator, the secondary, each with its unit words (`2,546 missing episodes`). A bare count reads with its thousands grouped.
- Fault: when Needs you holds a fault on a service whose row has answered and whose figures do not warn, the row's secondary figure is replaced by the fault's clause in the warning tone (`18 need a manual import`), and the dot fills amber.
- Standing: the page's header and each band say one word per service, off one verdict (`stackServiceStandingProvider`). One that was reached and did not reply in time reads `timed out` in both, and is not counted among those that need you: `11 of 12 answering · 1 timed out`.
- Foot row: `Add a service`, with the add mark in the tile, one line naming what is not set up in registry order (`Bazarr, Readarr, Plex and 5 more`). It opens Connections with its add group at the top of the list. Absent when every service is set up.
- Not in the readout: the words `not set up` (the foot row names those services instead).
- Screen reader: each row is one button whose value says its state, its figures and its fault. The foot row is one button, `Add a service`, whose value is its line.
- Do not paint a fault tone from `AppColors`: the dot and the clause resolve through `statusToneColor`.
