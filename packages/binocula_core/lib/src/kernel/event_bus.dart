/// The typed event bus (KIT-1.0.md section 5, design section 5.1).
///
/// Publishing is synchronous into the Core: the payload is validated by the
/// caller (the Kernel) and written to the ledger before this bus sees it.
/// Delivery to subscribers is asynchronous, on one FIFO queue per feature,
/// in publication order, so a slow feature never delays another or the
/// session. A watchdog times each handler: over [slowMs] is logged; over
/// [cancelMs] the handler's result is abandoned, the feature is notified
/// through [onCancelled], and three cancellations disable the feature.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

/// A delivered event: the envelope the bus hands to handlers. Implements the
/// Kit's [EventEnvelope] so features can read the ledger position and time.
final class BusEvent extends KitEvent implements EventEnvelope {
  /// Creates an event of [type] with a schema-shaped [payload].
  BusEvent(
    super.type,
    this.payload, {
    required this.seq,
    required this.source,
    required this.tsWall,
    this.sessionId,
  });

  @override
  final int seq;

  @override
  final Map<String, Object?> payload;

  @override
  final String source;

  @override
  final String tsWall;

  @override
  final String? sessionId;

  @override
  Map<String, Object?> toJson() => payload;
}

/// Per-subscriber watchdog outcomes reported by the bus.
enum HandlerOutcome {
  /// Finished under [EventBus.slowMs].
  ok,

  /// Finished between [EventBus.slowMs] and [EventBus.cancelMs].
  slow,

  /// Did not finish within [EventBus.cancelMs]; its result was abandoned.
  cancelled,

  /// Threw.
  threw,
}

/// A handler registered by a feature.
typedef EventHandler = FutureOr<void> Function(KitEvent event);

/// The bus.
final class EventBus {
  /// Creates a bus. [onOutcome] is told about every slow, cancelled or
  /// throwing handler so the Kernel can log and apply the disable rule.
  EventBus({
    required this.clock,
    required void Function(String featureId, EventType type,
            HandlerOutcome outcome, int elapsedMs, Object? error)
        onOutcome,
    this.slowMs = 50,
    this.cancelMs = 500,
  }) : _onOutcome = onOutcome;

  /// Clock used for timing handlers.
  final KitClock clock;

  /// Threshold after which a handler is logged as slow.
  final int slowMs;

  /// Threshold after which a handler is cancelled.
  final int cancelMs;

  final void Function(String, EventType, HandlerOutcome, int, Object?)
      _onOutcome;
  final Map<String, _FeatureQueue> _queues = <String, _FeatureQueue>{};
  final Map<EventType, List<_Subscription>> _subs =
      <EventType, List<_Subscription>>{};

  /// Registers [handler] for [type] on behalf of [featureId].
  void subscribe(String featureId, EventType type, EventHandler handler) {
    _subs
        .putIfAbsent(type, () => <_Subscription>[])
        .add(_Subscription(featureId, handler));
    _queues.putIfAbsent(featureId, _FeatureQueue.new);
  }

  /// Removes every subscription of [featureId] and drops its queued events.
  void unsubscribeAll(String featureId) {
    for (final list in _subs.values) {
      list.removeWhere((s) => s.featureId == featureId);
    }
    _queues.remove(featureId)?.clear();
  }

  /// Number of subscriptions of [featureId].
  int subscriptionCount(String featureId) => _subs.values
      .fold(0, (n, l) => n + l.where((s) => s.featureId == featureId).length);

  /// Enqueues [event] to every subscriber. Returns immediately.
  void publish(BusEvent event) {
    final subs = _subs[event.type];
    if (subs == null) return;
    for (final s in List<_Subscription>.of(subs)) {
      final q = _queues[s.featureId];
      if (q == null) continue;
      q.add(() => _run(s, event));
    }
  }

  /// Completes when every queue is idle. For tests and shutdown.
  Future<void> drain() async {
    while (_queues.values.any((q) => q.busy)) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> _run(_Subscription s, BusEvent event) async {
    final start = clock.monotonicMs();
    final sw = Stopwatch()..start();
    try {
      final result = s.handler(event);
      if (result is Future<void>) {
        await result.timeout(Duration(milliseconds: cancelMs));
      }
      final elapsed = _elapsed(start, sw);
      _onOutcome(
          s.featureId,
          event.type,
          elapsed > slowMs ? HandlerOutcome.slow : HandlerOutcome.ok,
          elapsed,
          null);
    } on TimeoutException {
      _onOutcome(s.featureId, event.type, HandlerOutcome.cancelled,
          _elapsed(start, sw), null);
    } catch (e) {
      _onOutcome(s.featureId, event.type, HandlerOutcome.threw,
          _elapsed(start, sw), e);
    }
  }

  /// Uses the injected clock when it moved (fake clocks in tests), else the
  /// real stopwatch.
  int _elapsed(int start, Stopwatch sw) {
    final byClock = clock.monotonicMs() - start;
    return byClock > 0 ? byClock : sw.elapsedMilliseconds;
  }
}

final class _Subscription {
  _Subscription(this.featureId, this.handler);
  final String featureId;
  final EventHandler handler;
}

/// A FIFO of asynchronous jobs run one at a time.
final class _FeatureQueue {
  final List<Future<void> Function()> _jobs = <Future<void> Function()>[];
  bool busy = false;

  void add(Future<void> Function() job) {
    _jobs.add(job);
    if (!busy) unawaited(_pump());
  }

  void clear() => _jobs.clear();

  Future<void> _pump() async {
    busy = true;
    while (_jobs.isNotEmpty) {
      final job = _jobs.removeAt(0);
      await job();
    }
    busy = false;
  }
}
