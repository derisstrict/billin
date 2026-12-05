import 'dart:convert';

import 'package:billin/model/group.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted snapshot of an ongoing (unsaved) split bill session so the user
/// can leave [SplitPage] (e.g. back to [HasilScan] or [BerandaPage]) and
/// resume without losing progress.
class ActiveSplitSession {
  final String? token;
  final String? memberId;
  final GroupData group;
  final DateTime updatedAt;

  const ActiveSplitSession({
    required this.token,
    required this.memberId,
    required this.group,
    required this.updatedAt,
  });

  bool get isLocal => token == null || token!.isEmpty;

  factory ActiveSplitSession.fromJson(Map<String, dynamic> json) {
    final rawGroup = json['group'];
    final group = rawGroup is Map
        ? GroupData.fromJson(Map<String, dynamic>.from(rawGroup))
        : GroupData.local(GroupData.fromJson(const {}).receipt);
    final rawToken = json['token']?.toString();
    return ActiveSplitSession(
      token: (rawToken == null || rawToken.isEmpty) ? null : rawToken,
      memberId: json['member_id']?.toString(),
      group: group,
      updatedAt:
          DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'member_id': memberId,
        'group': group.toJson(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

class ActiveSplitSessionService {
  static const String _prefsKey = 'billin_active_split_session';

  static final ValueNotifier<ActiveSplitSession?> notifier =
      ValueNotifier<ActiveSplitSession?>(null);

  static Future<ActiveSplitSession?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) {
      notifier.value = null;
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final session = ActiveSplitSession.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        if (session.group.isClosed) {
          await clear();
          return null;
        }
        notifier.value = session;
        return session;
      }
    } catch (_) {
      await clear();
    }
    return null;
  }

  static Future<void> save({
    required String? token,
    required String? memberId,
    required GroupData group,
  }) async {
    if (group.isClosed) {
      await clear();
      return;
    }
    final session = ActiveSplitSession(
      token: (token == null || token.isEmpty) ? null : token,
      memberId: memberId,
      group: group,
      updatedAt: DateTime.now(),
    );
    notifier.value = session;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(session.toJson()));
  }

  static Future<void> clear() async {
    notifier.value = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }
}
