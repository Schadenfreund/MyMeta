import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';

/// HTTP client wrapper with consistent timeout handling and error management
class ApiClient {
  // Session-scoped cache: avoids repeat API calls for the same URL within one
  // session (e.g. show details fetched once for 20 episodes of the same series).
  static final Map<String, Map<String, dynamic>> _cache = {};
  static final Map<String, Future<Map<String, dynamic>?>> _inFlight = {};

  /// Clears the session cache. Call when the user starts a new batch (clearAll).
  static void clearCache() => _cache.clear();

  /// Make a GET request with timeout handling.
  /// Responses are cached by URL for the lifetime of the session.
  /// Concurrent identical requests are deduplicated — only one HTTP call fires.
  static Future<Map<String, dynamic>?> getJson(
    Uri uri, {
    Duration? timeout,
    Map<String, String>? headers,
  }) async {
    final key = uri.toString();

    if (_cache.containsKey(key)) return _cache[key]!;
    if (_inFlight.containsKey(key)) return _inFlight[key]!;

    final future = _fetchJson(uri, timeout: timeout, headers: headers);
    _inFlight[key] = future;
    try {
      final result = await future;
      if (result != null) _cache[key] = result;
      return result;
    } finally {
      _inFlight.remove(key);
    }
  }

  /// Requests that failed for a reason other than "not found": no connection,
  /// timeout, rejected API key, rate limit, server error. Lets a search tell
  /// "nothing matches" apart from "couldn't look it up".
  static int get failureCount => _failureCount;
  static int _failureCount = 0;

  static const int _maxParallel = 8;
  static int _active = 0;
  static final Queue<Completer<void>> _waiting = Queue();

  /// Runs [request] with at most [_maxParallel] requests at the same time, so
  /// looking up many candidates doesn't trip the providers' rate limits.
  static Future<http.Response> _limited(
      Future<http.Response> Function() request) async {
    if (_active >= _maxParallel) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // the finished request hands over its slot
    } else {
      _active++;
    }
    try {
      return await request();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete();
      } else {
        _active--;
      }
    }
  }

  static Future<Map<String, dynamic>?> _fetchJson(
    Uri uri, {
    Duration? timeout,
    Map<String, String>? headers,
  }) async {
    // Never log the query: it contains the API key.
    final where = '${uri.host}${uri.path}';
    try {
      for (var attempt = 0;; attempt++) {
        final response = await _limited(() => http
            .get(uri, headers: headers)
            .timeout(timeout ?? HttpConfig.defaultTimeout));
        final code = response.statusCode;
        if (code == 200) {
          return jsonDecode(response.body) as Map<String, dynamic>;
        }
        final busy = code == 429 || code >= 500;
        if (busy && attempt < HttpConfig.maxRetries) {
          await Future.delayed(HttpConfig.retryDelay * (attempt + 1));
          continue;
        }
        if (busy || code == 401 || code == 403) _failureCount++;
        debugPrint('⚠️ HTTP $code for $where');
        return null;
      }
    } on TimeoutException {
      _failureCount++;
      debugPrint('⏱️ Request timed out: $where');
      return null;
    } catch (e) {
      _failureCount++;
      debugPrint('❌ HTTP error for $where: ${e.runtimeType}');
      return null;
    }
  }

  /// Make a GET request and return raw response body as string
  static Future<String?> getString(
    Uri uri, {
    Duration? timeout,
    Map<String, String>? headers,
  }) async {
    try {
      final response = await http
          .get(uri, headers: headers)
          .timeout(timeout ?? HttpConfig.defaultTimeout);

      if (response.statusCode == 200) {
        return response.body;
      }

      if (response.statusCode != 404) _failureCount++;
      debugPrint('⚠️ HTTP ${response.statusCode} for ${uri.host}${uri.path}');
      return null;
    } catch (e) {
      _failureCount++;
      debugPrint('❌ HTTP error for ${uri.host}${uri.path}: ${e.runtimeType}');
      return null;
    }
  }

  /// Download image bytes with timeout
  static Future<Uint8List?> getImageBytes(
    String url, {
    Duration? timeout,
  }) async {
    if (url.isEmpty || !url.startsWith('http')) return null;

    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(timeout ?? HttpConfig.imageTimeout);

      if (response.statusCode == 200 &&
          response.bodyBytes.length >= ImageConfig.minImageSizeBytes) {
        return response.bodyBytes;
      }

      return null;
    } catch (e) {
      debugPrint('⚠️ Failed to download image: $e');
      return null;
    }
  }
}
