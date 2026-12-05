import 'package:bear_tv_core/bear_tv_core.dart' as core;

import '../../core/config.dart';

export 'package:bear_tv_core/bear_tv_core.dart' show TmdbException;

/// TV-specific TMDB client that applies the runtime proxy configuration.
class TmdbApi extends core.TmdbApi {
  TmdbApi({required super.apiKey, super.client, String? base})
      : super(
          base: base ?? Config.tmdbBase,
        );
}
