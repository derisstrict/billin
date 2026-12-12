import 'package:billin/common/c_colors.dart';
import 'package:billin/common/c_container.dart';
import 'package:billin/common/c_icon_box.dart';
import 'package:billin/common/currency_formatter.dart';
import 'package:billin/common/navbar.dart';
import 'package:billin/profile/profile_page.dart';
import 'package:billin/scan/scan_flow.dart';
import 'package:billin/service/active_session_service.dart';
import 'package:billin/service/group_service.dart';
import 'package:billin/service/history_service.dart';
import 'package:billin/split_page.dart';
import 'package:billin/undangan/undangan_benar.dart';
import 'package:billin/undangan/undangan_salah.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────
// Data model lokal untuk Riwayat Split Bill
// ─────────────────────────────────────────────
class _SplitBillHistory {
  final dynamic historyId;
  final ActiveSplitSession? activeSession;
  final String storeName;
  final String createdBy;
  final String nominal;
  final String date;
  final String memberLabel;
  final int memberCount;
  final List<String?> memberAvatarUrls;
  final int grandTotal;
  final int myTotal;
  final DateTime? dateTime;

  bool get isActiveSession => activeSession != null;

  const _SplitBillHistory({
    required this.historyId,
    this.activeSession,
    required this.storeName,
    required this.createdBy,
    required this.nominal,
    required this.date,
    required this.memberLabel,
    required this.memberCount,
    this.memberAvatarUrls = const [],
    required this.grandTotal,
    required this.myTotal,
    required this.dateTime,
  });

  factory _SplitBillHistory.fromActiveSession(ActiveSplitSession session) {
    final group = session.group;
    final receipt = group.receipt;
    final memberNames = <String>[];
    final memberAvatarUrls = <String?>[];
    for (final m in group.members) {
      final name = m.name.trim();
      if (name.isEmpty) continue;
      memberNames.add(name);
      memberAvatarUrls.add(m.avatarUrl);
    }
    final memberLabel = switch (memberNames.length) {
      0 => '-',
      1 => memberNames.first,
      _ => '${memberNames.first} dan ${memberNames.length - 1} lainnya',
    };
    final dt = DateTime.tryParse(receipt.date)?.toLocal() ?? session.updatedAt;
    final tgl = '${dt.day}/${dt.month}/${dt.year}';

    return _SplitBillHistory(
      historyId: null,
      activeSession: session,
      storeName: receipt.merchantName.trim().isEmpty
          ? 'Split Bill Aktif'
          : receipt.merchantName.trim(),
      createdBy: 'Sesi sedang berlangsung...',
      nominal: formatRupiah(receipt.grandTotal),
      date: tgl,
      memberLabel: memberLabel,
      memberCount: memberNames.length,
      memberAvatarUrls: memberAvatarUrls,
      grandTotal: receipt.grandTotal,
      myTotal: 0,
      dateTime: dt,
    );
  }

  // Ubah 1 baris data dari Supabase jadi objek ini
  factory _SplitBillHistory.fromMap(
    Map<String, dynamic> m, {
    String? currentUserName,
    String? currentUserAvatarUrl,
  }) {
    final dt = DateTime.tryParse('${m['tanggal']}')?.toLocal();
    final tgl = dt == null ? '-' : '${dt.day}/${dt.month}/${dt.year}';

    final rawMembers = m['anggota'] as List? ?? const [];
    final memberNames = <String>[];
    final memberAvatarUrls = <String?>[];
    String? firstAnggotaId;
    String? matchedAnggotaId;
    final normalizedUser = currentUserName?.trim().toLowerCase() ?? '';
    final normalizedAvatar = currentUserAvatarUrl?.trim();
    final hasCurrentAvatar =
        normalizedAvatar != null && normalizedAvatar.isNotEmpty;

    for (final rawMember in rawMembers) {
      if (rawMember is! Map) continue;
      final anggotaId = rawMember['id_anggota']?.toString();
      final name = (rawMember['nama_anggota'] as String?)?.trim() ?? '';
      if (anggotaId != null && anggotaId.isNotEmpty) {
        firstAnggotaId ??= anggotaId;
        if (normalizedUser.isNotEmpty &&
            name.toLowerCase() == normalizedUser) {
          matchedAnggotaId ??= anggotaId;
        }
      }
      if (name.isNotEmpty) {
        final isCurrentUser =
            (normalizedUser.isNotEmpty &&
                name.toLowerCase() == normalizedUser) ||
            (memberNames.isEmpty && name.toLowerCase() == 'anda');
        memberNames.add(name);
        memberAvatarUrls.add(
          hasCurrentAvatar && isCurrentUser ? normalizedAvatar : null,
        );
      }
    }

    final myAnggotaId = matchedAnggotaId ?? firstAnggotaId;

    final rawItems = m['item'] as List? ?? const [];
    var itemsSubtotal = 0.0;
    var myItemsSubtotal = 0.0;

    for (final rawItem in rawItems) {
      if (rawItem is! Map) continue;
      final qty = (rawItem['jumlah_beli'] as num?)?.toDouble() ?? 0;
      final price = (rawItem['harga_satuan'] as num?)?.toDouble() ?? 0;
      final itemTotal = qty * price;
      itemsSubtotal += itemTotal;

      if (myAnggotaId != null) {
        final rawDetails = rawItem['detail_pembelian'] as List? ?? const [];
        var totalUnits = 0.0;
        var myUnits = 0.0;
        for (final rawDetail in rawDetails) {
          if (rawDetail is! Map) continue;
          final units = (rawDetail['jumlah_porsi'] as num?)?.toDouble() ?? 0;
          if (units <= 0) continue;
          totalUnits += units;
          if (rawDetail['id_anggota']?.toString() == myAnggotaId) {
            myUnits += units;
          }
        }
        if (totalUnits > 0 && myUnits > 0) {
          myItemsSubtotal += itemTotal * (myUnits / totalUnits);
        }
      }
    }

    final pajak = (m['pajak'] as num?)?.toDouble() ?? 0;
    final diskon = (m['diskon'] as num?)?.toDouble() ?? 0;
    final biayaLayanan = (m['biaya_layanan'] as num?)?.toDouble() ?? 0;
    final grandTotal = (itemsSubtotal + pajak + biayaLayanan - diskon).round();

    var myTotal = 0;
    if (myAnggotaId != null && myItemsSubtotal > 0) {
      final ratio = itemsSubtotal == 0 ? 0.0 : myItemsSubtotal / itemsSubtotal;
      final myTax = (pajak * ratio).round();
      final myService = (biayaLayanan * ratio).round();
      final myDiscount = (diskon * ratio).round();
      myTotal = (myItemsSubtotal + myTax + myService - myDiscount).round();
    }

    final memberLabel = switch (memberNames.length) {
      0 => '-',
      1 => memberNames.first,
      _ => '${memberNames.first} dan ${memberNames.length - 1} lainnya',
    };

    final hostName = memberNames.isNotEmpty ? memberNames.first : '';
    final isCreatorCurrentUser =
        hostName.isNotEmpty &&
        (hostName.toLowerCase() == 'anda' ||
            (normalizedUser.isNotEmpty &&
                hostName.toLowerCase() == normalizedUser));
    final createdBy = hostName.isEmpty || isCreatorCurrentUser
        ? 'Dibuat oleh Anda'
        : 'Dibuat oleh $hostName';

    return _SplitBillHistory(
      historyId: m['id_history'],
      storeName: m['judul_tagihan'] ?? '-',
      createdBy: createdBy,
      nominal: formatRupiah(grandTotal),
      date: tgl,
      memberLabel: memberLabel,
      memberCount: memberNames.length,
      memberAvatarUrls: memberAvatarUrls,
      grandTotal: grandTotal,
      myTotal: myTotal,
      dateTime: dt,
    );
  }
}

class _DashboardSummary {
  final int totalExpense;
  final int monthlyExpense;
  final int myTotalExpense;
  final int myMonthlyExpense;
  final int splitBillCount;
  final String topStoreName;
  final int topStoreCount;

  const _DashboardSummary({
    required this.totalExpense,
    required this.monthlyExpense,
    required this.myTotalExpense,
    required this.myMonthlyExpense,
    required this.splitBillCount,
    required this.topStoreName,
    required this.topStoreCount,
  });

  factory _DashboardSummary.fromHistory(List<_SplitBillHistory> history) {
    final now = DateTime.now();
    var totalExpense = 0;
    var monthlyExpense = 0;
    var myTotalExpense = 0;
    var myMonthlyExpense = 0;

    final storeCounts = <String, int>{};
    final storeDisplayNames = <String, String>{};

    for (final item in history) {
      totalExpense += item.grandTotal;
      myTotalExpense += item.myTotal;

      final dt = item.dateTime;
      if (dt != null && dt.year == now.year && dt.month == now.month) {
        monthlyExpense += item.grandTotal;
        myMonthlyExpense += item.myTotal;
      }

      final trimmedStore = item.storeName.trim();
      if (trimmedStore.isNotEmpty && trimmedStore != '-') {
        final key = trimmedStore.toLowerCase();
        storeDisplayNames.putIfAbsent(key, () => trimmedStore);
        storeCounts[key] = (storeCounts[key] ?? 0) + 1;
      }
    }

    var topStoreName = '-';
    var topStoreCount = 0;
    storeCounts.forEach((key, count) {
      if (count > topStoreCount) {
        topStoreCount = count;
        topStoreName = storeDisplayNames[key] ?? '-';
      }
    });

    return _DashboardSummary(
      totalExpense: totalExpense,
      monthlyExpense: monthlyExpense,
      myTotalExpense: myTotalExpense,
      myMonthlyExpense: myMonthlyExpense,
      splitBillCount: history.length,
      topStoreName: topStoreName,
      topStoreCount: topStoreCount,
    );
  }
}

// Alias agar kompatibel baik sebagai BerandaPage maupun HomePage
typedef HomePage = BerandaPage;

// ─────────────────────────────────────────────
// Halaman Beranda (Home Screen)
// ─────────────────────────────────────────────
class BerandaPage extends StatefulWidget {
  const BerandaPage({super.key});

  @override
  State<BerandaPage> createState() => _BerandaPageState();
}

class _BerandaPageState extends State<BerandaPage> {
  final TextEditingController _linkController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  List<_SplitBillHistory> _history = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadActiveSession();
  }

  Future<void> _loadActiveSession() async {
    final session = await ActiveSplitSessionService.load();
    final token = session?.token;
    if (session == null || token == null || token.isEmpty) {
      return;
    }
    try {
      final latest = await GroupService().fetchGroup(token);
      if (latest.isClosed) {
        final isHost = latest.memberById(session.memberId)?.isHost ?? false;
        if (!isHost) {
          try {
            final saved = await HistoryService().saveClosedGroupIfNeeded(latest);
            if (saved && mounted) {
              await _loadHistory();
            }
          } catch (_) {
            // Do not block clearing closed active session if saving fails.
          }
        }
        await ActiveSplitSessionService.clear();
      } else {
        await ActiveSplitSessionService.save(
          token: token,
          memberId: session.memberId,
          group: latest,
        );
      }
    } catch (_) {
      // Keep cached active session when offline or server unreachable.
    }
  }

  Future<void> _loadHistory() async {
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      final userId = user?.id;
      if (userId == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      final meta = user?.userMetadata;
      final displayName = (meta?['displayName'] as String?)?.trim();
      final emailPrefix = (user?.email ?? '').split('@').first;
      final currentUserName =
          (displayName != null && displayName.isNotEmpty)
              ? displayName
              : emailPrefix;
      final rawAvatar = (meta?['avatar_url'] as String?)?.trim();
      final currentUserAvatarUrl =
          (rawAvatar != null && rawAvatar.isNotEmpty) ? rawAvatar : null;

      final data = await client
          .from('history')
          .select(
            '*, anggota(id_anggota, nama_anggota), '
            'item(jumlah_beli, harga_satuan, detail_pembelian(id_anggota, jumlah_porsi))',
          )
          .eq('id_user', userId)
          .order('tanggal', ascending: false)
          .order('id_anggota', referencedTable: 'anggota', ascending: true);

      if (!mounted) return;
      setState(() {
        _history = data
            .map<_SplitBillHistory>(
              (m) => _SplitBillHistory.fromMap(
                m,
                currentUserName: currentUserName,
                currentUserAvatarUrl: currentUserAvatarUrl,
              ),
            )
            .toList();
        _loading = false;
      });
    } catch (e) {
      debugPrint('Gagal load history: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _linkController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([
      _loadHistory(),
      _loadActiveSession(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final summary = _DashboardSummary.fromHistory(_history);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh, 
          child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 120),
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              const _BerandaHeader(),
              _DashboardGrid(summary: summary),
              _JoinSplitBillCard(
                linkController: _linkController,
                onJoined: _refresh,
              ),
              _RiwayatSection(
                searchController: _searchController,
                items: _history,
                loading: _loading,
                onRefresh: _refresh,
              ),
            ],
          ),
        ),
      ) 
    );
  }
}

// ─────────────────────────────────────────────
// A. Header Beranda
// ─────────────────────────────────────────────
class _BerandaHeader extends StatelessWidget {
  const _BerandaHeader();

  @override
  Widget build(BuildContext context) {
    final auth = Supabase.instance.client.auth;

    return StreamBuilder<AuthState>(
      stream: auth.onAuthStateChange,
      builder: (context, _) {
        final user = auth.currentUser;
        final meta = user?.userMetadata;
        final email = user?.email ?? '';
        final name = (meta?['displayName'] as String?)?.trim();

        final username = (name != null && name.isNotEmpty)
            ? name
            : email.split('@').first; // cadangan kalau username belum diisi
        final avatarUrl = meta?['avatar_url'] as String?;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Selamat datang,',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight(400),
                      color: CColors.text,
                    ),
                  ),
                  Text(
                    username,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight(700),
                      color: CColors.text,
                    ),
                  ),
                ],
              ),
            ),
            CircleAvatar(
              radius: 24,
              backgroundColor: const Color(0xFFD9D9D9),
              backgroundImage: avatarUrl != null
                  ? NetworkImage(avatarUrl)
                  : null,
              child: avatarUrl == null
                  ? const Icon(Icons.person, size: 28, color: Color(0xFF9E9E9E))
                  : null,
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────
// B. Dashboard Summary (Grid 2x2)
// ─────────────────────────────────────────────
class _DashboardGrid extends StatelessWidget {
  final _DashboardSummary summary;

  const _DashboardGrid({required this.summary});

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 12,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Expanded(
                child: _SummaryCard(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Total pengeluaran',
                  mainValue: formatRupiah(summary.totalExpense),
                  sub1: 'Bulan ini',
                  sub2: formatRupiah(summary.monthlyExpense),
                ),
              ),
              Expanded(
                child: _SummaryCard(
                  icon: Icons.credit_card_outlined,
                  label: 'Total pengeluaran kamu',
                  mainValue: formatRupiah(summary.myTotalExpense),
                  sub1: 'Bulan ini',
                  sub2: formatRupiah(summary.myMonthlyExpense),
                ),
              ),
            ],
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Expanded(
                child: _SummaryCard(
                  icon: Icons.receipt_long_outlined,
                  label: 'Total Split Bill',
                  mainValue: '${summary.splitBillCount} kali',
                ),
              ),
              Expanded(
                child: _SubscriptionCard(
                  countLabel: '${summary.topStoreCount}x',
                  storeLabel: summary.topStoreCount > 0
                      ? 'di ${summary.topStoreName}'
                      : 'Belum ada',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String mainValue;
  final String? sub1;
  final String? sub2;

  const _SummaryCard({
    required this.icon,
    required this.label,
    required this.mainValue,
    this.sub1,
    this.sub2,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: BoxBorder.all(color: CColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          CIconBox(
            icon: icon,
            iconColor: CColors.accent,
            backgroundColor: CColors.accent.withAlpha(25),
            size: 36,
            borderRadius: 10,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: CColors.textGray,
                    fontWeight: FontWeight(400),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    mainValue,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight(700),
                      color: CColors.text,
                    ),
                  ),
                ),
                if (sub1 != null)
                  Text(
                    sub1!,
                    style: TextStyle(
                      fontSize: 10,
                      color: CColors.textGray,
                      fontWeight: FontWeight(400),
                    ),
                  ),
                if (sub2 != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      sub2!,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight(600),
                        color: CColors.text,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  final String countLabel;
  final String storeLabel;

  const _SubscriptionCard({
    required this.countLabel,
    required this.storeLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: BoxBorder.all(color: CColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: CColors.accent.withAlpha(25),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              countLabel,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight(700),
                color: CColors.accent,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  'Tempat Langganan',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: CColors.textGray,
                    fontWeight: FontWeight(400),
                  ),
                ),
                Text(
                  storeLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight(700),
                    color: CColors.text,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────
// C. Join Split Bill Card
// ─────────────────────────────────────────────
class _JoinSplitBillCard extends StatefulWidget {
  final TextEditingController linkController;
  final Future<void> Function()? onJoined;

  const _JoinSplitBillCard({
    required this.linkController,
    this.onJoined,
  });

  @override
  State<_JoinSplitBillCard> createState() => _JoinSplitBillCardState();
}

class _JoinSplitBillCardState extends State<_JoinSplitBillCard> {
  final GroupService _groupService = GroupService();
  bool _searching = false;

  String _currentUserName() {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return '';
    final meta = user.userMetadata;
    final displayName = (meta?['displayName'] as String?)?.trim();
    if (displayName != null && displayName.isNotEmpty) {
      return displayName;
    }
    return (user.email ?? '').split('@').first.trim();
  }

  String? _currentUserAvatarUrl() {
    final user = Supabase.instance.client.auth.currentUser;
    final raw = (user?.userMetadata?['avatar_url'] as String?)?.trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  Future<void> _findGroup() async {
    if (_searching) return;
    final input = widget.linkController.text.trim();
    if (input.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Masukkan link atau token undangan terlebih dahulu.'),
          ),
        );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _searching = true);

    try {
      final group = await _groupService.resolveLink(input);
      if (!mounted) return;

      if (group.isClosed) {
        await showUndanganSalahDialog(
          context,
          title: 'Sesi Telah Berakhir',
          message: 'Sesi split bill ini sudah dihentikan oleh host.',
        );
        return;
      }

      final activeSession = ActiveSplitSessionService.notifier.value;
      final existingMemberId =
          (activeSession != null &&
                  activeSession.token == group.token &&
                  activeSession.memberId != null &&
                  group.memberById(activeSession.memberId) != null)
              ? activeSession.memberId
              : null;

      await showUndanganBenarDialog(
        context,
        group: group,
        initialMemberName: _currentUserName(),
        alreadyJoined: existingMemberId != null,
        onJoin: (memberName) async {
          String targetMemberId;
          var targetGroup = group;

          if (existingMemberId != null) {
            targetMemberId = existingMemberId;
          } else {
            final created = await _groupService.addMember(
              group.token,
              memberName,
              avatarUrl: _currentUserAvatarUrl(),
            );
            targetMemberId = created.memberId;
            targetGroup = created.group;
          }

          if (!mounted) return;
          Navigator.of(context).pop();
          widget.linkController.clear();
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SplitPage(
                groupToken: targetGroup.token,
                memberId: targetMemberId,
                initialGroup: targetGroup,
              ),
            ),
          );
          await widget.onJoined?.call();
        },
      );
    } on GroupException catch (error) {
      if (!mounted) return;
      await showUndanganSalahDialog(context, message: error.message);
    } catch (_) {
      if (!mounted) return;
      await showUndanganSalahDialog(context);
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            spacing: 10,
            children: [
              CIconBox(
                icon: Icons.link_rounded,
                iconColor: CColors.accent,
                backgroundColor: CColors.accent.withAlpha(25),
                size: 40,
                borderRadius: 10,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      'Bergabung ke Split Bill',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight(700),
                        color: CColors.text,
                      ),
                    ),
                    Text(
                      'Masukkan link atau token undangan dari teman anda',
                      style: TextStyle(
                        fontSize: 11,
                        color: CColors.textGray,
                        fontWeight: FontWeight(400),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5E7EB).withOpacity(0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: TextField(
                    controller: widget.linkController,
                    enabled: !_searching,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _findGroup(),
                    style: TextStyle(fontSize: 13, color: CColors.text),
                    decoration: InputDecoration(
                      hintText: 'Link undangan atau token sesi',
                      hintStyle: TextStyle(
                        fontSize: 12,
                        color: CColors.textGray,
                        fontWeight: FontWeight(400),
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 44,
                child: ElevatedButton(
                  onPressed: _searching ? null : _findGroup,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: CColors.accent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _searching
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Temukan',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────
// D & E. Riwayat Split Bill + List
// ─────────────────────────────────────────────
class _RiwayatSection extends StatelessWidget {
  final TextEditingController searchController;
  final List<_SplitBillHistory> items;
  final bool loading;
  final Future<void> Function() onRefresh;

  const _RiwayatSection({
    required this.searchController,
    required this.items,
    required this.loading,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ActiveSplitSession?>(
      valueListenable: ActiveSplitSessionService.notifier,
      builder: (context, activeSession, _) {
        final activeItem = activeSession == null
            ? null
            : _SplitBillHistory.fromActiveSession(activeSession);

        return ValueListenableBuilder<TextEditingValue>(
          valueListenable: searchController,
          builder: (context, searchValue, _) {
            final query = searchValue.text.trim().toLowerCase();
            final allItems = <_SplitBillHistory>[
              if (activeItem != null) activeItem,
              ...items,
            ];
            final filteredItems = query.isEmpty
                ? allItems
                : allItems
                    .where((item) => item.storeName.toLowerCase().contains(query))
                    .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            // Judul & jumlah riwayat
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Riwayat Split Bill',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight(700),
                    color: CColors.text,
                  ),
                ),
                Text(
                  query.isEmpty
                      ? 'Semua (${allItems.length})'
                      : 'Ditemukan (${filteredItems.length})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight(600),
                    color: CColors.accent,
                  ),
                ),
              ],
            ),

            // Search bar + clear + filter icon
            Container(
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: BoxBorder.all(color: CColors.border),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(Icons.search, color: CColors.accent, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: searchController,
                      textInputAction: TextInputAction.search,
                      style: TextStyle(fontSize: 13, color: CColors.text),
                      decoration: InputDecoration(
                        hintText: 'Cari judul tagihan',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: CColors.textGray,
                          fontWeight: FontWeight(400),
                        ),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (searchValue.text.isNotEmpty) ...[
                    GestureDetector(
                      onTap: searchController.clear,
                      child: Icon(
                        Icons.close_rounded,
                        color: CColors.textGray,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Icon(Icons.tune_rounded, color: CColors.textGray, size: 20),
                  const SizedBox(width: 12),
                ],
              ),
            ),

            // List riwayat
            if (loading && allItems.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (allItems.isEmpty)
              const Center(child: Text('Belum ada riwayat'))
            else if (filteredItems.isEmpty)
              const Center(child: Text('Tidak ada tagihan yang cocok'))
            else
              Column(
                spacing: 10,
                children: filteredItems
                    .map((item) => _RiwayatCard(item: item, onReturn: onRefresh))
                    .toList(),
              ),
          ],
        );
      },
    );
      },
    );
  }
}

// ─────────────────────────────────────────────
// Card item riwayat
// ─────────────────────────────────────────────
class _RiwayatCard extends StatelessWidget {
  final _SplitBillHistory item;
  final Future<void> Function()? onReturn;

  const _RiwayatCard({required this.item, this.onReturn});

  @override
  Widget build(BuildContext context) {
    final activeSession = item.activeSession;
    final canTap = activeSession != null || item.historyId != null;

    return GestureDetector(
      onTap: !canTap
          ? null
          : () async {
              if (activeSession != null) {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SplitPage(
                      groupToken: activeSession.token,
                      memberId: activeSession.memberId,
                      receipt: activeSession.group.receipt,
                      initialGroup: activeSession.token == null
                          ? activeSession.group
                          : null,
                    ),
                  ),
                );
                await onReturn?.call();
                return;
              }
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SplitPage(historyId: item.historyId),
                ),
              );
            },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: BoxBorder.all(
            color: item.isActiveSession
                ? CColors.accent.withAlpha(140)
                : CColors.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            // Baris atas: icon toko + nama + nominal & tanggal
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CIconBox(
                  icon: Icons.store_outlined,
                  iconColor: CColors.accent,
                  backgroundColor: CColors.accent.withAlpha(25),
                  size: 44,
                  borderRadius: 10,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        item.storeName,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight(700),
                          color: CColors.text,
                        ),
                      ),
                      Text(
                        item.createdBy,
                        style: TextStyle(
                          fontSize: 12,
                          color: item.isActiveSession
                              ? CColors.accent
                              : CColors.textGray,
                          fontWeight: item.isActiveSession
                              ? FontWeight(600)
                              : FontWeight(400),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 2,
                  children: [
                    Text(
                      item.nominal,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight(700),
                        color: CColors.text,
                      ),
                    ),
                    Text(
                      item.date,
                      style: TextStyle(
                        fontSize: 11,
                        color: CColors.textGray,
                        fontWeight: FontWeight(400),
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // Baris bawah: avatar stack + "Lihat Rincian"
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _AvatarMemberStack(
                    label: item.memberLabel,
                    memberCount: item.memberCount,
                    memberAvatarUrls: item.memberAvatarUrls,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(
                      item.isActiveSession ? 'Lanjutkan' : 'Lihat Rincian',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight(600),
                        color: CColors.accent,
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: CColors.accent,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// Avatar stack anggota
// ─────────────────────────────────────────────
class _AvatarMemberStack extends StatelessWidget {
  static const double _size = 28.0;
  final String label;
  final int memberCount;
  final List<String?> memberAvatarUrls;

  const _AvatarMemberStack({
    required this.label,
    required this.memberCount,
    this.memberAvatarUrls = const [],
  });

  @override
  Widget build(BuildContext context) {
    final visiblePersons = memberCount.clamp(0, 2);
    final hiddenCount = memberCount > 2 ? memberCount - 2 : 0;

    final avatars = <Widget>[
      for (var i = 0; i < visiblePersons; i++)
        _buildCircle(
          avatarUrl: i < memberAvatarUrls.length ? memberAvatarUrls[i] : null,
          child: const Icon(
            Icons.person,
            size: _size * 0.65,
            color: Color(0xFF9E9E9E),
          ),
        ),
      if (hiddenCount > 0)
        _buildCircle(
          child: Text(
            '$hiddenCount+',
            style: TextStyle(
              fontSize: _size * 0.38,
              fontWeight: FontWeight(600),
              color: Color(0xFF757575),
            ),
          ),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        if (avatars.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < avatars.length; i++)
                Align(
                  widthFactor: i == avatars.length - 1 ? 1.0 : 0.72,
                  child: avatars[i],
                ),
            ],
          ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            color: CColors.textGray,
            fontWeight: FontWeight(400),
          ),
        ),
      ],
    );
  }

  Widget _buildCircle({String? avatarUrl, required Widget child}) {
    final trimmedUrl = avatarUrl?.trim();
    final hasAvatar = trimmedUrl != null && trimmedUrl.isNotEmpty;

    return Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        color: const Color(0xFFD9D9D9),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: hasAvatar
          ? ClipOval(
              child: Image.network(
                trimmedUrl,
                width: _size - 4,
                height: _size - 4,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(child: child),
              ),
            )
          : Center(child: child),
    );
  }
}
