import 'package:billin/common/c_colors.dart';
import 'package:billin/common/c_icon_box.dart';
import 'package:billin/common/c_store_card.dart';
import 'package:billin/common/currency_formatter.dart';
import 'package:billin/model/group.dart';
import 'package:flutter/material.dart';

class UndanganBenarDialog extends StatefulWidget {
  final GroupData group;
  final String? initialMemberName;
  final bool alreadyJoined;
  final Future<void> Function(String memberName)? onJoin;
  final VoidCallback? onClose;

  const UndanganBenarDialog({
    super.key,
    required this.group,
    this.initialMemberName,
    this.alreadyJoined = false,
    this.onJoin,
    this.onClose,
  });

  @override
  State<UndanganBenarDialog> createState() => _UndanganBenarDialogState();
}

class _UndanganBenarDialogState extends State<UndanganBenarDialog> {
  late final TextEditingController _nameController;
  bool _joining = false;
  String? _error;

  bool get _needsNameInput =>
      !widget.alreadyJoined &&
      (widget.initialMemberName == null ||
          widget.initialMemberName!.trim().isEmpty);

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.initialMemberName?.trim() ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _handleJoin() async {
    if (_joining) return;
    final onJoin = widget.onJoin;
    if (onJoin == null) return;

    final name = widget.alreadyJoined
        ? (widget.initialMemberName?.trim() ?? '')
        : _nameController.text.trim();

    if (!widget.alreadyJoined && name.isEmpty) {
      setState(() => _error = 'Masukkan nama kamu terlebih dahulu.');
      return;
    }

    setState(() {
      _joining = true;
      _error = null;
    });

    try {
      await onJoin(name);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _joining = false);
      }
    }
  }

  Widget _buildHeader() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            color: CColors.successLight,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Center(
            child: Container(
              width: 65,
              height: 65,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: CColors.success, width: 4),
              ),
              child: Center(
                child: Icon(
                  Icons.check_rounded,
                  color: CColors.success,
                  size: 36,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: 16),
        Text(
          "Split Bill Ditemukan",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight(700),
            color: CColors.success,
          ),
        ),
        SizedBox(height: 8),
        Text(
          "Bergabung untuk membagi tagihan belanja anda bersama teman-teman",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight(400),
            color: CColors.textGray,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final receipt = widget.group.receipt;
    final storeTitle = receipt.merchantName.trim().isEmpty
        ? 'Split Bill'
        : receipt.merchantName.trim();
    final hostName = widget.group.host?.name.trim();
    final hostSubtitle = (hostName == null || hostName.isEmpty)
        ? 'Dibuat oleh Host'
        : 'Dibuat oleh $hostName';

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 390),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Stack(
            children: [
              SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 28, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(),
                    SizedBox(height: 18),
                    Divider(color: CColors.border, height: 1),
                    SizedBox(height: 18),
                    CStoreCard(
                      title: storeTitle,
                      subtitle: hostSubtitle,
                      leading: CIconBox(
                        icon: Icons.store_outlined,
                        iconColor: CColors.accent,
                        backgroundColor: CColors.accent.withAlpha(45),
                        size: 52,
                        borderRadius: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Ringkasan Item",
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight(700),
                              color: CColors.text,
                            ),
                          ),
                          SizedBox(height: 8),
                          _RingkasanRow(
                            label: "Subtotal (${receipt.items.length} item)",
                            amount: formatRupiah(receipt.subtotal),
                          ),
                          _RingkasanRow(
                            label: "Pajak",
                            amount: formatRupiah(receipt.tax),
                          ),
                          if (receipt.serviceCharge > 0)
                            _RingkasanRow(
                              label: "Biaya Layanan",
                              amount: formatRupiah(receipt.serviceCharge),
                            ),
                          _RingkasanRow(
                            label: "Diskon",
                            amount: receipt.discounts > 0
                                ? "- ${formatRupiah(receipt.discounts)}"
                                : formatRupiah(0),
                          ),
                          Divider(color: CColors.border, height: 14),
                          _RingkasanRow(
                            label: "Grand Total",
                            amount: formatRupiah(receipt.grandTotal),
                            isBold: true,
                            color: CColors.accent,
                          ),
                          if (_needsNameInput) ...[
                            SizedBox(height: 12),
                            TextField(
                              controller: _nameController,
                              enabled: !_joining,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _handleJoin(),
                              onChanged: (_) {
                                if (_error != null) {
                                  setState(() => _error = null);
                                }
                              },
                              style: TextStyle(
                                fontSize: 13,
                                color: CColors.text,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Masukkan nama kamu',
                                hintStyle: TextStyle(
                                  fontSize: 12,
                                  color: CColors.textGray,
                                ),
                                filled: true,
                                fillColor: const Color(0xFFF3F4F6),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ],
                          if (_error != null) ...[
                            SizedBox(height: 8),
                            Text(
                              _error!,
                              style: TextStyle(
                                fontSize: 12,
                                color: CColors.dangerRed,
                              ),
                            ),
                          ],
                          SizedBox(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: _AvatarStack(
                                  members: widget.group.members,
                                ),
                              ),
                              SizedBox(width: 8),
                              ElevatedButton(
                                onPressed: _joining ? null : _handleJoin,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: CColors.accent,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: _joining
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Text(
                                        widget.alreadyJoined
                                            ? "Lanjutkan Sesi"
                                            : "Bergabung Sekarang",
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight(600),
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  onPressed: _joining
                      ? null
                      : (widget.onClose ?? () => Navigator.of(context).pop()),
                  icon: Icon(
                    Icons.close,
                    size: 18,
                    color: CColors.textGray.withAlpha(128),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> showUndanganBenarDialog<T>(
  BuildContext context, {
  required GroupData group,
  String? initialMemberName,
  bool alreadyJoined = false,
  Future<void> Function(String memberName)? onJoin,
  VoidCallback? onClose,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: Color(0x66000000),
    builder: (context) => UndanganBenarDialog(
      group: group,
      initialMemberName: initialMemberName,
      alreadyJoined: alreadyJoined,
      onJoin: onJoin,
      onClose: onClose,
    ),
  );
}

class _RingkasanRow extends StatelessWidget {
  final String label;
  final String amount;
  final bool isBold;
  final Color? color;

  const _RingkasanRow({
    required this.label,
    required this.amount,
    this.isBold = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = color ?? CColors.text;
    final fontWeight = isBold ? FontWeight(700) : FontWeight(400);
    final nominalWeight = isBold ? FontWeight(700) : FontWeight(500);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: fontWeight,
                color: textColor,
              ),
            ),
          ),
          SizedBox(width: 8),
          Text(
            amount,
            style: TextStyle(
              fontSize: 14,
              fontWeight: nominalWeight,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarStack extends StatelessWidget {
  static const double size = 28;
  final List<GroupMember> members;

  const _AvatarStack({required this.members});

  @override
  Widget build(BuildContext context) {
    final visibleMembers = members.take(2).toList();
    final remainingCount = members.length - visibleMembers.length;
    final List<Widget> avatars = [
      for (final member in visibleMembers)
        _buildAvatarCircle(
          backgroundColor: CColors.memberColor(member.colorIndex).withAlpha(35),
          child: Icon(
            Icons.person,
            size: size * 0.65,
            color: CColors.memberColor(member.colorIndex),
          ),
        ),
    ];

    if (remainingCount > 0) {
      avatars.add(
        _buildAvatarCircle(
          child: Text(
            "$remainingCount+",
            style: TextStyle(
              fontSize: size * 0.38,
              fontWeight: FontWeight(600),
              color: Color(0xFF757575),
            ),
          ),
        ),
      );
    }

    final label = switch (members.length) {
      0 => 'Belum ada anggota',
      1 => members.first.name,
      _ => '${members.first.name} dan ${members.length - 1} orang lainnya',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (avatars.isNotEmpty) ...[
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
          SizedBox(height: 4),
        ],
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

  Widget _buildAvatarCircle({
    required Widget child,
    Color backgroundColor = const Color(0xFFD9D9D9),
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Center(child: child),
    );
  }
}
