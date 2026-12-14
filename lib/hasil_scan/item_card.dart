import 'package:billin/common/c_colors.dart';
import 'package:flutter/material.dart';

class ItemCard extends StatelessWidget {
  final String itemName;
  final String subtext;
  final String price;
  final String? warningText;
  final VoidCallback onPressed;

  const ItemCard({
    super.key,
    required this.itemName,
    required this.subtext,
    required this.price,
    this.warningText,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    // TODO: implement build
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                // mainAxisSize: MainAxisSize.max,
                children: [
                  Text(
                    itemName,
                    style: TextStyle(
                      fontWeight: FontWeight(600),
                      fontSize: 14,
                      // overflow: TextOverflow.clip,
                    ),
                  ),
                  Text(
                    subtext,
                    style: TextStyle(
                      fontWeight: FontWeight(400),
                      fontSize: 12,
                      color: CColors.textGray,
                    ),
                  ),
                  if (warningText != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 14,
                          color: CColors.danger,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            warningText!,
                            style: TextStyle(
                              fontWeight: FontWeight(500),
                              fontSize: 11,
                              color: CColors.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            // Spacer(),
            Text(
              price,
              style: TextStyle(fontWeight: FontWeight(600), fontSize: 14),
            ),
            IconButton(
              onPressed: onPressed,
              icon: Icon(
                Icons.edit_outlined,
                size: 20,
                color: CColors.textGray,
              ),
            ),
          ],
        ),
        Divider(color: CColors.border),
      ],
    );
  }
}
