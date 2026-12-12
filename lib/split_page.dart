import 'dart:async';

import 'package:billin/beranda/beranda_page.dart';
import 'package:billin/common/c_app_bar.dart';
import 'package:billin/common/c_colors.dart';
import 'package:billin/common/currency_formatter.dart';
import 'package:billin/common/member_avatar.dart';
import 'package:billin/common/section_heading.dart';
import 'package:billin/hasil_scan/hasil_scan.dart';
import 'package:billin/list_anggota/list_anggota.dart';
import 'package:billin/main_screen.dart';
import 'package:billin/model/group.dart';
import 'package:billin/model/receipt.dart';
import 'package:billin/service/active_session_service.dart';
import 'package:billin/service/group_service.dart';
import 'package:billin/service/history_service.dart';
import 'package:billin/service/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SplitPage extends StatefulWidget {
  final ReceiptData? receipt;
  final String? groupToken;
  final String? memberId;
  final dynamic historyId;
  final GroupData? initialGroup;
  final bool syncReceiptOnStart;

  const SplitPage({
    super.key,
    this.receipt,
    this.groupToken,
    this.memberId,
    this.historyId,
    this.initialGroup,
    this.syncReceiptOnStart = false,
  });

  @override
  State<SplitPage> createState() => _SplitPageState();
}

class _SplitPageState extends State<SplitPage> {
  final GroupService _service = GroupService();
  final HistoryService _historyService = HistoryService();

  late ReceiptData _fallbackReceipt;
  GroupData? _group;
  String? _token;
  String? _memberId;
  Timer? _pollTimer;
  String _username = '';
  String _email = '';
  String? _avatarUrl;

  int _lastRevision = -1;
  bool _loading = true;
  bool _saving = false;
  bool _savingToSupabase = false;
  bool _historySaved = false;
  bool _isLocalMode = false;
  String? _error;
  String? _connectionError;

  bool get _isHistoryMode => widget.historyId != null;
  bool get _isSessionClosed => _group?.isClosed ?? false;
  bool get _isReadOnly => _isHistoryMode || _isSessionClosed;
  bool get _isHost {
    final group = _group;
    if (group == null) return false;
    if (_isLocalMode) return true;
    return group.memberById(_memberId)?.isHost ?? false;
  }

  @override
  void initState() {
    super.initState();
    _fallbackReceipt = widget.receipt ?? ReceiptData.demo();
    _loadProfile();
    _bootstrap();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    _pollTimer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _connectionError = null;
    });

    try {
      if (_isHistoryMode) {
        final loadedGroup = await _historyService.fetchSplitBill(
          widget.historyId,
        );
        final resolvedMemberId = _resolveHistoryMemberId(loadedGroup);
        final group = (_avatarUrl != null && resolvedMemberId != null)
            ? loadedGroup.copyWith(
                members: [
                  for (final m in loadedGroup.members)
                    if (m.id == resolvedMemberId && m.avatarUrl == null)
                      GroupMember(
                        id: m.id,
                        name: m.name,
                        role: m.role,
                        colorIndex: m.colorIndex,
                        avatarUrl: _avatarUrl,
                      )
                    else
                      m,
                ],
              )
            : loadedGroup;
        if (!mounted) {
          return;
        }
        setState(() {
          _group = group;
          _token = null;
          _memberId = resolvedMemberId;
          _lastRevision = group.revision;
          _loading = false;
          _isLocalMode = false;
        });
        return;
      }

      if (widget.groupToken != null) {
        var group = await _service.fetchGroup(widget.groupToken!);
        final effectiveMemberId = widget.memberId ?? group.host?.id;
        if (widget.syncReceiptOnStart &&
            widget.receipt != null &&
            !group.isClosed &&
            effectiveMemberId != null &&
            (group.memberById(effectiveMemberId)?.isHost ?? false)) {
          group = await _service.updateReceipt(
            token: widget.groupToken!,
            memberId: effectiveMemberId,
            receipt: widget.receipt!,
          );
        }
        if (!mounted) {
          return;
        }
        setState(() {
          _group = group;
          _token = widget.groupToken;
          _memberId = effectiveMemberId;
          _lastRevision = group.revision;
          _loading = false;
          _isLocalMode = false;
        });
        await _persistSession(group);
        if (group.isClosed) {
          await _saveClosedJoinedSession(group);
          return;
        }
      } else if (widget.initialGroup != null &&
          widget.initialGroup!.token.isEmpty) {
        final restored = widget.receipt != null && widget.syncReceiptOnStart
            ? widget.initialGroup!.withReceipt(widget.receipt!)
            : widget.initialGroup!;
        if (!mounted) {
          return;
        }
        setState(() {
          _group = restored;
          _token = null;
          _memberId = widget.memberId ?? restored.host?.id;
          _lastRevision = restored.revision;
          _loading = false;
          _isLocalMode = true;
        });
        await _persistSession(restored);
        return;
      } else {
        final created = await _service.createGroup(
          receipt: _fallbackReceipt,
          hostName: _username,
          hostAvatarUrl: _avatarUrl,
        );
        if (!mounted) {
          return;
        }
        setState(() {
          _group = created.group;
          _token = created.group.token;
          _memberId = created.memberId;
          _lastRevision = created.group.revision;
          _loading = false;
          _isLocalMode = false;
        });
        await _persistSession(created.group);
      }
      _startPolling();
    } on HistoryException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _group = null;
        _loading = false;
        _error = error.message;
      });
    } on GroupException catch (error) {
      _useLocalMode(error.message);
    } catch (_) {
      if (_isHistoryMode) {
        if (!mounted) {
          return;
        }
        setState(() {
          _group = null;
          _loading = false;
          _error = 'Terjadi kesalahan saat memuat rincian riwayat.';
        });
        return;
      }
      _useLocalMode('Terjadi kesalahan saat menghubungi server BillIn.');
    }
  }

  String? _resolveHistoryMemberId(GroupData group) {
    if (widget.memberId != null) {
      return widget.memberId;
    }
    final normalizedUsername = _username.trim().toLowerCase();
    if (normalizedUsername.isNotEmpty) {
      for (final member in group.members) {
        if (member.name.trim().toLowerCase() == normalizedUsername) {
          return member.id;
        }
      }
    }
    return group.host?.id ??
        (group.members.isNotEmpty ? group.members.first.id : null);
  }

  void _useLocalMode(String message) {
    if (!mounted) {
      return;
    }
    final local =
        widget.initialGroup ??
        GroupData.local(
          _fallbackReceipt,
          hostName: _username,
          hostAvatarUrl: _avatarUrl,
        );
    final restored = (widget.syncReceiptOnStart && widget.receipt != null)
        ? local.withReceipt(widget.receipt!)
        : local;
    setState(() {
      _group = restored;
      _token = null;
      _memberId = widget.memberId ?? restored.host?.id;
      _lastRevision = restored.revision;
      _loading = false;
      _isLocalMode = true;
      _error = message;
    });
    _persistSession(restored);
  }

  Future<void> _persistSession(GroupData group) async {
    if (_isHistoryMode) {
      return;
    }
    if (group.isClosed) {
      await ActiveSplitSessionService.clear();
      return;
    }
    await ActiveSplitSessionService.save(
      token: _token,
      memberId: _memberId,
      group: group,
    );
  }

  void _startPolling() {
    _pollTimer?.cancel();
    if (_isLocalMode || _isSessionClosed) {
      return;
    }
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => _refresh(),
    );
  }

  Future<void> _refresh() async {
    final token = _token;
    if (token == null || _saving || _isSessionClosed) {
      return;
    }

    try {
      final group = await _service.fetchGroup(token);
      if (!mounted) {
        return;
      }
      if (group.revision != _lastRevision) {
        final justClosed = !(_group?.isClosed ?? false) && group.isClosed;
        setState(() {
          _group = group;
          _lastRevision = group.revision;
          _connectionError = null;
        });
        await _persistSession(group);
        if (group.isClosed) {
          _pollTimer?.cancel();
          final savedToHistory = await _saveClosedJoinedSession(group);
          if (justClosed && mounted) {
            _showSessionClosedDialog(savedToHistory: savedToHistory);
          }
        }
      } else if (_connectionError != null) {
        setState(() => _connectionError = null);
      }
    } on GroupException catch (error) {
      if (mounted) {
        setState(() => _connectionError = error.message);
      }
    }
  }

  Future<bool> _saveClosedJoinedSession(GroupData group) async {
    if (_isHost || _isHistoryMode || _historySaved || !group.isClosed) {
      return false;
    }
    if (Supabase.instance.client.auth.currentUser == null) {
      return false;
    }
    try {
      final saved = await _historyService.saveClosedGroupIfNeeded(group);
      _historySaved = true;
      return saved;
    } catch (_) {
      return false;
    }
  }

  void _showSessionClosedDialog({bool savedToHistory = false}) {
    _showMessage(
      savedToHistory
          ? 'Sesi dihentikan oleh host dan disimpan ke riwayat kamu.'
          : 'Sesi split bill telah dihentikan dan disimpan oleh host.',
    );
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          'Sesi Split Bill Berakhir',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          savedToHistory
              ? 'Host telah menyimpan dan menghentikan sesi split bill ini. '
                  'Tagihan juga telah disimpan ke riwayat akun kamu.'
              : 'Host telah menyimpan dan menghentikan sesi split bill ini. '
                  'Kamu masih dapat melihat rincian akhir pengeluaran.',
          style: TextStyle(fontSize: 13, color: CColors.textGray),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Mengerti',
              style: TextStyle(
                color: CColors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleItem(int index) async {
    final group = _group;
    final memberId = _memberId;
    if (group == null || memberId == null || _saving) {
      return;
    }

    final selected = group.selectedIndexes(memberId);
    if (!selected.add(index)) {
      selected.remove(index);
    }

    setState(() {
      _group = group.withAssignments(memberId, selected);
      _saving = true;
    });

    if (_isLocalMode) {
      await _persistSession(_group!);
      setState(() => _saving = false);
      return;
    }

    final token = _token;
    if (token == null) {
      setState(() => _saving = false);
      return;
    }

    try {
      final updated = await _service.updateAssignments(
        token,
        memberId,
        selected,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _group = updated;
        _lastRevision = updated.revision;
        _saving = false;
        _connectionError = null;
      });
      await _persistSession(updated);
    } on GroupException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _group = group;
        _saving = false;
      });
      _showMessage(error.message);
    }
  }

  Future<void> _editPortions(int index) async {
    final group = _group;
    if (group == null || _saving) {
      return;
    }

    final assignees = group.assigneesFor(index);
    if (assignees.length < 2) {
      return;
    }

    final initialUnits = <String, num>{
      for (final member in assignees)
        member.id: group.unitsFor(index, member.id),
    };

    final units = await showModalBottomSheet<Map<String, num>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PortionsSheet(
        item: group.receipt.items[index],
        assignees: assignees,
        initialUnits: initialUnits,
      ),
    );

    if (units == null || !mounted) {
      return;
    }

    final previousGroup = group;
    setState(() {
      _group = group.withPortions(index, units);
      _saving = true;
    });

    if (_isLocalMode || _token == null) {
      await _persistSession(_group!);
      setState(() => _saving = false);
      return;
    }

    try {
      final updated = await _service.updatePortions(_token!, index, units);
      if (!mounted) {
        return;
      }
      setState(() {
        _group = updated;
        _lastRevision = updated.revision;
        _saving = false;
        _connectionError = null;
      });
      await _persistSession(updated);
    } on GroupException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _group = previousGroup;
        _saving = false;
      });
      _showMessage(error.message);
    }
  }

  Future<void> _openMembers() async {
    if (_isLocalMode || _token == null) {
      _showMessage('Kelola anggota membutuhkan koneksi ke server BillIn.');
      return;
    }
    final closedByHost = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            ListAnggota(groupToken: _token!, currentMemberId: _memberId),
      ),
    );
    if (closedByHost == true && mounted) {
      _pollTimer?.cancel();
      await ActiveSplitSessionService.clear();
      setState(() {
        if (_group != null) {
          _group = _group!.copyWith(status: 'closed');
        }
      });
    }
  }

  Future<void> _editReceipt() async {
    final group = _group;
    final memberId = _memberId;
    if (group == null || _saving) {
      return;
    }
    if (!(group.memberById(memberId)?.isHost ?? false)) {
      _showMessage('Hanya host yang dapat mengubah struk.');
      return;
    }

    final updatedReceipt = await Navigator.of(context).push<ReceiptData>(
      MaterialPageRoute<ReceiptData>(
        builder: (_) => HasilScan(receipt: group.receipt, isEditMode: true),
      ),
    );

    if (updatedReceipt == null || !mounted) {
      return;
    }

    final previousGroup = group;
    final previousFallback = _fallbackReceipt;
    final nextGroup = group.withReceipt(updatedReceipt);

    setState(() {
      _fallbackReceipt = updatedReceipt;
      _group = nextGroup;
      _saving = true;
    });

    if (_isLocalMode || _token == null || memberId == null) {
      await _persistSession(nextGroup);
      setState(() => _saving = false);
      return;
    }

    try {
      final synced = await _service.updateReceipt(
        token: _token!,
        memberId: memberId,
        receipt: updatedReceipt,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _group = synced;
        _fallbackReceipt = synced.receipt;
        _lastRevision = synced.revision;
        _saving = false;
        _connectionError = null;
      });
      await _persistSession(synced);
    } on GroupException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _fallbackReceipt = previousFallback;
        _group = previousGroup;
        _saving = false;
      });
      _showMessage(error.message);
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _saveToSupabase() async {
    final group = _group;
    if (group == null || _savingToSupabase || group.isClosed) {
      return;
    }

    setState(() => _savingToSupabase = true);
    var finished = false;
    try {
      if (!_historySaved) {
        await _historyService.saveSplitBill(group);
        _historySaved = true;
      }

      GroupData closedGroup = group.copyWith(status: 'closed');
      if (!_isLocalMode && _token != null && _memberId != null) {
        // Must succeed, otherwise web / other clients are never notified.
        closedGroup = await _service.closeGroup(
          token: _token!,
          memberId: _memberId!,
        );
      }
      _pollTimer?.cancel();
      await _historyService.markGroupSaved(closedGroup.token);
      await ActiveSplitSessionService.clear();
      if (!mounted) {
        return;
      }
      setState(() {
        _group = closedGroup;
        _lastRevision = closedGroup.revision;
      });
      finished = true;
    } on HistoryException catch (error) {
      _showMessage(error.message);
    } on GroupException catch (error) {
      _showMessage(
        'Riwayat tersimpan, tetapi sesi gagal dihentikan di server '
        '(${error.message}). Tekan Selesai lagi untuk mencoba ulang.',
      );
    } finally {
      if (mounted) {
        setState(() => _savingToSupabase = false);
      }
    }
    if (!finished || !mounted) {
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => MainScreen()),
    );
  }

  final supabase = Supabase.instance.client;
  void _loadProfile() {
    if (!mounted) return;
    final user = supabase.auth.currentUser;
    if (user == null) {
      setState(() => _loading = false);
      return;
    }
    final meta = user.userMetadata;
    final email = user.email ?? '';
    final name = (meta?['displayName'] as String?)?.trim();
    final rawAvatar = (meta?['avatar_url'] as String?)?.trim();

    setState(() {
      _email = email;
      _username = (name != null && name.isNotEmpty)
          ? name
          : email.split('@').first;
      _avatarUrl = (rawAvatar != null && rawAvatar.isNotEmpty)
          ? rawAvatar
          : null;
      _loading = false;
    });
  }

  String _historyCreatorLabel(GroupData group) {
    final hostName = group.host?.name.trim() ?? '';
    if (hostName.isEmpty) return 'Dibuat oleh: Anda';
    final normalizedHost = hostName.toLowerCase();
    final normalizedUser = _username.trim().toLowerCase();
    if (normalizedHost == 'anda' ||
        (normalizedUser.isNotEmpty && normalizedHost == normalizedUser)) {
      return 'Dibuat oleh: Anda';
    }
    return 'Dibuat oleh: $hostName';
  }

  Widget _statusBanner(
    String message, {
    VoidCallback? onRetry,
    String retryLabel = 'Coba lagi',
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: CColors.danger.withAlpha(15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CColors.danger.withAlpha(50)),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off_rounded, color: CColors.danger, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: CColors.danger),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: Text(retryLabel, style: TextStyle(color: CColors.danger)),
            ),
        ],
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    Color? valueColor,
    Widget? leading,
  }) {
    return Row(
      children: [
        if (leading != null) ...[leading, const SizedBox(width: 5)],
        Text(label),
        const Spacer(),
        Text(value, style: TextStyle(color: valueColor)),
      ],
    );
  }

  Widget _friendRow(GroupMember member) {
    final group = _group;
    if (group == null) {
      return const SizedBox.shrink();
    }

    final share = group.shareFor(member.id);
    final color = CColors.memberColor(member.colorIndex);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Row(
        children: [
          MemberAvatar(
            avatarUrl: member.avatarUrl,
            size: 26,
            backgroundColor: color.withAlpha(20),
            fallback: Icon(Icons.person_outline, size: 16, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              member.name,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
          Text(
            formatRupiah(share.total),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pageTitle = _isHistoryMode ? "Rincian Riwayat" : "Split Bill";

    if (_loading) {
      return Scaffold(
        backgroundColor: CColors.background,
        appBar: CAppBar(pageTitle),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final group = _group;
    if (group == null) {
      return Scaffold(
        backgroundColor: CColors.background,
        appBar: CAppBar(pageTitle),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _error ?? 'Gagal memuat tagihan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: CColors.textGray),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _bootstrap,
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final receipt = group.receipt;
    final itemCount = receipt.items.length;
    final memberId = _memberId;
    final share = memberId == null
        ? const MemberShare(
            itemCount: 0,
            subtotal: 0,
            tax: 0,
            service: 0,
            discount: 0,
            total: 0,
          )
        : group.shareFor(memberId);

    return Scaffold(
      backgroundColor: CColors.background,
      appBar: CAppBar(pageTitle),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              if (!_isHistoryMode && _isSessionClosed)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: CColors.accent.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: CColors.accent.withAlpha(60)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        color: CColors.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Sesi split bill telah dihentikan dan perubahan sudah dikunci.',
                          style: TextStyle(fontSize: 12, color: CColors.accent),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_isLocalMode)
                _statusBanner(
                  'Mode lokal: ${_error ?? 'server tidak terhubung.'}',
                  onRetry: _bootstrap,
                ),
              if (_connectionError != null)
                _statusBanner(
                  'Koneksi terganggu: $_connectionError',
                  onRetry: _refresh,
                  retryLabel: 'Muat ulang',
                ),
              if (_saving)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: CColors.accent,
                  backgroundColor: CColors.accent.withAlpha(30),
                ),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: CColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      spacing: 10,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: CColors.accent.withAlpha(20),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.store_outlined,
                            color: CColors.accent,
                            size: 28,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                receipt.merchantName.isEmpty
                                    ? 'Merchant tidak diketahui'
                                    : receipt.merchantName,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                receipt.date.isEmpty ? '-' : receipt.dateLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: CColors.textGray,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!_isReadOnly &&
                            (group.memberById(memberId)?.isHost ?? false))
                          IconButton(
                            onPressed: _saving ? null : _editReceipt,
                            icon: Icon(
                              Symbols.edit_square,
                              weight: 600,
                              color: CColors.accent,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        const Text(
                          "Grand Total",
                          style: TextStyle(fontWeight: FontWeight.w500),
                        ),
                        const Spacer(),
                        Text(
                          formatRupiah(receipt.grandTotal),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: CColors.background,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Column(
                        spacing: 5,
                        children: [
                          _summaryRow(
                            "Subtotal",
                            formatRupiah(receipt.subtotal),
                          ),
                          _summaryRow("Pajak", formatRupiah(receipt.tax)),
                          _summaryRow(
                            "Biaya Layanan",
                            formatRupiah(receipt.serviceCharge),
                          ),
                          _summaryRow(
                            "Diskon",
                            receipt.discounts > 0
                                ? "- ${formatRupiah(receipt.discounts)}"
                                : formatRupiah(0),
                            valueColor: CColors.accent,
                            leading: Icon(
                              Symbols.percent_discount,
                              weight: 600,
                              color: CColors.accent,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SectionHeading("Anggota"),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: CColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (_isReadOnly)
                          Text(
                            _isHistoryMode
                                ? _historyCreatorLabel(group)
                                : 'Sesi telah berakhir',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: CColors.textGray,
                            ),
                          )
                        else if (!_isHost)
                          Text(
                            'Host: ${group.host?.name ?? '-'}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: CColors.textGray,
                            ),
                          )
                        else
                          TextButton(
                            style: TextButton.styleFrom(
                              backgroundColor: CColors.accent,
                            ),
                            onPressed: _openMembers,
                            child: Row(
                              spacing: 5,
                              children: [
                                Icon(
                                  Symbols.manage_accounts,
                                  weight: 600,
                                  size: 20,
                                  color: Colors.white,
                                ),
                                const Text(
                                  "Kelola",
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const Spacer(),
                        const Icon(Icons.person_outline, size: 18),
                        Text(
                          "${group.members.length} orang",
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),
                    Wrap(
                      spacing: 15,
                      runSpacing: 10,
                      children: group.members.map((member) {
                        return _MemberChip(
                          member: member,
                          isCurrentUser: member.id == memberId,
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              SectionHeading("Item ($itemCount item)"),
              if (receipt.items.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: CColors.border),
                  ),
                  child: Text(
                    'Belum ada item terdeteksi.',
                    style: TextStyle(fontSize: 14, color: CColors.textGray),
                  ),
                )
              else
                ...List.generate(receipt.items.length, (index) {
                  final item = receipt.items[index];
                  final assigned =
                      memberId != null &&
                      (group.assignments[index]?.contains(memberId) ?? false);
                  final assignees = group.assigneesFor(index);
                  final customPortions = group
                      .activePortionsFor(index)
                      .isNotEmpty;
                  final canEditPortions =
                      assignees.length >= 2;

                  return _SplitItemCard(
                    key: ValueKey('${item.id}-$index'),
                    item: item,
                    assignees: assignees,
                    units: {
                      for (final member in assignees)
                        member.id: group.unitsFor(index, member.id),
                    },
                    totalUnits: group.totalUnitsFor(index),
                    customPortions: customPortions,
                    canEditPortions:
                        !_isReadOnly && canEditPortions && !_saving,
                    onEditPortions: () => _editPortions(index),
                    assigned: assigned,
                    onTap: (_isReadOnly || _saving)
                        ? null
                        : () => _toggleItem(index),
                  );
                }),
              SectionHeading("Hasil"),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: CColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text("Rincian pengeluaran kamu"),
                        const Spacer(),
                        Text(
                          "${share.itemCount} item dipilih",
                          style: TextStyle(
                            fontSize: 12,
                            color: CColors.textGray,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: CColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Column(
                            mainAxisAlignment: MainAxisAlignment.start,
                            children: [Icon(Symbols.receipt_long, weight: 600)],
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              spacing: 5,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      "Total Pengeluaran",
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(formatRupiah(share.total)),
                                  ],
                                ),
                                const Divider(),
                                Row(
                                  children: [
                                    const Text("Subtotal"),
                                    const Spacer(),
                                    Text(formatRupiah(share.subtotal)),
                                  ],
                                ),
                                Row(
                                  children: [
                                    const Text("Pajak"),
                                    const Spacer(),
                                    Text(formatRupiah(share.tax)),
                                  ],
                                ),
                                Row(
                                  children: [
                                    const Text("Biaya Layanan"),
                                    const Spacer(),
                                    Text(formatRupiah(share.service)),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Icon(
                                      Symbols.percent_discount,
                                      weight: 600,
                                      size: 16,
                                      color: CColors.accent,
                                    ),
                                    const SizedBox(width: 5),
                                    const Text("Diskon"),
                                    const Spacer(),
                                    Text(
                                      share.discount > 0
                                          ? "- ${formatRupiah(share.discount)}"
                                          : formatRupiah(0),
                                      style: TextStyle(color: CColors.accent),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (group.members.length > 1) ...[
                      const SizedBox(height: 12),
                      const Text(
                        "Rincian pengeluaran teman",
                        style: TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      ...group.members
                          .where((member) => member.id != memberId)
                          .map(
                            (member) => Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: _friendRow(member),
                            ),
                          ),
                      Text(
                        '*Sudah termasuk pajak, biaya layanan dan diskon.',
                        style: TextStyle(fontSize: 10, color: CColors.textGray),
                      ),
                    ],
                    if (!_isReadOnly && _isHost) ...[
                      const SizedBox(height: 10),
                      Material(
                        color: _savingToSupabase
                            ? CColors.accent.withAlpha(150)
                            : CColors.accent,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _savingToSupabase ? null : _saveToSupabase,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (_savingToSupabase)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                else
                                  const Icon(
                                    Symbols.check,
                                    weight: 400,
                                    color: Colors.white,
                                  ),
                                const SizedBox(width: 5),
                                Text(
                                  _savingToSupabase ? "Menyimpan..." : "Selesai",
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemberChip extends StatelessWidget {
  final GroupMember member;
  final bool isCurrentUser;

  const _MemberChip({required this.member, required this.isCurrentUser});

  @override
  Widget build(BuildContext context) {
    final color = CColors.memberColor(member.colorIndex);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: color.withAlpha(isCurrentUser ? 120 : 50),
          width: isCurrentUser ? 2 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          MemberAvatar(
            avatarUrl: member.avatarUrl,
            size: 26,
            backgroundColor: color.withAlpha(20),
            fallback: Icon(Icons.person_outline, color: color, size: 16),
          ),
          Flexible(
            child: Text(
              '${member.name}${isCurrentUser ? ' (Anda)' : ''}',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: isCurrentUser ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          )
        ],
      ),
    );
  }
}

class _SplitItemCard extends StatelessWidget {
  final ReceiptItem item;
  final List<GroupMember> assignees;
  final Map<String, num> units;
  final num totalUnits;
  final bool customPortions;
  final bool canEditPortions;
  final VoidCallback onEditPortions;
  final bool assigned;
  final VoidCallback? onTap;

  const _SplitItemCard({
    super.key,
    required this.item,
    required this.assignees,
    required this.units,
    required this.totalUnits,
    required this.customPortions,
    required this.canEditPortions,
    required this.onEditPortions,
    required this.assigned,
    required this.onTap,
  });

  Widget _memberChip(GroupMember member, bool showUnits) {
    final color = CColors.memberColor(member.colorIndex);
    final memberUnits = units[member.id] ?? 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            if (showUnits)
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: color.withAlpha(20),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  '×${formatPortion(memberUnits)}',
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              MemberAvatar(
                avatarUrl: member.avatarUrl,
                size: 24,
                backgroundColor: color.withAlpha(20),
                fallback: Icon(Icons.person_outline, color: color, size: 14),
              ),
            Flexible(
              child: Text(member.name, style: TextStyle(color: color, fontSize: 12, overflow: TextOverflow.ellipsis)),)
            
            // if (showUnits)
            //   Text(
            //     '×${formatPortion(memberUnits)}',
            //     style: TextStyle(
            //       color: color,
            //       fontSize: 12,
            //       fontWeight: FontWeight.w600,
            //     ),
            //   ),
          ],
        ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final memberCount = assignees.length;
    final badge = splitBadgeFor(memberCount, item.qty);
    final showHeader = badge != ItemSplitBadge.solo;
    final shared = badge == ItemSplitBadge.shared;
    final headerColor = shared ? CColors.textShared : CColors.textEach;
    final headerIcon = shared ? Symbols.spoke : Symbols.groups;
    final headerLabel = shared ? 'Berbagi' : 'Masing-masing';
    final itemName = item.name.isEmpty ? 'Item tanpa nama' : item.name;
    final unitPrice = totalUnits > 0 ? item.total / totalUnits : item.total;
    var priceLabel = '';
    if (showHeader && memberCount > 0) {
      priceLabel = customPortions
          ? '${formatRupiah(unitPrice)}/unit'
          : '${formatRupiah(item.total / memberCount)}/orang';
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Ink(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: assigned ? CColors.accent : CColors.border,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              if (showHeader) ...[
                Row(
                  children: [
                    Icon(headerIcon, weight: 600, size: 16, color: headerColor),
                    const SizedBox(width: 5),
                    Text(
                      headerLabel,
                      style: TextStyle(fontSize: 12, color: headerColor),
                    ),
                    const Spacer(),
                    const Icon(Icons.person_outline, size: 16),
                    const SizedBox(width: 5),
                    Text(
                      "$memberCount orang",
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      "${item.qtyLabel}x $itemName",
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    formatRupiah(item.total),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              if (assignees.isNotEmpty) ...[
                Divider(color: CColors.border),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: assignees
                            .map((member) => _memberChip(member, shared))
                            .toList(),
                      ),
                    ),
                    if (showHeader) ...[
                      const SizedBox(width: 10),
                      Text(
                        priceLabel,
                        style: TextStyle(fontSize: 12, color: CColors.textGray),
                      ),
                    ],
                  ],
                ),
                if (canEditPortions)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: onEditPortions,
                      icon: const Icon(Symbols.tune, size: 16),
                      label: const Text(
                        'Atur porsi',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: CColors.accent,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PortionsSheet extends StatefulWidget {
  final ReceiptItem item;
  final List<GroupMember> assignees;
  final Map<String, num> initialUnits;

  const _PortionsSheet({
    required this.item,
    required this.assignees,
    required this.initialUnits,
  });

  @override
  State<_PortionsSheet> createState() => _PortionsSheetState();
}

class _PortionsSheetState extends State<_PortionsSheet> {
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    final defaults = <String, String>{
      for (final member in widget.assignees)
        member.id: formatPortion(
          widget.initialUnits[member.id] ?? widget.item.qty,
        ),
    };

    final roundedTotal = defaults.values.fold<num>(
      0,
      (sum, raw) => sum + (num.tryParse(raw) ?? 0),
    );
    if (widget.assignees.isNotEmpty &&
        (roundedTotal - widget.item.qty).abs() > 0.01) {
      final equal = _equalSplitUnits();
      for (final member in widget.assignees) {
        defaults[member.id] = formatPortion(equal[member.id] ?? 0);
      }
    }

    _controllers = {
      for (final member in widget.assignees)
        member.id: TextEditingController(text: defaults[member.id]),
    };
  }

  Map<String, num> _equalSplitUnits() {
    final members = widget.assignees;
    if (members.isEmpty) {
      return const {};
    }

    final qty = widget.item.qty;
    final each = (qty / members.length * 100).floor() / 100;
    final result = <String, num>{};
    num running = 0;
    for (var i = 0; i < members.length; i++) {
      final value = i == members.length - 1 ? qty - running : each;
      running += value;
      result[members[i].id] = value;
    }
    return result;
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  num? _valueFor(GroupMember member) {
    final raw = _controllers[member.id]!.text.replaceAll(',', '.').trim();
    final value = num.tryParse(raw);
    if (value == null || value <= 0) {
      return null;
    }
    return value;
  }

  num get _totalUnits {
    num total = 0;
    for (final member in widget.assignees) {
      total += _valueFor(member) ?? 0;
    }
    return total;
  }

  bool get _isValid {
    if (widget.assignees.any((member) => _valueFor(member) == null)) {
      return false;
    }
    return (_totalUnits - widget.item.qty).abs() <= 0.01;
  }

  void _splitEqually() {
    final equal = _equalSplitUnits();
    for (final entry in equal.entries) {
      _controllers[entry.key]?.text = formatPortion(entry.value);
    }
    setState(() {});
  }

  void _save() {
    if (!_isValid) {
      return;
    }
    Navigator.of(context).pop(<String, num>{
      for (final member in widget.assignees) member.id: _valueFor(member)!,
    });
  }

  @override
  Widget build(BuildContext context) {
    final totalUnits = _totalUnits;
    final quantity = widget.item.qty;
    final difference = totalUnits - quantity;
    final matches = difference.abs() <= 0.01;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: CColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              widget.item.name.isEmpty ? 'Item tanpa nama' : '${widget.item.qtyLabel} x ${widget.item.name}',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Atur porsi untuk masing-masing orang',
              style: TextStyle(fontSize: 12, color: CColors.textGray),
            ),
            const SizedBox(height: 16),
            ...widget.assignees.map((member) {
              final color = CColors.memberColor(member.colorIndex);
              final value = _valueFor(member);
              final share = value == null || totalUnits <= 0
                  ? 0.0
                  : widget.item.total * value / totalUnits;

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    MemberAvatar(
                      avatarUrl: member.avatarUrl,
                      size: 26,
                      backgroundColor: color.withAlpha(20),
                      fallback: Icon(
                        Icons.person_outline,
                        color: color,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            member.name,
                            style: TextStyle(fontSize: 13, color: color),
                          ),
                          Text(
                            formatRupiah(share),
                            style: TextStyle(
                              fontSize: 11,
                              color: CColors.textGray,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 75,
                      child: TextField(
                        controller: _controllers[member.id],
                        textAlign: TextAlign.center,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        decoration: InputDecoration(
                          isDense: true,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: color.withValues(alpha: 0.3)
                            )
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: color,
                              width: 2
                            )
                          ),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    SizedBox(width: 10,),
                    Text("unit",
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight(500)
                      ),
                    )
                  ],
                ),
              );
            }),
            Divider(color: CColors.textGray,),
            Row(
              children: [
                Text(
                  'Total ${formatPortion(totalUnits)} / ${formatPortion(quantity)} unit',
                  style: TextStyle(
                    fontSize: 12,
                    color: matches ? CColors.textGray : CColors.danger,
                  ),
                ),
                const Spacer(),
                OutlinedButton(
                  onPressed: _splitEqually,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(
                      color: CColors.border
                    )
                  ),
                  child: Text('Bagi rata',
                    style: TextStyle(
                      color: CColors.accent
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: _isValid ? _save : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: CColors.accent,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Simpan porsi'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
