import 'package:bear_tv_core/bear_tv_core.dart' as core;

import '../../core/config.dart';
import '../models.dart';

VodItem? mapTmdbItem(
  Map<String, dynamic> json, {
  required String fallbackMediaType,
  required Map<int, String> genreNames,
}) =>
    core.mapTmdbItem(
      json,
      fallbackMediaType: fallbackMediaType,
      genreNames: genreNames,
      imageBase: Config.tmdbImageBase,
    );

List<VodItem> mapTmdbList(
  List? results, {
  required String fallbackMediaType,
  required Map<int, String> genreNames,
}) =>
    core.mapTmdbList(
      results,
      fallbackMediaType: fallbackMediaType,
      genreNames: genreNames,
      imageBase: Config.tmdbImageBase,
    );
