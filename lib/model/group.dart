import 'package:billin/model/receipt.dart';

class GroupMember {
  final String id;
  final String name;
  final String role;
  final int colorIndex;
  final String? avatarUrl;

  const GroupMember({
    required this.id,
    required this.name,
    required this.role,
    required this.colorIndex,
    this.avatarUrl,
  });

  bool get isHost => role == 'host';

  factory GroupMember.fromJson(Map<String, dynamic> json) {
    final rawAvatar = json['avatar_url']?.toString().trim();
    return GroupMember(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      role: json['role']?.toString() ?? 'member',
      colorIndex: int.tryParse(json['color_index']?.toString() ?? '') ?? 0,
      avatarUrl: (rawAvatar != null && rawAvatar.isNotEmpty)
          ? rawAvatar
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role,
        'color_index': colorIndex,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
      };
}

class MemberShare {
  final int itemCount;
  final double subtotal;
  final int tax;
  final int service;
  final int discount;
  final int total;

  const MemberShare({
    required this.itemCount,
    required this.subtotal,
    required this.tax,
    required this.service,
    required this.discount,
    required this.total,
  });
}

class GroupData {
  final String token;
  final String joinUrl;
  final int revision;
  final String status;
  final ReceiptData receipt;
  final List<GroupMember> members;
  final Map<int, Set<String>> assignments;

  /// Units each member takes for an item. Missing entries mean an equal split.
  final Map<int, Map<String, num>> portions;

  bool get isClosed => status == 'closed';

  const GroupData({
    required this.token,
    required this.joinUrl,
    required this.revision,
    this.status = 'active',
    required this.receipt,
    required this.members,
    required this.assignments,
    this.portions = const {},
  });

  factory GroupData.fromJson(Map<String, dynamic> json) {
    final rawReceipt = json['receipt'];
    final receipt = rawReceipt is Map
        ? ReceiptData.fromJson(Map<String, dynamic>.from(rawReceipt))
        : ReceiptData.demo();

    final members = <GroupMember>[];
    final rawMembers = json['members'];
    if (rawMembers is List) {
      for (final member in rawMembers) {
        if (member is Map) {
          members.add(GroupMember.fromJson(Map<String, dynamic>.from(member)));
        }
      }
    }

    final assignments = <int, Set<String>>{};
    final rawAssignments = json['assignments'];
    if (rawAssignments is Map) {
      rawAssignments.forEach((key, value) {
        final index = int.tryParse(key.toString());
        if (index == null || value is! List) {
          return;
        }
        assignments[index] = value.map((item) => item.toString()).toSet();
      });
    }

    final portions = <int, Map<String, num>>{};
    final rawPortions = json['portions'];
    if (rawPortions is Map) {
      rawPortions.forEach((key, value) {
        final index = int.tryParse(key.toString());
        if (index == null || value is! Map) {
          return;
        }
        final units = <String, num>{};
        value.forEach((memberId, unitCount) {
          final parsed = num.tryParse(unitCount?.toString() ?? '');
          if (parsed != null && parsed > 0) {
            units[memberId.toString()] = parsed;
          }
        });
        if (units.isNotEmpty) {
          portions[index] = units;
        }
      });
    }

    return GroupData(
      token: json['token']?.toString() ?? '',
      joinUrl: json['join_url']?.toString() ?? '',
      revision: int.tryParse(json['revision']?.toString() ?? '') ?? 0,
      status: json['status']?.toString() ?? 'active',
      receipt: receipt,
      members: members,
      assignments: assignments,
      portions: portions,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'token': token,
      'join_url': joinUrl,
      'revision': revision,
      'status': status,
      'receipt': receipt.toJson(),
      'members': members.map((m) => m.toJson()).toList(),
      'assignments': {
        for (final entry in assignments.entries)
          entry.key.toString(): entry.value.toList(),
      },
      'portions': {
        for (final entry in portions.entries)
          entry.key.toString(): entry.value,
      },
    };
  }

  /// Used while the backend is unreachable so the split page stays usable in
  /// local-only mode.
  factory GroupData.local(
    ReceiptData receipt, {
    String hostName = 'Melissa',
    String? hostAvatarUrl,
  }) {
    final host = GroupMember(
      id: 'local-host',
      name: hostName,
      role: 'host',
      colorIndex: 0,
      avatarUrl: hostAvatarUrl,
    );

    return GroupData(
      token: '',
      joinUrl: '',
      revision: 0,
      receipt: receipt,
      members: [host],
      assignments: {},
    );
  }

  GroupMember? memberById(String? id) {
    if (id == null) {
      return null;
    }
    for (final member in members) {
      if (member.id == id) {
        return member;
      }
    }
    return null;
  }

  GroupMember? get host {
    for (final member in members) {
      if (member.isHost) {
        return member;
      }
    }
    return null;
  }

  Set<int> selectedIndexes(String memberId) {
    final selected = <int>{};
    assignments.forEach((index, memberIds) {
      if (memberIds.contains(memberId)) {
        selected.add(index);
      }
    });
    return selected;
  }

  List<GroupMember> assigneesFor(int index) {
    final memberIds = assignments[index] ?? const <String>{};
    return members.where((member) => memberIds.contains(member.id)).toList();
  }

  /// Portions for [index], limited to members still assigned to the item.
  Map<String, num> activePortionsFor(int index) {
    final stored = portions[index];
    if (stored == null || stored.isEmpty) {
      return const {};
    }

    final memberIds = assignments[index] ?? const <String>{};
    final active = <String, num>{};
    stored.forEach((memberId, units) {
      if (memberIds.contains(memberId) && units > 0) {
        active[memberId] = units;
      }
    });
    return active;
  }

  /// How many units [memberId] takes from the item, defaulting to an equal
  /// split while no portions have been saved.
  num unitsFor(int index, String memberId) {
    final memberIds = assignments[index] ?? const <String>{};
    if (!memberIds.contains(memberId)) {
      return 0;
    }

    final active = activePortionsFor(index);
    if (active.isNotEmpty) {
      return active[memberId] ?? 0;
    }

    return memberIds.isEmpty ? 0 : receipt.items[index].qty / memberIds.length;
  }

  num totalUnitsFor(int index) {
    final active = activePortionsFor(index);
    if (active.isNotEmpty) {
      return active.values.fold<num>(0, (sum, units) => sum + units);
    }
    return receipt.items[index].qty;
  }

  int get allItemsSubtotal =>
      receipt.items.fold(0, (sum, item) => sum + item.total);

  double itemSubtotalFor(String memberId) {
    var subtotal = 0.0;
    for (var index = 0; index < receipt.items.length; index++) {
      final memberIds = assignments[index] ?? const <String>{};
      if (!memberIds.contains(memberId) || memberIds.isEmpty) {
        continue;
      }

      final active = activePortionsFor(index);
      if (active.isNotEmpty) {
        final totalUnits = active.values.fold<num>(
          0,
          (sum, units) => sum + units,
        );
        final units = active[memberId] ?? 0;
        if (totalUnits > 0 && units > 0) {
          subtotal += receipt.items[index].total * units / totalUnits;
        }
      } else {
        subtotal += receipt.items[index].total / memberIds.length;
      }
    }
    return subtotal;
  }

  MemberShare shareFor(String memberId) {
    final subtotal = itemSubtotalFor(memberId);
    final ratio = allItemsSubtotal == 0 ? 0.0 : subtotal / allItemsSubtotal;
    final tax = (receipt.tax * ratio).round();
    final service = (receipt.serviceCharge * ratio).round();
    final discount = (receipt.discounts * ratio).round();
    final total = (subtotal + tax + service - discount).round();

    return MemberShare(
      itemCount: selectedIndexes(memberId).length,
      subtotal: subtotal,
      tax: tax,
      service: service,
      discount: discount,
      total: total,
    );
  }

  GroupData copyWith({
    ReceiptData? receipt,
    List<GroupMember>? members,
    Map<int, Set<String>>? assignments,
    Map<int, Map<String, num>>? portions,
    int? revision,
    String? status,
  }) {
    return GroupData(
      token: token,
      joinUrl: joinUrl,
      revision: revision ?? this.revision,
      status: status ?? this.status,
      receipt: receipt ?? this.receipt,
      members: members ?? this.members,
      assignments: assignments ?? this.assignments,
      portions: portions ?? this.portions,
    );
  }

  /// Replaces [receipt] and remaps item assignments by [ReceiptItem.id] so
  /// surviving items keep their assignees even when other items are deleted.
  GroupData withReceipt(ReceiptData nextReceipt) {
    final assigneesByItemId = <int, Set<String>>{};
    final portionsByItemId = <int, Map<String, num>>{};
    final qtyByItemId = <int, num>{};
    for (var i = 0; i < receipt.items.length; i++) {
      final item = receipt.items[i];
      final assignees = assignments[i];
      if (assignees != null && assignees.isNotEmpty) {
        assigneesByItemId[item.id] = Set<String>.from(assignees);
      }
      final itemPortions = portions[i];
      if (itemPortions != null && itemPortions.isNotEmpty) {
        portionsByItemId[item.id] = Map<String, num>.from(itemPortions);
      }
      qtyByItemId[item.id] = item.qty;
    }

    final remapped = <int, Set<String>>{};
    final remappedPortions = <int, Map<String, num>>{};
    for (var i = 0; i < nextReceipt.items.length; i++) {
      final item = nextReceipt.items[i];
      final assignees = assigneesByItemId[item.id];
      if (assignees == null || assignees.isEmpty) {
        continue;
      }

      remapped[i] = Set<String>.from(assignees);

      // Portions only stay valid while the item quantity is unchanged.
      final stored = portionsByItemId[item.id];
      final oldQty = qtyByItemId[item.id];
      if (stored != null &&
          oldQty != null &&
          (oldQty - item.qty).abs() <= 0.001) {
        remappedPortions[i] = Map<String, num>.from(stored);
      }
    }

    return copyWith(
      receipt: nextReceipt,
      assignments: remapped,
      portions: remappedPortions,
    );
  }

  GroupData withAssignments(String memberId, Set<int> indexes) {
    final next = <int, Set<String>>{};

    assignments.forEach((index, memberIds) {
      final copy = Set<String>.from(memberIds)..remove(memberId);
      if (copy.isNotEmpty) {
        next[index] = copy;
      }
    });

    for (final index in indexes) {
      next.putIfAbsent(index, () => <String>{}).add(memberId);
    }

    final changed = <int>{};
    for (final index in {...assignments.keys, ...next.keys}) {
      final before = assignments[index] ?? const <String>{};
      final after = next[index] ?? const <String>{};
      if (before.length != after.length || !before.containsAll(after)) {
        changed.add(index);
      }
    }

    final nextPortions = Map<int, Map<String, num>>.from(portions);
    for (final index in changed) {
      nextPortions.remove(index);
    }

    return copyWith(assignments: next, portions: nextPortions);
  }

  GroupData withPortions(int index, Map<String, num> units) {
    final cleaned = <String, num>{};
    units.forEach((memberId, unitCount) {
      if (unitCount > 0) {
        cleaned[memberId] = unitCount;
      }
    });

    final nextPortions = Map<int, Map<String, num>>.from(portions);
    final nextAssignments = Map<int, Set<String>>.from(assignments);
    if (cleaned.isEmpty) {
      nextPortions.remove(index);
      nextAssignments.remove(index);
    } else {
      nextPortions[index] = cleaned;
      nextAssignments[index] = cleaned.keys.toSet();
    }

    return copyWith(assignments: nextAssignments, portions: nextPortions);
  }
}

/// Formats a unit count without trailing zeros, e.g. `6` or `1.25`.
String formatPortion(num value) {
  if (value == value.roundToDouble()) {
    return value.round().toString();
  }
  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// How an item should be presented in the split list.
enum ItemSplitBadge {
  /// Nobody or a single person is assigned; no header is shown.
  solo,

  /// One unit per assignee (quantity equals the number of assignees).
  each,

  /// The quantity does not match the assignee count, so the portions are
  /// shared and each person's exact amount is unknown.
  shared,
}

ItemSplitBadge splitBadgeFor(int assigneeCount, num quantity) {
  if (assigneeCount <= 1) {
    return ItemSplitBadge.solo;
  }
  if (quantity == assigneeCount) {
    return ItemSplitBadge.each;
  }
  return ItemSplitBadge.shared;
}
