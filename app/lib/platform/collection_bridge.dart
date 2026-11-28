import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'activity_collector.dart';

class CollectionBridge {
  static String scopeFor(String base, String child, String device) => sha256
      .convert(
        utf8.encode(jsonEncode([Uri.base.resolve(base).origin, child, device])),
      )
      .toString();
  CollectionBridge(
    this.base,
    this.childId, {
    required this.scope,
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel('icare/collection');

  final String base, childId, scope;
  final MethodChannel _channel;

  Future<T> _call<T>(
    String method, [
    Map<String, Object> args = const {},
  ]) async {
    final result = await _channel.invokeMethod<T>(method, {
      'base': base,
      'childId': childId,
      'scope': scope,
      ...args,
    });
    if (result == null) throw StateError('missing collection result');
    return result;
  }

  Future<String> enable() => _call('enable');
  Future<bool> disable(String epoch) => _call('disable', {'epoch': epoch});
  Future<bool> schedule() => _call('schedule');
  Future<Map<Object?, Object?>> status() => _call('status');
  Future<String> withdraw() => _call('withdraw');
  Future<String> send(String token) => _call('send', {'token': token});
  Future<String> sendWithdrawal(String token) =>
      _call('sendWithdrawal', {'token': token});

  Future<EnqueueResult> enqueue(
    String epoch,
    Map<String, dynamic> batch,
  ) async {
    final batchId = batch['batchId'];
    if (batchId is! String || batchId.isEmpty) {
      throw ArgumentError('missing batch ID');
    }
    final result = await _call<String>('enqueue', {
      'epoch': epoch,
      'batchId': batchId,
      'payload': jsonEncode(batch),
    });
    return switch (result) {
      'queued' => EnqueueResult.queued,
      'duplicate' => EnqueueResult.duplicate,
      'disabled' => EnqueueResult.disabled,
      _ => throw StateError('invalid enqueue result'),
    };
  }
}
