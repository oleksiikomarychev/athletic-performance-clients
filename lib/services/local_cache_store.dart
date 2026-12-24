import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CacheEntry {
  final dynamic data;
  final bool isExpired;
  final int savedAtEpochSeconds;
  final int ttlSeconds;
  final String? rawJson;

  CacheEntry({
    required this.data,
    required this.isExpired,
    required this.savedAtEpochSeconds,
    required this.ttlSeconds,
    this.rawJson,
  });
}

class _LruEntry {
  final String key;
  final int size;
  final int lastAccessEpochSeconds;
  final bool pinned;

  const _LruEntry({
    required this.key,
    required this.size,
    required this.lastAccessEpochSeconds,
    required this.pinned,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'k': key,
        'sz': size,
        't': lastAccessEpochSeconds,
        'p': pinned,
      };
}

class LocalCacheStore {
  static const int _schemaVersion = 1;
  static const int _maxPayloadChars = 500000;
  static const int _isolateThresholdChars = 16384;
  static const int _encodeNodeThreshold = 256;
  static const int _defaultMaxEntries = 180;
  static const int _defaultMaxTotalChars = 4 * 1024 * 1024;

  static LocalCacheStore? _instance;
  final SharedPreferences _prefs;
  final int maxEntries;
  final int maxTotalChars;

  final Map<String, Map<String, _LruEntry>> _lruByNamespace = {};
  final Set<String> _dirtyNamespaces = {};

  LocalCacheStore._(
    this._prefs, {
    this.maxEntries = _defaultMaxEntries,
    this.maxTotalChars = _defaultMaxTotalChars,
  });

  factory LocalCacheStore.forTesting(
    SharedPreferences prefs, {
    int maxEntries = _defaultMaxEntries,
    int maxTotalChars = _defaultMaxTotalChars,
  }) {
    return LocalCacheStore._(
      prefs,
      maxEntries: maxEntries,
      maxTotalChars: maxTotalChars,
    );
  }

  static Future<LocalCacheStore> instance() async {
    final existing = _instance;
    if (existing != null) return existing;
    final prefs = await SharedPreferences.getInstance();
    final created = LocalCacheStore._(prefs);
    _instance = created;
    return created;
  }

  Future<CacheEntry?> getEntry(String key) async {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;

    try {
      final decoded = (!kIsWeb && raw.length > _isolateThresholdChars)
          ? await Isolate.run(() => jsonDecode(raw))
          : jsonDecode(raw);
      if (decoded is! Map) return null;

      final v = decoded['v'];
      if (v is! int || v != _schemaVersion) return null;

      final savedAt = decoded['savedAt'];
      final ttl = decoded['ttlSeconds'];
      final data = decoded['data'];

      if (savedAt is! int || ttl is! int) return null;

      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final isExpired = (ttl > 0) ? (savedAt + ttl) <= now : false;

      _touchLruInMemory(key, raw.length, now);

      return CacheEntry(
        data: data,
        isExpired: isExpired,
        savedAtEpochSeconds: savedAt,
        ttlSeconds: ttl,
        rawJson: raw,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> setEntry(
    String key,
    dynamic data, {
    required int ttlSeconds,
    List<String> groups = const [],
    bool pinned = false,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

    final payload = <String, dynamic>{
      'v': _schemaVersion,
      'savedAt': now,
      'ttlSeconds': ttlSeconds,
      'data': data,
    };

    final encoded = (!kIsWeb && _shouldOffloadEncode(data))
        ? await Isolate.run(() => jsonEncode(payload))
        : jsonEncode(payload);
    if (encoded.length > _maxPayloadChars) {
      return;
    }

    await _prefs.setString(key, encoded);

    for (final group in groups) {
      final trimmed = group.trim();
      if (trimmed.isEmpty) continue;
      await _addToGroupIndex(trimmed, key);
    }

    final namespace = _namespaceForKey(key);
    final lruMap = _loadNamespace(namespace);
    final existing = lruMap.remove(key);
    lruMap[key] = _LruEntry(
      key: key,
      size: encoded.length,
      lastAccessEpochSeconds: now,
      pinned: pinned || (existing?.pinned ?? false),
    );
    _dirtyNamespaces.add(namespace);

    final evicted = <String>[];
    if (_isOverBudget(lruMap)) {
      final candidates = lruMap.values
          .where((e) => !e.pinned && e.key != key)
          .toList(growable: false);
      for (final candidate in candidates) {
        if (!_isOverBudget(lruMap)) break;
        lruMap.remove(candidate.key);
        evicted.add(candidate.key);
      }
    }

    if (evicted.isNotEmpty) {
      for (final evictedKey in evicted) {
        await _prefs.remove(evictedKey);
      }
      await _removeKeysFromAllGroupIndexes(evicted.toSet());
    }

    await _persistNamespace(namespace);
  }

  /// Flushes any in-memory LRU access-timestamp updates to SharedPreferences.
  Future<void> flushLru() async {
    if (_dirtyNamespaces.isEmpty) return;
    final toFlush = _dirtyNamespaces.toList(growable: false);
    for (final namespace in toFlush) {
      await _persistNamespace(namespace);
    }
  }

  Future<void> invalidateGroup(String group) async {
    final indexKey = _indexKey(group);
    final raw = _prefs.getString(indexKey);
    if (raw == null || raw.isEmpty) return;

    List<dynamic> keys;
    try {
      final decoded = jsonDecode(raw);
      keys = decoded is List ? decoded : const [];
    } catch (_) {
      keys = const [];
    }

    final affectedNamespaces = <String>{};
    for (final k in keys) {
      if (k is String && k.isNotEmpty) {
        await _prefs.remove(k);
        final ns = _namespaceForKey(k);
        final lruMap = _loadNamespace(ns);
        if (lruMap.remove(k) != null) {
          _dirtyNamespaces.add(ns);
          affectedNamespaces.add(ns);
        }
      }
    }

    await _prefs.remove(indexKey);

    for (final ns in affectedNamespaces) {
      await _persistNamespace(ns);
    }
  }

  Future<void> invalidateGroups(Iterable<String> groups) async {
    for (final g in groups) {
      final trimmed = g.trim();
      if (trimmed.isEmpty) continue;
      await invalidateGroup(trimmed);
    }
  }

  Future<void> invalidateByPrefix(String prefix) async {
    final lruPrefix = 'cache_lru:v$_schemaVersion:';
    final keys = _prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
    final affectedNamespaces = <String>{};
    final removedDataKeys = <String>{};

    for (final k in keys) {
      await _prefs.remove(k);
      if (k.startsWith(lruPrefix)) {
        final ns = k.substring(lruPrefix.length);
        _lruByNamespace.remove(ns);
        _dirtyNamespaces.remove(ns);
      } else {
        removedDataKeys.add(k);
        final ns = _namespaceForKey(k);
        final lruMap = _loadNamespace(ns);
        if (lruMap.remove(k) != null) {
          _dirtyNamespaces.add(ns);
          affectedNamespaces.add(ns);
        }
      }
    }

    if (removedDataKeys.isNotEmpty) {
      await _removeKeysFromAllGroupIndexes(removedDataKeys);
    }

    for (final ns in affectedNamespaces) {
      await _persistNamespace(ns);
    }
  }

  Future<void> clearByPrefix(String prefix) async {
    await invalidateByPrefix(prefix);
  }

  String _indexKey(String group) => 'cache_index:v$_schemaVersion:$group';

  String _lruIndexKey(String namespace) =>
      'cache_lru:v$_schemaVersion:$namespace';

  String _namespaceForKey(String key) {
    const prefix = 'cache:v$_schemaVersion:';
    if (!key.startsWith(prefix)) return 'default';
    final rest = key.substring(prefix.length);
    final colonIdx = rest.indexOf(':');
    if (colonIdx <= 0) return 'default';
    return rest.substring(0, colonIdx);
  }

  Map<String, _LruEntry> _loadNamespace(String namespace) {
    final cached = _lruByNamespace[namespace];
    if (cached != null) return cached;

    final map = <String, _LruEntry>{};
    final raw = _prefs.getString(_lruIndexKey(namespace));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final parsed = <(int, _LruEntry)>[];
          for (var i = 0; i < decoded.length; i++) {
            final item = decoded[i];
            if (item is! Map) {
              _dirtyNamespaces.add(namespace);
              continue;
            }
            final k = item['k'];
            final sz = item['sz'];
            final t = item['t'];
            final p = item['p'] == true;
            if (k is! String ||
                k.isEmpty ||
                sz is! int ||
                sz < 0 ||
                t is! int) {
              _dirtyNamespaces.add(namespace);
              continue;
            }
            parsed.add((
              i,
              _LruEntry(
                key: k,
                size: sz,
                lastAccessEpochSeconds: t,
                pinned: p,
              ),
            ));
          }
          parsed.sort((a, b) {
            final cmp = a.$2.lastAccessEpochSeconds
                .compareTo(b.$2.lastAccessEpochSeconds);
            return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
          });
          for (final (_, entry) in parsed) {
            map.remove(entry.key);
            map[entry.key] = entry;
          }
        } else {
          _dirtyNamespaces.add(namespace);
        }
      } catch (_) {
        _dirtyNamespaces.add(namespace);
      }
    }

    _lruByNamespace[namespace] = map;
    return map;
  }

  void _touchLruInMemory(String key, int size, int nowEpochSeconds) {
    final namespace = _namespaceForKey(key);
    final lruMap = _loadNamespace(namespace);
    final existing = lruMap.remove(key);
    lruMap[key] = _LruEntry(
      key: key,
      size: size,
      lastAccessEpochSeconds: nowEpochSeconds,
      pinned: existing?.pinned ?? false,
    );
    _dirtyNamespaces.add(namespace);
  }

  bool _isOverBudget(Map<String, _LruEntry> map) {
    if (map.length > maxEntries) return true;
    var totalChars = 0;
    for (final entry in map.values) {
      totalChars += entry.size;
      if (totalChars > maxTotalChars) return true;
    }
    return false;
  }

  Future<void> _persistNamespace(String namespace) async {
    final lruMap = _lruByNamespace[namespace];
    final lruKey = _lruIndexKey(namespace);
    if (lruMap == null || lruMap.isEmpty) {
      await _prefs.remove(lruKey);
    } else {
      final serialized = lruMap.values.map((e) => e.toJson()).toList();
      await _prefs.setString(lruKey, jsonEncode(serialized));
    }
    _dirtyNamespaces.remove(namespace);
  }

  Future<void> _removeKeysFromAllGroupIndexes(Set<String> removedKeys) async {
    if (removedKeys.isEmpty) return;
    const indexPrefix = 'cache_index:v$_schemaVersion:';
    final indexKeys =
        _prefs.getKeys().where((k) => k.startsWith(indexPrefix)).toList();

    for (final indexKey in indexKeys) {
      final raw = _prefs.getString(indexKey);
      if (raw == null || raw.isEmpty) {
        await _prefs.remove(indexKey);
        continue;
      }
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          await _prefs.remove(indexKey);
          continue;
        }
        final filtered = <String>[];
        var changed = false;
        for (final item in decoded) {
          if (item is String && item.isNotEmpty) {
            if (removedKeys.contains(item)) {
              changed = true;
            } else {
              filtered.add(item);
            }
          } else {
            changed = true;
          }
        }
        if (filtered.isEmpty) {
          await _prefs.remove(indexKey);
        } else if (changed) {
          await _prefs.setString(indexKey, jsonEncode(filtered));
        }
      } catch (_) {
        await _prefs.remove(indexKey);
      }
    }
  }

  Future<void> _addToGroupIndex(String group, String dataKey) async {
    final indexKey = _indexKey(group);

    final raw = _prefs.getString(indexKey);
    final existing = <String>{};

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final v in decoded) {
            if (v is String && v.isNotEmpty) existing.add(v);
          }
        }
      } catch (_) {}
    }

    if (existing.add(dataKey)) {
      await _prefs.setString(indexKey, jsonEncode(existing.toList()));
    }
  }

  static bool _shouldOffloadEncode(dynamic value) {
    if (value is String) {
      return value.length > _isolateThresholdChars;
    }
    if (value is! List && value is! Map) {
      return false;
    }

    var remainingNodes = _encodeNodeThreshold;
    var remainingChars = _isolateThresholdChars;
    final stack = <dynamic>[value];

    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      if (--remainingNodes <= 0) {
        return true;
      }
      if (current is String) {
        remainingChars -= current.length;
        if (remainingChars <= 0) {
          return true;
        }
      } else if (current is List) {
        for (final item in current) {
          stack.add(item);
        }
      } else if (current is Map) {
        for (final entry in current.entries) {
          final k = entry.key;
          if (k is String) {
            remainingChars -= k.length;
            if (remainingChars <= 0) {
              return true;
            }
          }
          stack.add(entry.value);
        }
      }
    }
    return false;
  }
}
