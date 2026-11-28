import 'package:flutter/foundation.dart';

import 'community_connection.dart';

class ParentData extends ChangeNotifier {
  ParentData(
    this.connection, {
    DateTime Function()? clock,
    this.source = 'live',
  }) : assert(source == 'live' || source == 'synthetic'),
       _clock = clock ?? DateTime.now;

  final CommunityConnection connection;
  final String source;
  final DateTime Function() _clock;
  List<String> children = [];
  Map<String, String> childNames = {};
  String? childId;
  Map<String, dynamic>? report;
  List<Map<String, dynamic>> usage = [];
  List<Map<String, dynamic>> evidenceUsage = [];
  List<Map<String, dynamic>> goals = [];
  Object? error;
  bool loading = false;
  bool _disposed = false;
  int _generation = 0;

  Future<void> refresh({String? selectedChild}) async {
    final generation = ++_generation;
    loading = true;
    error = null;
    report = null;
    usage = [];
    evidenceUsage = [];
    goals = [];
    notifyListeners();
    try {
      final me = await connection.get('me');
      if (me['role'] != 'parent') throw StateError('부모 계정이 필요해요.');
      final entries = (me['children'] as List).cast<Map<String, dynamic>>();
      final found = entries.map((child) => child['id'] as String).toList();
      final names = <String, String>{
        for (final child in entries)
          if (child['displayName'] is String &&
              (child['displayName'] as String).isNotEmpty)
            child['id'] as String: child['displayName'] as String,
      };
      final chosen = found.contains(selectedChild ?? childId)
          ? selectedChild ?? childId
          : found.isEmpty
          ? null
          : found.first;
      Map<String, dynamic>? nextReport;
      List<Map<String, dynamic>> nextUsage = [];
      List<Map<String, dynamic>> nextEvidence = [];
      if (chosen != null) {
        final encoded = Uri.encodeComponent(chosen);
        nextReport = await connection.get(
          'children/$encoded/reports/latest?source=$source',
        );
        final today = _clock();
        String date(DateTime d) =>
            '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        final from = date(today.subtract(const Duration(days: 6)));
        final to = date(today);
        final result = await connection.get(
          'children/$encoded/usage?source=$source&from=$from&to=$to',
        );
        nextUsage = (result['usage'] as List).cast<Map<String, dynamic>>();
        nextEvidence = nextUsage;
        final period = nextReport['period'];
        if (period is Map &&
            period['from'] is String &&
            period['to'] is String &&
            (period['from'] != from || period['to'] != to)) {
          final query = Uri(
            queryParameters: {
              'source': source,
              'from': period['from'] as String,
              'to': period['to'] as String,
            },
          ).query;
          final evidence = await connection.get(
            'children/$encoded/usage?$query',
          );
          nextEvidence = (evidence['usage'] as List)
              .cast<Map<String, dynamic>>();
        }
      }
      if (_disposed || generation != _generation) return;
      children = found;
      childNames = names;
      childId = chosen;
      report = nextReport;
      usage = nextUsage;
      evidenceUsage = nextEvidence;
    } catch (e) {
      if (_disposed || generation != _generation) return;
      error = e;
    } finally {
      if (!_disposed && generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadGoals() async {
    final child = childId;
    if (child == null) return;
    final generation = _generation;
    final result = await connection.get(
      'children/${Uri.encodeComponent(child)}/usage-goals',
    );
    if (_disposed || generation != _generation || child != childId) return;
    goals = (result['goals'] as List).cast<Map<String, dynamic>>();
    notifyListeners();
  }

  Future<void> saveGoal({required int minutes, String appKey = ''}) async {
    final child = childId;
    if (child == null) throw StateError('연결된 자녀가 없어요.');
    if (minutes < 0 || minutes > 1440) {
      throw ArgumentError('목표는 0분부터 1440분까지 설정할 수 있어요.');
    }
    final generation = _generation;
    await connection.put('children/${Uri.encodeComponent(child)}/usage-goals', {
      'appKey': appKey,
      'dailyLimitMs': minutes * 60000,
    });
    if (_disposed || generation != _generation || child != childId) return;
    await loadGoals();
  }

  void clear() {
    _generation++;
    children = [];
    childNames = {};
    childId = null;
    report = null;
    usage = [];
    evidenceUsage = [];
    goals = [];
    error = null;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
