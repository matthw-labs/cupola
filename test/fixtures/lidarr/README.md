# Lidarr fixtures

`album_with_releases.json` and `manualimport_reprocess.json` are constructed,
not recorded from a server. Their shapes follow Lidarr's source (the album and
release resources, and the manual import resource, as read in
`src/Lidarr.Api.V1`). Their values are invented for the tests: the releases
of the Meteora album as the edition picker needs them, and a reply to the
re-check in which three files match (the first three tracks of disc 1,
with their titles) and one is refused.
