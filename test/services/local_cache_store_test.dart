import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/services/local_cache_store.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LocalCacheStore LRU and bounding', () {
    test('evicts least-recently-used unpinned entry when exceeding maxEntries',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 2);

      const k1 = 'cache:v1:userA:GET:1';
      const k2 = 'cache:v1:userA:GET:2';
      const k3 = 'cache:v1:userA:GET:3';

      await store.setEntry(k1, {'v': 1}, ttlSeconds: 600);
      await store.setEntry(k2, {'v': 2}, ttlSeconds: 600);

      // Access k1 so k2 becomes the least-recently-used entry.
      final readK1 = await store.getEntry(k1);
      expect(readK1, isNotNull);
      expect(readK1!.data, {'v': 1});

      // Adding k3 should evict k2 while preserving k1 and k3.
      await store.setEntry(k3, {'v': 3}, ttlSeconds: 600);

      expect(await store.getEntry(k1), isNotNull);
      expect(await store.getEntry(k2), isNull);
      expect(await store.getEntry(k3), isNotNull);

      final lruRaw = prefs.getString('cache_lru:v1:userA');
      expect(lruRaw, isNotNull);
      final lruList = jsonDecode(lruRaw!) as List;
      expect(lruList.map((e) => (e as Map)['k']).toList(), [k1, k3]);
    });

    test('getEntry updates LRU timestamp in memory without flushing until write or flushLru',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 5);

      const k1 = 'cache:v1:userA:GET:1';
      const k2 = 'cache:v1:userA:GET:2';

      await store.setEntry(k1, {'v': 1}, ttlSeconds: 600);
      await store.setEntry(k2, {'v': 2}, ttlSeconds: 600);

      // Persisted order before getEntry(k1): [k1, k2].
      final beforeRead = jsonDecode(prefs.getString('cache_lru:v1:userA')!) as List;
      expect(beforeRead.map((e) => (e as Map)['k']).toList(), [k1, k2]);

      // Reading k1 updates in-memory order only, not SharedPreferences.
      expect(await store.getEntry(k1), isNotNull);
      final afterRead = jsonDecode(prefs.getString('cache_lru:v1:userA')!) as List;
      expect(afterRead.map((e) => (e as Map)['k']).toList(), [k1, k2]);

      // Explicit flushLru persists the reordered index.
      await store.flushLru();
      final afterFlush = jsonDecode(prefs.getString('cache_lru:v1:userA')!) as List;
      expect(afterFlush.map((e) => (e as Map)['k']).toList(), [k2, k1]);
    });

    test('evicts unpinned entries when exceeding maxTotalChars', () async {
      final prefs = await SharedPreferences.getInstance();

      const k1 = 'cache:v1:ns1:GET:1';
      const k2 = 'cache:v1:ns1:GET:2';
      const k3 = 'cache:v1:ns1:GET:3';

      // Measure actual encoded size of one payload with a generous store first.
      final sizingStore = LocalCacheStore.forTesting(prefs, maxEntries: 10);
      await sizingStore.setEntry(k1, 'a' * 100, ttlSeconds: 600);
      final entrySize = prefs.getString(k1)!.length;

      // Budget fits 2 entries, not 3.
      SharedPreferences.setMockInitialValues({});
      final freshPrefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(
        freshPrefs,
        maxEntries: 10,
        maxTotalChars: entrySize * 2 + 10,
      );

      await store.setEntry(k1, 'a' * 100, ttlSeconds: 600);
      await store.setEntry(k2, 'b' * 100, ttlSeconds: 600);
      await store.setEntry(k3, 'c' * 100, ttlSeconds: 600);

      expect(await store.getEntry(k1), isNull);
      expect(await store.getEntry(k2), isNotNull);
      expect(await store.getEntry(k3), isNotNull);
    });

    test('protects pinned entries and evicts oldest unpinned entries first',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 2);

      const pinnedKey = 'cache:v1:userA:GET:profile';
      const k2 = 'cache:v1:userA:GET:item2';
      const k3 = 'cache:v1:userA:GET:item3';

      await store.setEntry(pinnedKey, {'me': true}, ttlSeconds: 600, pinned: true);
      await store.setEntry(k2, {'v': 2}, ttlSeconds: 600);
      await store.setEntry(k3, {'v': 3}, ttlSeconds: 600);

      // pinnedKey is oldest, so unpinned k2 must be evicted instead.
      expect(await store.getEntry(pinnedKey), isNotNull);
      expect(await store.getEntry(k2), isNull);
      expect(await store.getEntry(k3), isNotNull);

      // Refreshing a pinned entry with default pinned: false keeps it pinned.
      await store.setEntry(pinnedKey, {'me': 'updated'}, ttlSeconds: 600);
      final lruList = jsonDecode(prefs.getString('cache_lru:v1:userA')!) as List;
      final pinnedRecord = lruList
          .cast<Map<String, dynamic>>()
          .firstWhere((e) => e['k'] == pinnedKey);
      expect(pinnedRecord['p'], isTrue);
    });

    test('leaves pinned entries intact when all remaining entries are pinned',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 1);

      const p1 = 'cache:v1:userA:GET:p1';
      const p2 = 'cache:v1:userA:GET:p2';

      await store.setEntry(p1, {'p': 1}, ttlSeconds: 600, pinned: true);
      await store.setEntry(p2, {'p': 2}, ttlSeconds: 600, pinned: true);

      expect(await store.getEntry(p1), isNotNull);
      expect(await store.getEntry(p2), isNotNull);
    });

    test('cleans evicted keys from group indexes and deletes empty group index keys',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 2);

      const k1 = 'cache:v1:userA:GET:1';
      const k2 = 'cache:v1:userA:GET:2';
      const k3 = 'cache:v1:userA:GET:3';

      await store.setEntry(k1, {'v': 1}, ttlSeconds: 600, groups: ['g1', 'shared']);
      await store.setEntry(k2, {'v': 2}, ttlSeconds: 600, groups: ['shared']);
      await store.setEntry(k3, {'v': 3}, ttlSeconds: 600, groups: ['g3']);

      // k1 was evicted: g1 becomes empty and is removed; shared only retains k2.
      expect(prefs.getString('cache_index:v1:g1'), isNull);
      final sharedRaw = prefs.getString('cache_index:v1:shared');
      expect(sharedRaw, isNotNull);
      expect(jsonDecode(sharedRaw!), [k2]);
      expect(jsonDecode(prefs.getString('cache_index:v1:g3')!), [k3]);
    });

    test('handles malformed JSON in data entry, LRU index, and group index safely',
        () async {
      SharedPreferences.setMockInitialValues({
        'cache:v1:userA:GET:bad': '{not-valid-json',
        'cache_lru:v1:userA': '{corrupt-lru',
        'cache_index:v1:corrupt': '{corrupt-group',
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 2);

      // Malformed data returns null without throwing.
      expect(await store.getEntry('cache:v1:userA:GET:bad'), isNull);

      // Writing resets the corrupted LRU index cleanly.
      const kOk = 'cache:v1:userA:GET:ok';
      await store.setEntry(kOk, {'ok': true}, ttlSeconds: 600);
      final entry = await store.getEntry(kOk);
      expect(entry, isNotNull);
      expect(entry!.data, {'ok': true});

      final lruList = jsonDecode(prefs.getString('cache_lru:v1:userA')!) as List;
      expect(lruList.map((e) => (e as Map)['k']).toList(), [kOk]);

      // Invalidating corrupted group index does not throw and removes the key.
      await store.invalidateGroup('corrupt');
      expect(prefs.getString('cache_index:v1:corrupt'), isNull);
    });

    test('invalidateGroup and clearByPrefix remove keys and clean LRU index',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 10);

      const k1 = 'cache:v1:userA:GET:plans/1';
      const k2 = 'cache:v1:userA:GET:plans/2';
      const k3 = 'cache:v1:userB:GET:profile';

      await store.setEntry(k1, {'id': 1}, ttlSeconds: 600, groups: ['plans:list']);
      await store.setEntry(k2, {'id': 2}, ttlSeconds: 600, groups: ['plans:list']);
      await store.setEntry(k3, {'id': 3}, ttlSeconds: 600, groups: ['user:profile']);

      await store.invalidateGroup('plans:list');
      expect(await store.getEntry(k1), isNull);
      expect(await store.getEntry(k2), isNull);
      expect(prefs.getString('cache_index:v1:plans:list'), isNull);
      expect(prefs.getString('cache_lru:v1:userA'), isNull);
      expect(await store.getEntry(k3), isNotNull);

      await store.clearByPrefix('cache:v1:userB:');
      expect(await store.getEntry(k3), isNull);
      expect(prefs.getString('cache_lru:v1:userB'), isNull);
      expect(prefs.getString('cache_index:v1:user:profile'), isNull);
    });

    test('skips oversized payloads exceeding _maxPayloadChars without writing',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 5);

      const bigKey = 'cache:v1:userA:GET:huge';
      await store.setEntry(bigKey, 'x' * 500001, ttlSeconds: 600);

      expect(prefs.getString(bigKey), isNull);
      expect(prefs.getString('cache_lru:v1:userA'), isNull);
      expect(await store.getEntry(bigKey), isNull);
    });

    test('uses default namespace for non-standard keys', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 5);

      await store.setEntry('custom_key', {'a': 1}, ttlSeconds: 600);
      expect(prefs.getString('cache_lru:v1:default'), isNotNull);
      final lruList = jsonDecode(prefs.getString('cache_lru:v1:default')!) as List;
      expect(lruList.map((e) => (e as Map)['k']).toList(), ['custom_key']);
    });

    test('isolates LRU budgets per namespace', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 1);

      const ka = 'cache:v1:userA:GET:1';
      const kb = 'cache:v1:userB:GET:1';

      await store.setEntry(ka, {'u': 'A'}, ttlSeconds: 600);
      await store.setEntry(kb, {'u': 'B'}, ttlSeconds: 600);

      expect(await store.getEntry(ka), isNotNull);
      expect(await store.getEntry(kb), isNotNull);
    });

    test('sorts out-of-order persisted LRU entries by timestamp on load',
        () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      const kOld = 'cache:v1:userA:GET:old';
      const kNew = 'cache:v1:userA:GET:new';
      const kThird = 'cache:v1:userA:GET:third';

      SharedPreferences.setMockInitialValues({
        kOld: jsonEncode({
          'v': 1,
          'savedAt': now - 200,
          'ttlSeconds': 600,
          'data': {'id': 'old'},
        }),
        kNew: jsonEncode({
          'v': 1,
          'savedAt': now - 50,
          'ttlSeconds': 600,
          'data': {'id': 'new'},
        }),
        'cache_lru:v1:userA': jsonEncode([
          {'k': kNew, 'sz': 60, 't': now - 50, 'p': false},
          {'k': kOld, 'sz': 60, 't': now - 200, 'p': false},
        ]),
      });

      final prefs = await SharedPreferences.getInstance();
      final store = LocalCacheStore.forTesting(prefs, maxEntries: 2);

      await store.setEntry(kThird, {'id': 'third'}, ttlSeconds: 600);

      expect(await store.getEntry(kOld), isNull);
      expect(await store.getEntry(kNew), isNotNull);
      expect(await store.getEntry(kThird), isNotNull);
    });
  });
}
