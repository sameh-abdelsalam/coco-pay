import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../language.dart';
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
      CocoSheet(tone: SheetTone.info, icon: LucideIcons.clipboard, title: tr('لا يوجد رابط منسوخ', 'No link copied'), message: tr('انسخ رابط الربط من لوحة المتجر أولًا، ثم اضغط «لصق رابط الربط».', 'Copy the linking address from the store dashboard first, then tap “Paste the link”.'), action: tr('حسنًا', 'OK')),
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
              Text(tr('تأكيد تحويلات المحافظ والبنوك تلقائيًا', 'Confirms wallet and bank transfers automatically'), textAlign: TextAlign.center, style: TextStyle(color: CocoColors.text2, fontSize: 15)),
              const SizedBox(height: 32),
              ScreenHeading(title: tr('ربط الهاتف بالمتجر', 'Link this phone to a store'), description: tr('افتح صفحة كوكو باي في لوحة المتجر واضغط «ربط هاتف»، ثم امسح الكود الظاهر. الكود يعمل مرة واحدة ولمدة 10 دقائق.', 'Open the CoCo Pay page in the store dashboard, press “Link a phone”, then scan the code shown. A code works once, for 10 minutes.')),
              FilledButton.icon(onPressed: () => _scan(context), icon: const Icon(LucideIcons.qrCode, size: 20), label: Text(tr('مسح الكود', 'Scan the code'))),
              const SizedBox(height: 10),
              TextButton(onPressed: () => _paste(context), child: Text(tr('لصق رابط الربط', 'Paste the link'))),
              TextButton(onPressed: session.startDemo, child: Text(tr('جرّب التطبيق من غير ربط', 'Try the app without linking'))),
              const SizedBox(height: 20),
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
        CocoSheet(tone: SheetTone.error, title: tr('تعذّر الربط', 'Linking failed'), message: e is ApiError ? e.message : tr('حدث خطأ غير متوقع. حاول مرة أخرى.', 'Something went wrong. Try again.'), action: tr('حسنًا', 'OK')),
      );

  final String store;
  showCocoSheet<void>(context, CocoSheet(tone: SheetTone.progress, title: tr('جارٍ قراءة الكود', 'Reading the code')));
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
      title: tr('ربط هذا الهاتف بمتجر «$store»؟', 'Link this phone to “$store”?'),
      message: tr('يرسل الهاتف مبلغ كل تحويل وآخر أرقام عمليته إلى ${Uri.parse(code.server).host}.', 'The phone sends the amount and last digits of each transfer to ${Uri.parse(code.server).host}.') +
          '${now == null ? '' : tr('\nيُفك ربطه بمتجر «${now.storeName}»، وتُحذف تحويلاته من هذا الهاتف.', '\nIt is unlinked from “${now.storeName}”, and its transfers are removed from this phone.')}',
      action: tr('ربط الهاتف', 'Link the phone'),
      secondary: tr('إلغاء', 'Cancel'),
    ),
  );
  if (yes != true || !context.mounted) return;
  showCocoSheet<void>(context, CocoSheet(tone: SheetTone.progress, title: tr('جارٍ ربط الهاتف', 'Linking the phone')));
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
          ScreenBar(title: tr('مسح الكود', 'Scan the code')),
          Expanded(
            child: MobileScanner(
              onDetect: _read,
              errorBuilder: (_, __, ___) => Padding(
                padding: EdgeInsets.all(16),
                child: Column(children: [
                  EmptyCard(icon: LucideIcons.cameraOff, title: tr('الكاميرا غير متاحة', 'The camera is not available'), message: tr('اسمح للتطبيق باستخدام الكاميرا ثم افتح هذه الصفحة مرة أخرى، أو انسخ رابط الربط والصقه.', 'Let the app use the camera and open this page again, or copy the link and paste it.')),
                  SizedBox(height: 10),
                  OutlinedButton(onPressed: openAppSettings, child: Text(tr('فتح الإعدادات', 'Open settings'))),
                ]),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                _wrong ? tr('هذا ليس كود ربط كوكو باي. امسح الكود الظاهر في لوحة المتجر.', 'This is not a CoCo Pay code. Scan the one in the store dashboard.') : tr('وجّه الكاميرا إلى الكود في لوحة المتجر.', 'Point the camera at the code in the store dashboard.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: _wrong ? CocoColors.warning : CocoColors.text2),
              ),
            ),
          ),
        ]),
      );
}
