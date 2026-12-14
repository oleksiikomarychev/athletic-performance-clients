/// A fixed-capacity ring buffer that records timestamped FSM events in O(1)
/// time for deterministic replay, debugging, and crash/bug-report diagnostics.
class RecordedEvent<E> {
  const RecordedEvent({
    required this.sequence,
    required this.timestamp,
    required this.event,
  });

  /// Monotonically increasing 1-based sequence number.
  final int sequence;

  /// UTC timestamp when the event was recorded.
  final DateTime timestamp;

  /// The recorded event instance.
  final E event;

  @override
  String toString() => '#$sequence [${timestamp.toIso8601String()}] $event';
}

/// Fixed-size circular buffer storing the most recent [capacity] events.
class EventRingBuffer<E> {
  EventRingBuffer({
    this.capacity = 64,
    DateTime Function()? clock,
  })  : assert(capacity > 0, 'EventRingBuffer capacity must be > 0'),
        _clock = clock ?? _defaultClock,
        _buffer = List<RecordedEvent<E>?>.filled(capacity, null) {
    if (capacity <= 0) {
      throw ArgumentError.value(capacity, 'capacity', 'must be greater than 0');
    }
  }

  static DateTime _defaultClock() => DateTime.now().toUtc();

  final int capacity;
  final DateTime Function() _clock;
  final List<RecordedEvent<E>?> _buffer;

  int _writeIndex = 0;
  int _count = 0;
  int _sequence = 0;

  /// Number of events currently retained in the buffer (`<= capacity`).
  int get length => _count;

  /// Total number of events recorded since creation or last [clear].
  int get totalRecorded => _sequence;

  bool get isEmpty => _count == 0;
  bool get isFull => _count == capacity;

  /// Records [event] in O(1) time, overwriting the oldest entry when full.
  RecordedEvent<E> record(E event) {
    _sequence++;
    final entry = RecordedEvent<E>(
      sequence: _sequence,
      timestamp: _clock(),
      event: event,
    );
    _buffer[_writeIndex] = entry;
    _writeIndex = (_writeIndex + 1) % capacity;
    if (_count < capacity) {
      _count++;
    }
    return entry;
  }

  /// Returns an unmodifiable snapshot of retained events in chronological order
  /// (oldest retained event first, newest last).
  List<RecordedEvent<E>> snapshot() {
    if (_count == 0) {
      return const [];
    }
    final result = <RecordedEvent<E>>[];
    final startIndex = _count < capacity ? 0 : _writeIndex;
    for (int i = 0; i < _count; i++) {
      final entry = _buffer[(startIndex + i) % capacity];
      if (entry != null) {
        result.add(entry);
      }
    }
    return List<RecordedEvent<E>>.unmodifiable(result);
  }

  /// Clears all retained events and resets the sequence counter.
  void clear() {
    for (int i = 0; i < capacity; i++) {
      _buffer[i] = null;
    }
    _writeIndex = 0;
    _count = 0;
    _sequence = 0;
  }

  /// Formats retained events into a human-readable log for bug reports / replay.
  String debugDump({String? label}) {
    final entries = snapshot();
    final header = label == null
        ? 'EventRingBuffer(retained=${entries.length}/$capacity, total=$_sequence)'
        : '$label (retained=${entries.length}/$capacity, total=$_sequence)';
    if (entries.isEmpty) {
      return '$header\n  <empty>';
    }
    final buf = StringBuffer(header);
    for (final entry in entries) {
      buf
        ..writeln()
        ..write('  ')
        ..write(entry.toString());
    }
    return buf.toString();
  }
}
