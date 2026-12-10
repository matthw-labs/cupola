# Readarr fixtures

Captured from a local disposable Readarr 0.4.18.2805 testlab container.

- `manualimport_unmatched.json`: `GET /api/v1/manualimport` for a file the
  library does not know. No author or book keys.
- `manualimport_matched.json`: the same call for a matched file, with author,
  book and a top-level `foreignEditionId`.
- `command_manualimport.json`: the confirmed `POST /api/v1/command`
  ManualImport request and reply shape.
