import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../features/parent_home/session_store.dart';
import 'activity_collector.dart';
import 'app_policy_bridge.dart';
import 'collection_bridge.dart';

class CollectionRunner {
  CollectionRunner({
    required this.base,
    required this.childId,
    required this.session,
    required this.bridge,
    required this.collector,
    required this.client,
    this.appPolicy,
  });

  final String base, childId;
  final SessionStore session;
  final CollectionBridge bridge;
  final ActivityCollector collector;
  final http.Client client;
  final AppPolicyBridge? appPolicy;

  Future<bool> run() async {
    try {
      final status = await bridge.status();
      final pending = status['withdrawalPending'] == true;
      if (!pending && status['enabled'] != true) return true;
      final raw = await session.read();
      if (raw == null) return false;
      final saved = jsonDecode(raw);
      if (saved is! Map ||
          saved['token'] is! String ||
          saved['device'] is! String ||
          (saved['token'] as String).isEmpty ||
          (saved['device'] as String).isEmpty) {
        return false;
      }
      final token = saved['token'] as String;
      if (CollectionBridge.scopeFor(base, childId, saved['device'] as String) !=
          bridge.scope) {
        return false;
      }
      if (pending) {
        await appPolicy?.clear();
        final result = await bridge.sendWithdrawal(token);
        return result == 'ACKNOWLEDGED' || result == 'NO_PENDING';
      }
      final epoch = status['epoch'];
      if (epoch is! String || epoch.isEmpty) return false;
      final uri = Uri.tryParse(base);
      if (uri == null ||
          !uri.hasAuthority ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          !(uri.scheme == 'https' || (kDebugMode && uri.scheme == 'http'))) {
        return false;
      }
      Future<bool> collectOffline() async {
        if (saved['id'] == childId) {
          await collector.collect(
            deviceId: bridge.scope,
            consentVersion: 'v1',
            epoch: epoch,
            enqueue: bridge.enqueue,
          );
        }
        return false;
      }

      final http.Response response;
      try {
        response = await client
            .get(
              uri.resolve('/v1/me'),
              headers: {'authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 15));
      } on http.ClientException {
        return await collectOffline();
      } on TimeoutException {
        return await collectOffline();
      }
      if (response.statusCode == 429 || response.statusCode >= 500) {
        return await collectOffline();
      }
      if (response.statusCode != 200) return false;
      final elapsed = Stopwatch()..start();
      final profile = jsonDecode(utf8.decode(response.bodyBytes));
      if (profile is! Map ||
          profile['id'] != childId ||
          profile['role'] != 'child') {
        return false;
      }
      if (profile['family'] is! Map ||
          profile['scopes'] is! List ||
          !(profile['scopes'] as List).contains('usage')) {
        await bridge.disable(epoch);
        await appPolicy?.clear();
        return true;
      }
      var policySynced = true;
      if (appPolicy != null) {
        try {
          final policies = await client
              .get(
                uri.resolve('/v1/me/app-policies'),
                headers: {'authorization': 'Bearer $token'},
              )
              .timeout(const Duration(seconds: 15));
          if (policies.statusCode == 200) {
            final body = jsonDecode(utf8.decode(policies.bodyBytes));
            if (body is Map && body['policies'] is List) {
              final result = await appPolicy!.apply(
                body['policies'] as List,
                scope: bridge.scope,
                epoch: epoch,
              );
              final failures = result['releaseFailures'];
              policySynced = failures is List && failures.isEmpty;
            } else {
              policySynced = false;
            }
          } else {
            policySynced = false;
          }
        } catch (_) {
          policySynced = false;
        }
      }
      final firstSend = await bridge.send(token);
      if (firstSend == 'REVOKED') return true;
      if (firstSend == 'CONSENT_REQUIRED') {
        await bridge.disable(epoch);
        await appPolicy?.clear();
        return true;
      }
      if (firstSend == 'RETRY') return await collectOffline();
      if (firstSend != 'SENT' && firstSend != 'REJECTED') return false;
      await collector.collect(
        deviceId: bridge.scope,
        consentVersion: 'v1',
        epoch: epoch,
        enqueue: bridge.enqueue,
        latestUtcMs: profile['serverTimeUtcMs'] is int
            ? (profile['serverTimeUtcMs'] as int) + elapsed.elapsedMilliseconds
            : null,
      );
      final sent = await bridge.send(token);
      if (sent == 'CONSENT_REQUIRED') {
        await bridge.disable(epoch);
        await appPolicy?.clear();
        return true;
      }
      return (sent == 'SENT' || sent == 'REVOKED') && policySynced;
    } catch (_) {
      return false;
    }
  }
}
