import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../language.dart';
import '../theme/coco_theme.dart';
import '../widgets/appear.dart';

/// The intro shown each time the app opens (owner, 2026-11-26): four marketing screens with unDraw
/// illustrations (free for commercial use, recolored to the brand green, in assets/illustrations).
/// The copy is Egyptian colloquial by the owner's choice (an exception to the formal Arabic rule,
/// for these screens only). Skip closes it this time; "don't show again" closes it for good.

class _Page {
  const _Page(this.image, this.title, this.text);
  final String image;
  final String title;
  final String text;
}

List<_Page> get _pages => [
  _Page('assets/illustrations/intro_1.svg', tr('استغنى عن بوابات الدفع', 'No payment gateway needed'), tr('العميل يحوّل على محفظتك على طول، من غير عمولة.', 'Customers pay straight to your wallet, with no commission.')),
  _Page('assets/illustrations/intro_2.svg', tr('التطبيق بيقرا رسالة التحويل', 'The app reads the transfer message'), tr('بياخد المبلغ وآخر أرقام العملية لوحده.', 'It takes the amount and the last digits by itself.')),
  _Page('assets/illustrations/intro_3.svg', tr('الطلب يتأكد في ساعتها', 'The order is confirmed at once'), tr('من غير سكرين شوت ولا مراجعة بإيدك.', 'No screenshots and no checking by hand.')),
  _Page('assets/illustrations/intro_4.svg', tr('بياناتك في أمان', 'Your messages stay private'), tr('التطبيق بيقرا رسايل المحافظ والبنوك اللي تختارها بس، ونص الرسالة مبيخرجش من هاتفك.', "The app reads only the wallets and banks you choose, and a message's text never leaves your phone.")),
];

const _hideKey = 'coco_intro_hidden';

/// True when the merchant chose "don't show again".
Future<bool> introHidden() async => (await SharedPreferences.getInstance()).getBool(_hideKey) ?? false;

class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  final _pager = PageController();
  // Page changes run on our own controller so they keep their motion when the phone's animations
  // are off (see appear.dart); the PageView itself is still swipeable.
  late final AnimationController _move;

  @override
  void initState() {
    super.initState();
    _move = cocoController(this, const Duration(milliseconds: 380));
  }
  int _index = 0;

  @override
  void dispose() {
    _move.dispose();
    _pager.dispose();
    super.dispose();
  }

  Future<void> _go(int to) async {
    if (to < 0 || to >= _pages.length) return;
    final from = _pager.page ?? _index.toDouble();
    final curve = CurvedAnimation(parent: _move, curve: CocoMotion.curve);
    void step() => _pager.jumpTo(lerpDouble(from, to.toDouble(), curve.value)! * _pager.position.viewportDimension);
    _move.addListener(step);
    await _move.forward(from: 0);
    _move.removeListener(step);
  }

  Future<void> _hideForGood() async {
    await (await SharedPreferences.getInstance()).setBool(_hideKey, true);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final last = _index == _pages.length - 1;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Row(children: [
              _TopButton(label: tr('تخطّي', 'Skip'), onTap: widget.onDone),
              const Spacer(),
              _TopButton(label: tr('متظهرش تاني', "Don't show again"), onTap: _hideForGood, muted: true),
            ]),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pager,
              itemCount: _pages.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => _IntroPage(page: _pages[i], active: i == _index),
            ),
          ),
          _Dots(count: _pages.length, index: _index),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            // «التالي» on the right; «السابق» (an icon) on its left, taking no space on the first
            // screen and sliding in from the second, while «التالي» narrows (owner, 2026-11-26).
            child: Row(children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(CocoRadius.surface),
                    boxShadow: const [BoxShadow(color: Color(0x33C6F432), blurRadius: 18, offset: Offset(0, 8))],
                  ),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CocoRadius.surface)),
                    ),
                    onPressed: last ? widget.onDone : () => _go(_index + 1),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(last ? tr('يلا نبدأ', 'Get started') : tr('التالي', 'Next')),
                      const SizedBox(width: 8),
                      Icon(last ? LucideIcons.check : (arabic ? LucideIcons.arrowLeft : LucideIcons.arrowRight), size: 20),
                    ]),
                  ),
                ),
              ),
              AnimatedSize(
                duration: CocoMotion.base,
                curve: CocoMotion.curve,
                child: _index == 0
                    ? const SizedBox(height: 56)
                    : Padding(
                        padding: const EdgeInsetsDirectional.only(start: 12),
                        child: Semantics(
                          button: true,
                          label: tr('السابق', 'Previous'),
                          child: Material(
                            color: CocoColors.surface,
                            shape: const CircleBorder(side: BorderSide(color: CocoColors.border)),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => _go(_index - 1),
                              child: SizedBox.square(dimension: 56, child: Icon(arabic ? LucideIcons.arrowRight : LucideIcons.arrowLeft, color: CocoColors.text)),
                            ),
                          ),
                        ),
                      ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// One intro screen: the illustration, then the title and one short line. The page appears in one
/// soft move each time it becomes the current page.
class _IntroPage extends StatelessWidget {
  const _IntroPage({required this.page, required this.active});
  final _Page page;
  final bool active;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Appear(
          key: ValueKey('${page.image}$active'),
          // Smaller and centered (owner, 2026-11-26): the illustration, then the title and line under it.
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(height: 200, child: SvgPicture.asset(page.image, fit: BoxFit.contain)),
              const SizedBox(height: 26),
              Text(page.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w400, height: 1.3)),
              const SizedBox(height: 8),
              Text(page.text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: CocoColors.text2, height: 1.7)),
            ]),
          ),
        ),
      );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});
  final int count;
  final int index;

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: CocoMotion.base,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 24 : 8,
            height: 8,
            decoration: BoxDecoration(color: i == index ? CocoColors.brand : CocoColors.border, borderRadius: BorderRadius.circular(CocoRadius.badge)),
          ),
      ]);
}

class _TopButton extends StatelessWidget {
  const _TopButton({required this.label, required this.onTap, this.muted = false});
  final String label;
  final VoidCallback onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: muted ? CocoColors.muted : CocoColors.text,
          textStyle: const TextStyle(fontFamily: cocoFont, fontFamilyFallback: cocoFontFallback, fontSize: 15, fontWeight: FontWeight.w400),
        ),
        child: Text(label),
      );
}
