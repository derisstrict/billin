import 'package:billin/model/group.dart';
import 'package:billin/model/receipt.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class HistoryException implements Exception {
  final String message;

  const HistoryException(this.message);

  @override
  String toString() => message;
}

class HistoryService {
  HistoryService({SupabaseClient? client}) : _customClient = client;

  final SupabaseClient? _customClient;

  SupabaseClient get _client => _customClient ?? Supabase.instance.client;

  /// Saves [group] to Supabase across `history`, `anggota`, `item`, and `detail_pembelian`.
  ///
  /// Returns the created `id_history`.
  Future<dynamic> saveSplitBill(GroupData group) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const HistoryException(
        'Silakan login terlebih dahulu untuk menyimpan split bill.',
      );
    }

    final receipt = group.receipt;
    final parsedDate = DateTime.tryParse(receipt.date);
    final tanggal = parsedDate != null
        ? parsedDate.toIso8601String()
        : DateTime.now().toIso8601String();

    try {
      final historyRow = await _client
          .from('history')
          .insert({
            'id_user': userId,
            'judul_tagihan': receipt.merchantName.trim().isEmpty
                ? 'Split Bill'
                : receipt.merchantName.trim(),
            'pajak': receipt.tax,
            'diskon': receipt.discounts,
            'biaya_layanan': receipt.serviceCharge,
            'tanggal': tanggal,
          })
          .select('id_history')
          .single();

      final historyId = historyRow['id_history'];

      final memberIdMap = <String, dynamic>{};
      if (group.members.isNotEmpty) {
        final orderedMembers = [
          ...group.members.where((m) => m.isHost),
          ...group.members.where((m) => !m.isHost),
        ];
        final anggotaPayload = orderedMembers
            .map(
              (member) => {
                'id_history': historyId,
                'nama_anggota': member.name,
                'status_tagihan': 'belum_lunas',
              },
            )
            .toList();

        final insertedMembers = await _client
            .from('anggota')
            .insert(anggotaPayload)
            .select('id_anggota');

        for (var i = 0; i < orderedMembers.length; i++) {
          memberIdMap[orderedMembers[i].id] = insertedMembers[i]['id_anggota'];
        }
      }

      final itemIdByIndex = <int, dynamic>{};
      if (receipt.items.isNotEmpty) {
        final itemPayload = receipt.items
            .map(
              (item) => {
                'id_history': historyId,
                'nama_item': item.name,
                'jumlah_beli': _toJsonNum(item.qty),
                'harga_satuan': item.price,
              },
            )
            .toList();

        final insertedItems = await _client
            .from('item')
            .insert(itemPayload)
            .select('id_item');

        for (var i = 0; i < receipt.items.length; i++) {
          itemIdByIndex[i] = insertedItems[i]['id_item'];
        }
      }

      final membeliPayload = <Map<String, dynamic>>[];
      for (var i = 0; i < receipt.items.length; i++) {
        final itemId = itemIdByIndex[i];
        if (itemId == null) continue;

        for (final member in group.assigneesFor(i)) {
          final anggotaId = memberIdMap[member.id];
          if (anggotaId == null) continue;

          final units = group.unitsFor(i, member.id);
          if (units <= 0) continue;

          membeliPayload.add({
            'id_anggota': anggotaId,
            'id_item': itemId,
            'jumlah_porsi': _toJsonNum(units),
          });
        }
      }

      if (membeliPayload.isNotEmpty) {
        await _client.from('detail_pembelian').insert(membeliPayload);
      }

      return historyId;
    } on PostgrestException catch (error) {
      throw HistoryException('Gagal menyimpan ke Supabase: ${error.message}');
    } catch (error) {
      if (error is HistoryException) rethrow;
      throw const HistoryException(
        'Terjadi kesalahan saat menyimpan split bill.',
      );
    }
  }

  /// Fetches a saved split bill by [historyId] from Supabase across `history`,
  /// `anggota`, `item`, and `detail_pembelian`.
  Future<GroupData> fetchSplitBill(dynamic historyId) async {
    try {
      final row = await _client
          .from('history')
          .select(
            '*, anggota(id_anggota, nama_anggota, status_tagihan), '
            'item(id_item, nama_item, jumlah_beli, harga_satuan, '
            'detail_pembelian(id_anggota, jumlah_porsi))',
          )
          .eq('id_history', historyId)
          .order('id_anggota', referencedTable: 'anggota', ascending: true)
          .single();

      final rawMembers = row['anggota'] as List? ?? const [];
      final members = <GroupMember>[];
      for (var i = 0; i < rawMembers.length; i++) {
        final rawMember = rawMembers[i];
        if (rawMember is! Map) continue;
        final id = rawMember['id_anggota']?.toString() ?? '';
        if (id.isEmpty) continue;
        final rawName = (rawMember['nama_anggota'] as String?)?.trim() ?? '';
        members.add(
          GroupMember(
            id: id,
            name: rawName.isEmpty ? 'Anggota' : rawName,
            role: members.isEmpty ? 'host' : 'member',
            colorIndex: members.length,
          ),
        );
      }

      final rawItems = row['item'] as List? ?? const [];
      final items = <ReceiptItem>[];
      final assignments = <int, Set<String>>{};
      final portions = <int, Map<String, num>>{};

      for (final rawItem in rawItems) {
        if (rawItem is! Map) continue;
        final itemIndex = items.length;
        final qty = (rawItem['jumlah_beli'] as num?) ?? 1;
        final price = (rawItem['harga_satuan'] as num?)?.round() ?? 0;
        final itemId =
            int.tryParse(rawItem['id_item']?.toString() ?? '') ??
            (itemIndex + 1);
        final itemName = (rawItem['nama_item'] as String?)?.trim() ?? '';

        items.add(
          ReceiptItem(
            id: itemId,
            name: itemName,
            qty: qty,
            price: price,
            total: (qty * price).round(),
          ),
        );

        final rawDetails = rawItem['detail_pembelian'] as List? ?? const [];
        final assignees = <String>{};
        final itemPortions = <String, num>{};
        for (final rawDetail in rawDetails) {
          if (rawDetail is! Map) continue;
          final anggotaId = rawDetail['id_anggota']?.toString() ?? '';
          final units = rawDetail['jumlah_porsi'] as num?;
          if (anggotaId.isEmpty || units == null || units <= 0) continue;
          assignees.add(anggotaId);
          itemPortions[anggotaId] = units;
        }

        if (assignees.isNotEmpty) {
          assignments[itemIndex] = assignees;
          final equalUnits = qty / assignees.length;
          final isCustom = itemPortions.values.any(
            (u) => (u - equalUnits).abs() > 0.01,
          );
          if (isCustom) {
            portions[itemIndex] = itemPortions;
          }
        }
      }

      final subtotal = items.fold<num>(0, (sum, item) => sum + item.total);
      final tax = (row['pajak'] as num?)?.round() ?? 0;
      final serviceCharge = (row['biaya_layanan'] as num?)?.round() ?? 0;
      final discounts = (row['diskon'] as num?)?.round() ?? 0;
      final grandTotal = (subtotal + tax + serviceCharge - discounts).round();

      final receipt = ReceiptData(
        merchantName: (row['judul_tagihan'] as String?)?.trim() ?? '',
        date: row['tanggal']?.toString() ?? '',
        items: items,
        subtotal: subtotal,
        tax: tax,
        serviceCharge: serviceCharge,
        discounts: discounts,
        grandTotal: grandTotal,
      );

      return GroupData(
        token: '',
        joinUrl: '',
        revision: 0,
        receipt: receipt,
        members: members,
        assignments: assignments,
        portions: portions,
      );
    } on PostgrestException catch (error) {
      throw HistoryException('Gagal memuat rincian riwayat: ${error.message}');
    } catch (error) {
      if (error is HistoryException) rethrow;
      throw const HistoryException(
        'Terjadi kesalahan saat memuat rincian riwayat.',
      );
    }
  }

  static String _savedTokensKey(String userId) =>
      'billin_saved_group_tokens_$userId';

  /// Records [token] as already saved to Supabase for the current user.
  Future<void> markGroupSaved(String token) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || token.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final key = _savedTokensKey(userId);
    final saved = prefs.getStringList(key) ?? const <String>[];
    if (saved.contains(token)) return;
    await prefs.setStringList(key, [...saved, token]);
  }

  /// Saves a closed [group] to Supabase if the user is logged in and this
  /// session token has not already been saved for the current user.
  ///
  /// Returns `true` if a new history record was created.
  Future<bool> saveClosedGroupIfNeeded(GroupData group) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || group.token.isEmpty || !group.isClosed) {
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    final key = _savedTokensKey(userId);
    final saved = prefs.getStringList(key) ?? const <String>[];
    if (saved.contains(group.token)) {
      return false;
    }

    await saveSplitBill(group);
    await prefs.setStringList(key, [...saved, group.token]);
    return true;
  }

  static num _toJsonNum(num value) {
    return value == value.truncate() ? value.toInt() : value;
  }
}
