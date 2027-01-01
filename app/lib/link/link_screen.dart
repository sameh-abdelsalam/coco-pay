import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../api/api_client.dart';
import '../theme/coco_theme.dart';
import '../widgets/app_header.dart';
import '../widgets/appear.dart';
import '../widgets/coco_route.dart';
import '../widgets/coco_sheet.dart';
import '../widgets/contact_links.dart';
import '../widgets/list_row.dart';
import 'session.dart';

/// Linking this phone to a store: scan the QR from the store's dashboard, or paste its link. The
/// dashboard's own button opens the app with the same code (see AppLinks in main.dart).
class LinkScreen extends StatelessWidget {
  const LinkScreen({super.key, required this.session});
  final Session session;

  Future<void> _scan(BuildContext context) async {
    final code = await Navigator.of(context).push(CocoRoute<PairCode>(const ScanScreen()));
    if (code != null && context.mounted) await confirmLink(context, session, code);
  }

  Future<void> _paste(BuildContext context) async {
    final code = PairCode.parse((await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '');
    if (!context.mounted) return;
    if (code != null) return confirmLink(context, session, code);
    await showCocoSheet<void>(
      context,
      const CocoSheet(tone: SheetTone.info, icon: LucideIcons.clipboard, title: 'لا يوجد رابط منسوخ', message: 'انسخ رابط الربط من لوحة المتجر أولًا، ثم اضغط «لصق رابط الربط».', action: 'حسنًا'),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Appear(
          child: SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 24), children: [
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(color: CocoColors.brand, borderRadius: BorderRadius.circular(CocoRadius.surface)),
                  child: const Icon(LucideIcons.walletCards, color: CocoColors.onBrand, size: 34),
                ),
              ),
              const SizedBox(height: 18),
              const BrandName(size: 26),
              const SizedBox(height: 6),
              const Text('تأكيد تحويلات المحافظ والبنوك تلقائيًا', textAlign: TextAlign.center, style: TextStyle(color: CocoColors.text2, fontSize: 15)),
              const SizedBox(height: 32),
              const ScreenHeading(title: 'ربط الهاتف بالمتجر', description: 'افتح صفحة كوكو باي في لوحة المتجر واضغط «ربط هاتف»، ثم امسح الكود الظاهر. الكود يعمل مرة واحدة ولمدة 10 دقائق.'),
              FilledButton.icon(onPressed: () => _scan(context), icon: const Icon(LucideIcons.qrCode, size: 20), label: const Text('مسح الكود')),
              const SizedBox(height: 10),
              TextButton(onPressed: () => _paste(context), child: const Text('لصق رابط الربط')),
              const SizedBox(height: 28),
              const ContactLinks(),
            ]),
          ),
        ),
      );
}

/// Asks before linking, with the store's name and the server's address: a link from a stranger
/// would send this phone's transfers to them.
Future<void> confirmLink(BuildContext context, Session session, PairCode code) async {
  final nav = Navigator.of(context);
  Future<void> failed(Object e) => showCocoSheet<void>(
        context,
        CocoSheet(tone: SheetTone.error, title: 'تعذّر الربط', message: e is ApiError ? e.message : 'حدث خطأ غير متوقع. حاول مرة أخرى.', action: 'حسنًا'),
      );

  final String store;
  showCocoSheet<void>(context, const CocoSheet(tone: SheetTone.progress, title: 'جارٍ قراءة الكود'));
  try {
    store = await session.storeOf(code);
    nav.pop();
  } catch (e) {
    nav.pop();
    if (context.mounted) await failed(e);
    return;
  }
  if (!context.mounted) return;
  final now = session.link;
  final yes = await showCocoSheet<bool>(
    context,
    CocoSheet(
      tone: SheetTone.info,
      icon: LucideIcons.link,
      title: 'ربط هذا الهاتف بمتجر «$store»؟',
      message: 'يرسل الهاتف مبلغ كل تحويل وآخر أرقام عمليته إلى ${Uri.parse(code.server).host}.'
          '${now == null ? '' : '\nيُفك ربطه بمتجر «${now.store}»، وتُحذف تحويلاته من هذا الهاتف.'}',
      action: 'ربط الهاتف',
      secondary: 'إلغاء',
    ),
  );
  if (yes != true || !context.mounted) return;
  showCocoSheet<void>(context, const CocoSheet(tone: SheetTone.progress, title: 'جارٍ ربط الهاتف'));
  try {
    await session.pair(code);
    nav.pop();
  } catch (e) {
    nav.pop();
    if (context.mounted) await failed(e);
  }
}

/// The camera, until it reads a linking code. Any other QR says so and the camera goes on.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _done = false;
  bool _wrong = false;

  void _read(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final code = PairCode.parse(b.rawValue ?? '');
      if (code != null) {
        _done = true;
        Navigator.of(context).pop(code);
        return;
      }
    }
    if (!_wrong && capture.barcodes.isNotEmpty) setState(() => _wrong = true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          const ScreenBar(title: 'مسح الكود'),
          Expanded(
            child: MobileScanner(
              onDetect: _read,
              errorBuilder: (_, __, ___) => const Padding(
                padding: EdgeInsets.all(16),
                child: Column(children: [
                  EmptyCard(icon: LucideIcons.cameraOff, title: 'الكاميرا غير متاحة', message: 'اسمح للتطبيق باستخدام الكاميرا ثم افتح هذه الصفحة مرة أخرى، أو انسخ رابط الربط والصقه.'),
                  SizedBox(height: 10),
                  OutlinedButton(onPressed: openAppSettings, child: Text('فتح الإعدادات')),
                ]),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                _wrong ? 'هذا ليس كود ربط كوكو باي. امسح الكود الظاهر في لوحة المتجر.' : 'وجّه الكاميرا إلى الكود في لوحة المتجر.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: _wrong ? CocoColors.warning : CocoColors.text2),
              ),
            ),
          ),
        ]),
      );
}
