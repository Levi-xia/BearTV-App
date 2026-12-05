import 'package:bear_tv_core/bear_tv_core.dart' as core;

import '../../core/config.dart';
import 'tmdb_api.dart';

/// TV wrapper that keeps TMDB proxy overrides from [Config].
class TmdbRepository extends core.TmdbRepository {
  TmdbRepository({required super.apiKey, core.TmdbApi? api})
      : super(
          api: api ?? TmdbApi(apiKey: apiKey),
          imageBase: Config.tmdbImageBase,
        );
}
