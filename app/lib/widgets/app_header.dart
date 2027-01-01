import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../language.dart';
import '../theme/coco_theme.dart';

/// The logo: the text «كوكو باي», «كوكو» in lime, with الحروف المرسلة (ss01), like the site's.
class BrandName extends StatelessWidget {
  const BrandName({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(style: TextStyle(fontSize: size, fontWeight: FontWeight.w500, fontFeatures: const [FontFeature.enable('ss01')]), children: [
          TextSpan(text: tr('كوكو', 'CoCo'), style: const TextStyle(color: CocoColors.brand)),
          const TextSpan(text: ' '),
          TextSpan(text: tr('باي', 'Pay'), style: const TextStyle(color: CocoColors.text)),
        ]),
        textAlign: TextAlign.center,
      );
}

/// The top header of the linked app: search on the right and the logo in the middle.
class AppHeader extends StatelessWidget {
  const AppHeader({super.key, required this.onSearch});
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(16, MediaQuery.viewPaddingOf(context).top + 8, 16, 8),
        decoration: const BoxDecoration(color: CocoColors.surface, border: Border(bottom: BorderSide(color: CocoColors.border))),
        child: Row(children: [
          _HeaderButton(icon: LucideIcons.search, label: tr('بحث', 'Search'), onTap: onSearch),
          const Expanded(child: BrandName()),
          const SizedBox(width: 46),
        ]),
      );
}

/// The top bar of a page opened over the app: back, and the page's name.
class ScreenBar extends StatelessWidget {
  const ScreenBar({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsetsDirectional.fromSTEB(16, MediaQuery.viewPaddingOf(context).top + 8, 8, 10),
        decoration: const BoxDecoration(color: CocoColors.surface, border: Border(bottom: BorderSide(color: CocoColors.border))),
        child: Row(children: [
          IconButton(tooltip: tr('رجوع', 'Back'), onPressed: () => Navigator.of(context).pop(), icon: Icon(arabic ? LucideIcons.arrowRight : LucideIcons.arrowLeft, color: CocoColors.text)),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w400)),
        ]),
      );
}

/// A plain header icon, without a box around it (owner, 2026-11-26); the tap area stays 46 wide.
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.square(dimension: 46, child: Icon(icon, size: 24, color: CocoColors.text)),
        ),
      );
}
