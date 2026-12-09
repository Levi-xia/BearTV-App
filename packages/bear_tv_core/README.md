# bear_tv_core

BearTV clients share this package for non-UI capabilities:

- media and CMS models;
- TMDB catalogue/search and MacCMS source resolution;
- login/session and playback sync API contracts;
- watch-history payload conversion;
- watch-room REST models, server messages and playback synchronization rules.

It intentionally has no dependency on Flutter UI, TV controllers, Hive,
downloads, platform services, or player implementations. Applications own
persistence and playback adapters.
