import 'package:billin/common/c_colors.dart';
import 'package:billin/common/c_container.dart';
import 'package:billin/common/c_icon_box.dart';
import 'package:billin/common/currency_formatter.dart';
import 'package:billin/common/navbar.dart';
import 'package:billin/profile/profile_page.dart';
import 'package:billin/scan/scan_flow.dart';
import 'package:billin/split_page.dart';
import 'package:billin/undangan/undangan_benar.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────
// Data model lokal untuk Riwayat Split Bill
// ─────────────────────────────────────────────
class _SplitBillHistory {
  final dynamic historyId;
  final String storeName;
  final String createdBy;
  final String nominal;
  final String date;
  final String memberLabel;
  final int memberCount;

  const _SplitBillHistory({
    required this.historyId,
    required this.storeName,
    required this.createdBy,
    required this.nominal,
    required this.date,
    required this.memberLabel,
    required this.memberCount,
  });

  // Ubah 1 baris data dari Supabase jadi objek ini
  factory _SplitBillHistory.fromMap(Map<String, dynamic> m) {
    final dt = DateTime.tryParse('${m['tanggal']}')?.toLocal();
    final tgl = dt == null ? '-' : '${dt.day}/${dt.month}/${dt.year}';

    final rawItems = m['item'] as List? ?? const [];
    var itemsSubtotal = 0.0;
    for (final rawItem in rawItems) {
      if (rawItem is! Map) continue;
      final qty = (rawItem['jumlah_beli'] as num?)?.toDouble() ?? 0;
      final price = (rawItem['harga_satuan'] as num?)?.toDouble() ?? 0;
      itemsSubtotal += qty * price;
    }
    final pajak = (m['pajak'] as num?)?.toDouble() ?? 0;
    final diskon = (m['diskon'] as num?)?.toDouble() ?? 0;
    final biaya_layanan = (m['biaya_layanan'] as num?)?.toDouble() ?? 0;
    final grandTotal = (itemsSubtotal + pajak + biaya_layanan - diskon).round();

    final rawMembers = m['anggota'] as List? ?? const [];
    final memberNames = <String>[];
    for (final rawMember in rawMembers) {
      if (rawMember is! Map) continue;
      final name = (rawMember['nama_anggota'] as String?)?.trim() ?? '';
      if (name.isNotEmpty) {
        memberNames.add(name);
      }
    }

    final memberLabel = switch (memberNames.length) {
      0 => '-',
      1 => memberNames.first,
      _ => '${memberNames.first} dan ${memberNames.length - 1} lainnya',
    };

    return _SplitBillHistory(
      historyId: m['id_history'],
      storeName: m['judul_tagihan'] ?? '-',
      createdBy: 'Dibuat oleh Anda',
      nominal: formatRupiah(grandTotal),
      date: tgl,
      memberLabel: memberLabel,
      memberCount: memberNames.length,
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
  }

  Future<void> _loadHistory() async {
    try {
      final client = Supabase.instance.client;
      final userId = client.auth.currentUser?.id;
      if (userId == null) return;

      final data = await client
          .from('history')
          .select('*, anggota(nama_anggota), item(jumlah_beli, harga_satuan)')
          .eq('id_user', userId)
          .order('tanggal', ascending: false);

      if (!mounted) return;
      setState(() {
        _history = data
            .map<_SplitBillHistory>(_SplitBillHistory.fromMap)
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
    setState(() {
      _loadHistory();
    });
  }

  @override
  Widget build(BuildContext context) {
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
              const _DashboardGrid(),
              _JoinSplitBillCard(linkController: _linkController),
              _RiwayatSection(
                searchController: _searchController,
                items: _history,
                loading: _loading,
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
  const _DashboardGrid();

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 12,
      children: const [
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: _SummaryCard(
                icon: Icons.account_balance_wallet_outlined,
                label: 'Total pengeluaran',
                mainValue: 'Rp. 2.090.158',
                sub1: 'Bulan ini',
                sub2: 'Rp. 421.550',
              ),
            ),
            Expanded(
              child: _SummaryCard(
                icon: Icons.credit_card_outlined,
                label: 'Total pengeluaran kamu',
                mainValue: 'Rp. 351.500',
                sub1: 'Bulan ini',
                sub2: 'Rp. 91.550',
              ),
            ),
          ],
        ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: _SummaryCard(
                icon: Icons.receipt_long_outlined,
                label: 'Total Split Bill',
                mainValue: '34 kali',
              ),
            ),
            Expanded(child: _SubscriptionCard()),
          ],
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: CColors.textGray,
                    fontWeight: FontWeight(400),
                  ),
                ),
                Text(
                  mainValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight(700),
                    color: CColors.text,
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
                  Text(
                    sub2!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight(600),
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

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard();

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
              '12x',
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: CColors.textGray,
                    fontWeight: FontWeight(400),
                  ),
                ),
                Text(
                  'di Toko Roti Ceri',
                  maxLines: 1,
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
class _JoinSplitBillCard extends StatelessWidget {
  final TextEditingController linkController;

  const _JoinSplitBillCard({required this.linkController});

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
                      'Masukkan link undangan yang dibagikan oleh teman anda',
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
                    controller: linkController,
                    style: TextStyle(fontSize: 13, color: CColors.text),
                    decoration: InputDecoration(
                      hintText: 'www.linkundanganmakan.com',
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
                  onPressed: () {
                    showUndanganBenarDialog(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: CColors.accent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Temukan',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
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

  const _RiwayatSection({
    required this.searchController,
    required this.items,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        // Judul & "Semua (18)"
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
              'Semua (18)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight(600),
                color: CColors.accent,
              ),
            ),
          ],
        ),

        // Search bar + filter icon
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
              Icon(Icons.tune_rounded, color: CColors.textGray, size: 20),
              const SizedBox(width: 12),
            ],
          ),
        ),

        // List riwayat
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (items.isEmpty)
          const Center(child: Text('Belum ada riwayat'))
        else
          Column(
            spacing: 10,
            children: items.map((item) => _RiwayatCard(item: item)).toList(),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
// Card item riwayat
// ─────────────────────────────────────────────
class _RiwayatCard extends StatelessWidget {
  final _SplitBillHistory item;

  const _RiwayatCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: item.historyId == null
            ? null
            : () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        SplitPage(historyId: item.historyId),
                  ),
                );
              },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: BoxBorder.all(color: CColors.border),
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
                          color: CColors.textGray,
                          fontWeight: FontWeight(400),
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
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(
                      'Lihat Rincian',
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

  const _AvatarMemberStack({required this.label, required this.memberCount});

  @override
  Widget build(BuildContext context) {
    final visiblePersons = memberCount.clamp(0, 2);
    final hiddenCount = memberCount > 2 ? memberCount - 2 : 0;

    final avatars = <Widget>[
      for (var i = 0; i < visiblePersons; i++)
        _buildCircle(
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

  Widget _buildCircle({required Widget child}) {
    return Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        color: const Color(0xFFD9D9D9),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Center(child: child),
    );
  }
}
