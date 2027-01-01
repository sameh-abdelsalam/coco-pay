import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../language.dart';
import '../theme/coco_theme.dart';

/// The platform's contact links (owner, 2026-11-26): WhatsApp with its official icon and brand
/// green, Facebook, and the website. Set the addresses in [cocoContacts]; an empty one is hidden.
class CocoContacts {
  const CocoContacts({required this.whatsapp, required this.facebook, required this.website});

  /// International digits without + (for example 201000000000).
  final String whatsapp;
  final String facebook;
  final String website;
}

const cocoContacts = CocoContacts(whatsapp: '201035036657', facebook: 'https://www.facebook.com/CocoOrders', website: 'https://cocoorders.com');

const privacyUrl = 'https://cocoorders.com/coco-pay-privacy';

void openPrivacy() => launchUrl(Uri.parse(privacyUrl), mode: LaunchMode.externalApplication).ignore();

class ContactLinks extends StatelessWidget {
  const ContactLinks({super.key});

  @override
  Widget build(BuildContext context) {
    final c = cocoContacts;
    final links = [
      if (c.whatsapp.isNotEmpty) (FontAwesomeIcons.whatsapp, const Color(0xFF25D366), tr('واتساب', 'WhatsApp'), 'https://wa.me/${c.whatsapp}'),
      if (c.facebook.isNotEmpty) (FontAwesomeIcons.facebookF, const Color(0xFF1877F2), tr('فيسبوك', 'Facebook'), c.facebook),
      if (c.website.isNotEmpty) (LucideIcons.globe, CocoColors.text, tr('الموقع', 'Website'), c.website),
    ];
    return Column(children: [
      Text(tr('تواصل مع CoCo Orders', 'Contact CoCo Orders'), style: TextStyle(fontSize: 13, color: CocoColors.muted)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (icon, color, label, url) in links)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Semantics(
              button: true,
              label: label,
              child: Material(
                color: CocoColors.surface,
                shape: const CircleBorder(side: BorderSide(color: CocoColors.border)),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).ignore(),
                  child: SizedBox.square(dimension: 50, child: Icon(icon, size: 22, color: color)),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      TextButton(onPressed: openPrivacy, child: Text(tr('سياسة الخصوصية', 'Privacy policy'))),
    ]);
  }
}
