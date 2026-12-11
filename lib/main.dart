// إدارتي – إدارة الصف (Flutter)
// إعداد الأستاذ عبد الرحمن المشهداني
// تحويل كامل من نسخة HTML مع نفس بنية البيانات (النسخ الاحتياطية متوافقة بين النسختين).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xml/xml.dart';

/* ======================= الألوان ======================= */
class Pal {
  final Color bg, card, tx, mut, ac, g, r, b, bd;
  const Pal(this.bg, this.card, this.tx, this.mut, this.ac, this.g, this.r,
      this.b, this.bd);
  static const lt = Pal(Color(0xfff7f1e1), Color(0xfffffdf6), Color(0xff1b1740),
      Color(0xff6b6485), Color(0xffb8862a), Color(0xff1f7a4d), Color(0xffc0302f),
      Color(0xff3b4fb8), Color(0xffe0cf9f));
  static const dk = Pal(Color(0xff120d2e), Color(0xff1e1748), Color(0xfffbf3d9),
      Color(0xffb9afd8), Color(0xffe6b84a), Color(0xff1f7a4d), Color(0xffc0302f),
      Color(0xff3b4fb8), Color(0xff5a4a9c));
}

Pal P = Pal.lt;
const kPurple = Color(0xff2a1f6b);
const kGoldL = Color(0xfff3d98b);
Color al(Color c, double o) => c.withAlpha((o * 255).round());

/* ======================= 1) Store ======================= */
Map<String, dynamic> S = {};
List get ALL => S['all'] as List;
Map get ATT => S['att'] as Map;
Map get APPR => S['appr'] as Map;
Map get PART => S['part'] as Map;
Map get GR => S['grades'] as Map;
Map get BEH => S['beh'] as Map;
Map get SCH => S['sch'] as Map;
List get CLS => S['classes'] as List;

class Store {
  static const key = 'ostadi';
  static late SharedPreferences prefs;

  static Map<String, dynamic> defaults() => {
        'v': 2,
        'brand': '',
        'all': [],
        'classes': [
          {'id': 'd', 'name': 'الشعبة الأولى'}
        ],
        'cur': 'd',
        'att': {},
        'appr': {},
        'part': {},
        'ex': {},
        'grades': {},
        'beh': {},
        'sch': {},
        'plan': '',
        'times': {},
        'tcfg': {'s': '08:00', 'd': 45, 'b': 5},
        'toured': false
      };

  /// دمج بيانات قادمة مع الافتراضي + ترحيل القديم
  static Map<String, dynamic> merge(Map? o) {
    final d = defaults();
    final s = defaults();
    if (o != null) o.forEach((k, v) => s[k.toString()] = v);
    for (final k in d.keys) {
      if (s[k] == null ||
          (d[k] is Map && s[k] is! Map) ||
          (d[k] is List && s[k] is! List)) {
        s[k] = d[k];
      }
    }
    if ((s['all'] as List).isEmpty &&
        o != null &&
        o['students'] is List &&
        (o['students'] as List).isNotEmpty) {
      s['all'] = o['students'];
    }
    s.remove('students');
    final v = o?['v'];
    if (o == null || v == null || (v is num && v < 2)) {
      final appr = s['appr'] as Map;
      final att = s['att'] as Map;
      final skip = (o?['skip'] is Map) ? o!['skip'] as Map : {};
      for (final c in (s['classes'] as List)) {
        final cid = c['id'];
        final ids = (s['all'] as List)
            .where((x) => (x['c'] ?? 'd') == cid)
            .map((x) => x['id'])
            .toList();
        if (ids.isEmpty) continue;
        for (final dd in att.keys) {
          final m = att[dd] as Map;
          if (ids.every((id) => m[id] != null) && skip['$dd|$cid'] == null) {
            appr['$dd|$cid'] = 1;
          }
        }
      }
    }
    s.remove('skip');
    s['v'] = 2;
    return s;
  }

  static Map<String, dynamic> load() {
    Map? raw;
    try {
      raw = jsonDecode(prefs.getString(key) ?? 'null') as Map?;
    } catch (_) {}
    return merge(raw);
  }

  static void save() {
    try {
      prefs.setString(key, serialize());
    } catch (_) {}
  }

  static String serialize() => jsonEncode(S);

  static Map parse(String txt) {
    final o = jsonDecode(txt);
    if (o is! Map || !(o.containsKey('all') || o.containsKey('students'))) {
      throw 'bad';
    }
    return o;
  }
}

void save() => Store.save();

String lday([DateTime? d]) {
  d ??= DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/* ======================= 2) Calc ======================= */
String nz(String s) => s
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي');

String fmt(dynamic n) {
  final v = (n is num) ? n : (num.tryParse('$n') ?? 0);
  return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

List<Map> students() => ALL
    .where((s) => (s['c'] ?? 'd') == S['cur'])
    .map((e) => e as Map)
    .toList();

Map? student(dynamic id) {
  for (final s in ALL) {
    if (s['id'] == id) return s as Map;
  }
  return null;
}

bool apprd(String d, dynamic cid) => APPR['$d|$cid'] != null;

/// عدّ الحضور لطالب ضمن بادئة تاريخ — الأيام المعتمدة فقط
Map<String, int> cnt(Map s, String pre) {
  final c = {'p': 0, 'a': 0, 'l': 0, 'e': 0};
  final cid = s['c'] ?? 'd';
  ATT.forEach((d, m) {
    if (d.toString().startsWith(pre)) {
      final v = (m as Map)[s['id']];
      if (v != null && apprd(d.toString(), cid) && c.containsKey(v)) {
        c[v] = c[v]! + 1;
      }
    }
  });
  return c;
}

Map<String, bool> topAbs(String pre) {
  var m = 0;
  final r = <String, bool>{};
  final L = students();
  final A = <String, int>{};
  for (final s in L) {
    final a = cnt(s, pre)['a']!;
    A[s['id']] = a;
    if (a > m) m = a;
  }
  if (m > 0) {
    for (final s in L) {
      if (A[s['id']] == m) r[s['id']] = true;
    }
  }
  return r;
}

int ptot(dynamic id) {
  var t = 0;
  PART.forEach((d, m) {
    final v = (m as Map)[id];
    if (v is num) t += v.toInt();
  });
  return t;
}

Map GG(dynamic id) {
  final g = GR[id];
  if (g is List) {
    final m = {'e1': g.isNotEmpty ? g[0] : null, 'e2': g.length > 1 ? g[1] : null, 'e3': g.length > 2 ? g[2] : null};
    GR[id] = m;
    return m;
  }
  return (g is Map) ? g : {};
}

List exs() {
  final ex = S['ex'] as Map;
  return ex.putIfAbsent(S['cur'], () => [
        {'id': 'e1', 'name': 'ش1', 'max': 100, 'subs': []},
        {'id': 'e2', 'name': 'ش2', 'max': 100, 'subs': []},
        {'id': 'e3', 'name': 'النهائي', 'max': 100, 'subs': []},
      ]) as List;
}

num emax(Map e) {
  num t = num.tryParse('${e['max']}') ?? 0;
  for (final x in (e['subs'] as List)) {
    t += num.tryParse('${x['max']}') ?? 0;
  }
  return t;
}

num? escore(dynamic id, Map e) {
  final g = GG(id);
  num n = 0;
  var any = false;
  for (final x in [e, ...(e['subs'] as List)]) {
    final v = g[x['id']];
    if (v != null && v != '') {
      final p = num.tryParse('$v');
      if (p != null && p.isFinite) {
        n += p;
        any = true;
      }
    }
  }
  return any ? n : null;
}

int? avg(dynamic id) {
  num s = 0, m = 0;
  for (final e in exs()) {
    final v = escore(id, e as Map);
    if (v != null) {
      s += v;
      m += emax(e);
    }
  }
  return m > 0 ? (s / m * 100).round() : null;
}

class PS {
  int tot = 0, dp = 0, pc = 0;
  Map<String, int> mo = {};
}

/// نسبة المشاركة: أيام شارك فيها ÷ أيام حضوره (لا تتجاوز 100%)
PS partStats(Map s) {
  final days = <String, bool>{}, A = <String, bool>{};
  final mo = <String, int>{};
  PART.forEach((d, m) {
    final v = (m as Map)[s['id']];
    final n = v is num ? v.toInt() : 0;
    if (n > 0) {
      days[d] = true;
      A[d] = true;
      final k = d.toString().substring(0, math.min(7, d.toString().length));
      mo[k] = (mo[k] ?? 0) + n;
    }
  });
  final cid = s['c'] ?? 'd';
  ATT.forEach((d, m) {
    final v = (m as Map)[s['id']];
    // نفس شرط cnt(): لا يُحتسب إلا اليوم المعتمد
    if ((v == 'p' || v == 'l') && apprd(d.toString(), cid)) A[d] = true;
  });
  final nd = A.length, dp = days.length;
  final r = PS();
  r.tot = ptot(s['id']);
  r.dp = dp;
  r.pc = nd > 0 ? math.min(100, (dp / nd * 100).round()) : 0;
  r.mo = mo;
  return r;
}

Color? gc(num? v) {
  if (v == null) return null;
  return v >= 90
      ? al(P.g, .32)
      : v >= 75
          ? al(P.b, .28)
          : v >= 50
              ? al(P.ac, .32)
              : al(P.r, .32);
}

String cname() {
  if (CLS.isEmpty) return '';
  final c = CLS.firstWhere((x) => x['id'] == S['cur'], orElse: () => CLS.first);
  return '${c['name']}${(c['sub'] ?? '') != '' ? ' – ${c['sub']}' : ''}';
}

/* ======================= أدوات الوقت ======================= */
int? mins(String? v) {
  if (v == null || v.isEmpty) return null;
  final m = v.split(':');
  if (m.length < 2) return null;
  final h = int.tryParse(m[0]), mm = int.tryParse(m[1]);
  if (h == null || mm == null) return null;
  return h * 60 + mm;
}

String hm(int t) {
  t = ((t % 1440) + 1440) % 1440;
  return '${(t ~/ 60).toString().padLeft(2, '0')}:${(t % 60).toString().padLeft(2, '0')}';
}

Map pTime(int p) {
  final t = (S['times'] as Map)['$p'];
  return t is Map ? t : {'s': '', 'e': ''};
}

String nowP() {
  final d = DateTime.now();
  final dow = d.weekday % 7; // 0 = الأحد
  final n = d.hour * 60 + d.minute;
  var any = false;
  var nxt = '';
  if (dow > 4) return 'اليوم عطلة';
  for (var p = 0; p < 6; p++) {
    final o = pTime(p);
    final a = mins(o['s']), b = mins(o['e']);
    if (a == null || b == null) continue;
    any = true;
    final sub = SCH['$dow-$p'] ?? '';
    if (n >= a && n < b) {
      return 'الآن: الحصة ${p + 1}${sub != '' ? ' ($sub)' : ''} — تنتهي ${o['e']}';
    }
    if (n < a && nxt.isEmpty) {
      nxt = 'الحصة القادمة: ${p + 1}${sub != '' ? ' ($sub)' : ''} — تبدأ ${o['s']}';
    }
  }
  return any ? (nxt.isEmpty ? 'انتهت حصص اليوم' : nxt) : 'حدّد أوقات الحصص لتظهر الحصة الحالية';
}

/* ======================= 5) استيراد الملفات ======================= */
const _cp1256 = [
  0x20AC, 0x067E, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0679, 0x2039, 0x0152, 0x0686, 0x0698, 0x0688,
  0x06AF, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x06A9, 0x2122, 0x0691, 0x203A, 0x0153, 0x200C, 0x200D, 0x06BA,
  0x00A0, 0x060C, 0x00A2, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7, 0x00A8, 0x00A9, 0x06BE, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x00AF,
  0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x00B4, 0x00B5, 0x00B6, 0x00B7, 0x00B8, 0x00B9, 0x061B, 0x00BB, 0x00BC, 0x00BD, 0x00BE, 0x061F,
  0x06C1, 0x0621, 0x0622, 0x0623, 0x0624, 0x0625, 0x0626, 0x0627, 0x0628, 0x0629, 0x062A, 0x062B, 0x062C, 0x062D, 0x062E, 0x062F,
  0x0630, 0x0631, 0x0632, 0x0633, 0x0634, 0x0635, 0x0636, 0x00D7, 0x0637, 0x0638, 0x0639, 0x063A, 0x0640, 0x0641, 0x0642, 0x0643,
  0x00E0, 0x0644, 0x00E2, 0x0645, 0x0646, 0x0647, 0x0648, 0x00E7, 0x00E8, 0x00E9, 0x00EA, 0x00EB, 0x0649, 0x064A, 0x00EE, 0x00EF,
  0x064B, 0x064C, 0x064D, 0x064E, 0x00F4, 0x064F, 0x0650, 0x00F7, 0x0651, 0x00F9, 0x0652, 0x00FB, 0x00FC, 0x200E, 0x200F, 0x06D2,
];

String decodeText(Uint8List b) {
  try {
    return utf8.decode(b);
  } catch (_) {
    return String.fromCharCodes(b.map((x) => x < 128 ? x : _cp1256[x - 128]));
  }
}

Iterable<XmlElement> els(XmlNode n, String local) =>
    n.descendantElements.where((e) => e.name.local == local);

String? zget(Archive z, String name) {
  final f = z.findFile(name);
  if (f == null) return null;
  return utf8.decode(f.content as List<int>, allowMalformed: true);
}

/// رقم الورقة من اسم الملف (sheet10.xml → 10) للفرز الرقمي
int _sheetNo(String n) =>
    int.tryParse(RegExp(r'sheet(\d+)\.xml$').firstMatch(n)?.group(1) ?? '') ?? 0;

List<List<String>> readXlsx(Uint8List bytes) {
  final z = ZipDecoder().decodeBytes(bytes);
  final ss = <String>[];
  final sx = zget(z, 'xl/sharedStrings.xml');
  if (sx != null) {
    for (final si in els(XmlDocument.parse(sx), 'si')) {
      ss.add(els(si, 't').map((t) => t.innerText).join());
    }
  }
  final names = z.files
      .map((f) => f.name)
      .where((k) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(k))
      .toList()
    ..sort((a, b) => _sheetNo(a).compareTo(_sheetNo(b)));
  if (names.isEmpty) throw 'bad';
  final sh = XmlDocument.parse(zget(z, names.first)!);
  final rows = <List<String>>[];
  for (final r in els(sh, 'row')) {
    final a = <String>[];
    for (final c in r.childElements.where((e) => e.name.local == 'c')) {
      final ref = c.getAttribute('r') ?? '';
      final L = ref.replaceAll(RegExp(r'\d'), '');
      var ci = 0;
      for (final u in L.codeUnits) {
        ci = ci * 26 + u - 64;
      }
      ci = ci > 0 ? ci - 1 : a.length;
      final ty = c.getAttribute('t');
      var v = '';
      if (ty == 'inlineStr') {
        v = c.innerText;
      } else {
        final ve = c.childElements.where((e) => e.name.local == 'v').toList();
        v = ve.isNotEmpty ? ve.first.innerText : '';
        if (ty == 's') {
          final i = int.tryParse(v);
          v = (i != null && i >= 0 && i < ss.length) ? ss[i] : '';
        }
      }
      while (a.length <= ci) {
        a.add('');
      }
      a[ci] = v;
    }
    rows.add(a);
  }
  return rows;
}

List<List<String>> readText(Uint8List b) {
  final s = decodeText(b).replaceFirst(RegExp('^\uFEFF'), '');
  final L = s.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty);
  return L.map((l) {
    if (l.contains('\t')) return l.split('\t');
    if (RegExp('[,،]').hasMatch(l)) return l.split(RegExp('[,،]'));
    if (l.contains(';')) return l.split(';');
    return [l];
  }).toList();
}

String xt(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String tsOf(String m) {
  final sb = StringBuffer();
  for (final x in RegExp(r'<(?:w:)?t(?: [^>]*)?>([\s\S]*?)</(?:w:)?t>').allMatches(m)) {
    sb.write(xt(x.group(1) ?? ''));
  }
  return sb.toString();
}

List<List<String>> stuFrom(List<List<String>> rows) {
  final out = <List<String>>[];
  for (var c in rows) {
    c = c.map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    var name = '', phone = '';
    for (final x in c) {
      final d = x.replaceAll(RegExp(r'\D'), '');
      if (phone.isEmpty && d.length >= 9 && d.length >= x.replaceAll(RegExp(r'\s'), '').length - 3) {
        phone = d;
      } else if (name.isEmpty && RegExp(r'[^\d\s\-.()+]').hasMatch(x)) {
        name = x;
      }
    }
    name = name.replaceFirst(RegExp(r'^\s*\d+\s*[-.)\u060c]\s*'), '').trim();
    if (name.isEmpty ||
        RegExp(r'^(الاسم|اسم الطالب|اسم|name|ت|التسلسل)$', caseSensitive: false).hasMatch(name) ||
        RegExp(r'^(قائمة|كشف|جدول|أسماء|اسماء)\s').hasMatch(name)) {
      continue;
    }
    out.add([name, phone]);
  }
  return out;
}

List<List<String>> readDocx(Uint8List bytes) {
  final z = ZipDecoder().decodeBytes(bytes);
  final x = zget(z, 'word/document.xml');
  if (x == null) throw 'bad';
  final rows = <List<String>>[];
  for (final mt in RegExp(r'<w:tr[ >][\s\S]*?</w:tr>|<w:p[ >][\s\S]*?</w:p>').allMatches(x)) {
    final m = mt.group(0)!;
    if (m.startsWith('<w:tr')) {
      final c = <String>[];
      for (final t in RegExp(r'<w:tc[ >][\s\S]*?</w:tc>').allMatches(m)) {
        c.add(tsOf(t.group(0)!).trim());
      }
      rows.add(c);
    } else {
      rows.add(tsOf(m).split(RegExp(r'[,،\t;]')));
    }
  }
  return [
    ['الاسم', 'رقم ولي الأمر'],
    ...stuFrom(rows)
  ];
}

/* ======================= الجولة التعريفية ======================= */
class TourStep {
  final String t, x, tab;
  final String? hl;
  const TourStep(this.t, this.x, this.tab, [this.hl]);
}

const kTour = [
  TourStep('مرحباً بك في «إدارتي» 👑', 'جولة قصيرة تعرّفك على البرنامج في دقيقة. ابدأ بكتابة اسم إدارتك في الحقل الذهبي بالأعلى، ويُحفظ تلقائياً.', 'att', 'brand'),
  TourStep('1) أضف طلابك', 'من تبويب «الطلاب» الصق الأسماء (اسم في كل سطر ثم رقم ولي الأمر) أو استورد ملف Excel أو Word. راجع الأسماء ثم اضغط «إضافة الطلاب».', 'st'),
  TourStep('2) اضبط الجدول', 'في تبويب «الجدول» اكتب موادك، واضغط «توزيع تلقائي» لتوزيع أوقات الحصص، وسيظهر لك أي حصة الآن.', 'sc'),
  TourStep('3) سجّل الحضور', 'الجميع حاضرون افتراضياً. اضغط زر الطالب مرة لغائب، ومرتين لمتأخر، وثلاثاً لمجاز، ثم اضغط «اعتماد الحضور» لحفظ اليوم في التقارير. زر 🙋 يسجّل مشاركة الطالب، ولمن غاب يظهر زر «إبلاغ ولي الأمر» عبر واتساب. وللصفوف الكبيرة استعمل شريط البحث.', 'att'),
  TourStep('4) الدرجات', 'زر «تعديل الجدول» يتيح لك إضافة اختبارات وملاحق (إصغاء، قراءة…) وتحديد درجة كل منها. ألوان الخانات تدلّك على مستوى الطالب.', 'gr'),
  TourStep('5) التقرير', 'يرتّب الطلاب من الأكثر غياباً في الشهر المحدد، والأكثر غياباً يظهر بالأحمر 🔴. اضغط اسم أي طالب لترى رسم مشاركته.', 'rp'),
  TourStep('مهم: النسخة الاحتياطية 💾', 'بياناتك محفوظة في هذا الجهاز فقط. من تبويب «الطلاب» اضغط «تنزيل ملف JSON» أو «نسخة نصية» واحفظها في مكان آمن، ويمكنك استرجاعها متى شئت. وهناك زر «جولة تعريفية» لإعادة هذه الجولة.', 'st'),
];

const kTabs = [
  ['att', 'الحضور والغياب'],
  ['gr', 'الدرجات'],
  ['bh', 'السلوك'],
  ['sc', 'الجدول'],
  ['rp', 'تقرير الشهر'],
  ['st', 'الطلاب'],
];
const kSt = [
  ['p', 'حاضر', '✔'],
  ['a', 'غائب', '✕'],
  ['l', 'متأخر', '⏱'],
  ['e', 'مجاز', '✎'],
];

/* ======================= التشغيل ======================= */
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Store.prefs = await SharedPreferences.getInstance();
  S = Store.load();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'إدارتي',
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xffb8862a), brightness: Brightness.light),
      darkTheme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xffb8862a), brightness: Brightness.dark),
      home: const Home(),
    );
  }
}

/* ======================= عناصر مشتركة ======================= */
class CommitField extends StatefulWidget {
  final String initial;
  final void Function(String) onCommit;
  final void Function(String)? onLive;
  final TextInputType? kb;
  final TextAlign align;
  final String? hint;
  final Color? fill;
  final int minLines, maxLines;
  final double? width;
  const CommitField({
    super.key,
    required this.initial,
    required this.onCommit,
    this.onLive,
    this.kb,
    this.align = TextAlign.start,
    this.hint,
    this.fill,
    this.minLines = 1,
    this.maxLines = 1,
    this.width,
  });
  @override
  State<CommitField> createState() => _CommitFieldState();
}

class _CommitFieldState extends State<CommitField> {
  late final TextEditingController c = TextEditingController(text: widget.initial);
  final FocusNode f = FocusNode();
  @override
  void initState() {
    super.initState();
    f.addListener(() {
      if (!f.hasFocus) widget.onCommit(c.text);
    });
  }

  @override
  void didUpdateWidget(CommitField o) {
    super.didUpdateWidget(o);
    if (!f.hasFocus && c.text != widget.initial) c.text = widget.initial;
  }

  @override
  void dispose() {
    c.dispose();
    f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TextField(
      controller: c,
      focusNode: f,
      keyboardType: widget.kb ?? (widget.maxLines > 1 ? TextInputType.multiline : TextInputType.text),
      textAlign: widget.align,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      style: TextStyle(color: P.tx, fontSize: 16),
      onChanged: widget.onLive,
      onSubmitted: (v) => widget.onCommit(v),
      decoration: deco(widget.hint, fill: widget.fill),
    );
    return widget.width == null ? t : SizedBox(width: widget.width, child: t);
  }
}

InputDecoration deco(String? hint, {Color? fill}) => InputDecoration(
      isDense: true,
      hintText: hint,
      hintStyle: TextStyle(color: P.mut, fontSize: 14),
      filled: true,
      fillColor: fill ?? P.bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: P.bd)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: P.bd)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: P.ac, width: 1.5)),
    );

Widget card(Widget child, {bool sc = false, bool warn = false}) => Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(vertical: sc ? 6 : 12),
      padding: EdgeInsets.symmetric(horizontal: sc ? 10 : 14, vertical: sc ? 8 : 14),
      decoration: BoxDecoration(
        color: P.card,
        borderRadius: BorderRadius.circular(sc ? 12 : 16),
        border: Border.all(color: warn ? P.r : P.ac, width: warn ? 2 : 1),
        boxShadow: [BoxShadow(color: al(const Color(0xff281450), .14), blurRadius: sc ? 6 : 14, offset: const Offset(0, 3))],
      ),
      child: child,
    );

Widget wrap(List<Widget> c, {WrapAlignment al = WrapAlignment.start}) =>
    Wrap(spacing: 6, runSpacing: 6, alignment: al, crossAxisAlignment: WrapCrossAlignment.center, children: c);

Widget btn(String t, VoidCallback? f, {Color? c, double? w, double fs = 16}) => ElevatedButton(
      onPressed: f,
      style: ElevatedButton.styleFrom(
        backgroundColor: c ?? P.g,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: Size(w ?? 0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(t, style: TextStyle(fontWeight: FontWeight.w700, fontSize: fs)),
    );

Widget mutT(String t, {double s = 15}) => Text(t, style: TextStyle(color: P.mut, fontSize: s, height: 1.5));
Widget boldT(String t) => Text(t, style: TextStyle(color: P.tx, fontWeight: FontWeight.w800, fontSize: 17));
Widget stat(List<String> items) => wrap(items
    .map((t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: P.bg, borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: TextStyle(color: P.tx, fontWeight: FontWeight.w700)),
        ))
    .toList());

Widget hc(String t, double w, {Color? bg}) => Container(
      width: w,
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
      decoration: BoxDecoration(color: bg ?? kPurple, border: Border.all(color: P.bd, width: .6)),
      alignment: Alignment.center,
      child: Text(t, textAlign: TextAlign.center, style: const TextStyle(color: kGoldL, fontWeight: FontWeight.w800, fontSize: 14)),
    );

Widget bc(Widget child, double w, {Color? bg, Alignment a = Alignment.center}) => Container(
      width: w,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: bg, border: Border.all(color: P.bd, width: .6)),
      alignment: a,
      child: child,
    );

class Donut extends CustomPainter {
  final double pct;
  final Color track, fg;
  Donut(this.pct, this.track, this.fg);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const r = 44.0;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..color = track;
    canvas.drawCircle(c, r, p);
    p
      ..color = fg
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, pct / 100 * 2 * math.pi, false, p);
  }

  @override
  bool shouldRepaint(covariant Donut o) => o.pct != pct || o.fg != fg || o.track != track;
}

class _NavDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  _NavDelegate(this.child);
  @override
  double get minExtent => 56;
  @override
  double get maxExtent => 56;
  @override
  Widget build(BuildContext c, double shrink, bool overlaps) => child;
  @override
  bool shouldRebuild(covariant _NavDelegate o) => true;
}

/* ======================= الشاشة الرئيسية ======================= */
class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String tab = 'att';
  String day = lday();
  String mon = lday().substring(0, 7);
  String sq = '';
  Map<String, bool> top = {};
  bool eds = false, edit = false;
  String pend = '';
  int? ti;
  String tsv = '08:00';
  final Map<String, String> mv = {};
  final Map<String, TextEditingController> _c = {};
  TextEditingController ctl(String k) => _c.putIfAbsent(k, () => TextEditingController());

  /// مُنبّه لكل طالب: يعيد بناء صف درجاته فقط أثناء الكتابة (دون setState للشاشة كلها)
  final Map<String, ValueNotifier<int>> _gn = {};
  ValueNotifier<int> gn(String id) => _gn.putIfAbsent(id, () => ValueNotifier(0));
  Timer? _saveT;

  /// حفظ مؤجَّل أثناء الكتابة السريعة
  void saveSoon() {
    _saveT?.cancel();
    _saveT = Timer(const Duration(milliseconds: 400), save);
  }

  @override
  void initState() {
    super.initState();
    ctl('brand').text = S['brand'] ?? '';
    final t = S['tcfg'] as Map;
    tsv = '${t['s'] ?? '08:00'}';
    ctl('td').text = '${t['d'] ?? 45}';
    ctl('tb').text = '${t['b'] ?? 5}';
    setTitle();
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) tour(false);
    });
  }

  @override
  void dispose() {
    if (_saveT?.isActive ?? false) {
      _saveT!.cancel();
      save();
    }
    for (final c in _c.values) {
      c.dispose();
    }
    for (final n in _gn.values) {
      n.dispose();
    }
    super.dispose();
  }

  void setTitle() {
    final b = (S['brand'] ?? '') as String;
    SystemChrome.setApplicationSwitcherDescription(
        ApplicationSwitcherDescription(label: '${b.isEmpty ? 'إدارتي' : b} – إدارة الصف'));
  }

  void upd([VoidCallback? f]) {
    f?.call();
    save();
    if (mounted) setState(() {});
  }

  void msg(String t) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(t, style: const TextStyle(color: kGoldL, fontWeight: FontWeight.w700)),
      backgroundColor: kPurple,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 3500),
    ));
  }

  bool ok(String k) {
    if (pend == k) {
      pend = '';
      return true;
    }
    pend = k;
    msg('اضغط الزر مرة ثانية للتأكيد');
    Future.delayed(const Duration(milliseconds: 3500), () {
      if (pend == k) pend = '';
    });
    return false;
  }

  String waUrl(dynamic p, String m) {
    var d = '${p ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('0')) d = '964${d.substring(1)}';
    return 'https://wa.me/$d?text=${Uri.encodeComponent(m)}';
  }

  Future<void> openWa(Map s, String t) async {
    var done = false;
    try {
      done = await launchUrl(Uri.parse(waUrl(s['phone'], t)), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!done) {
      Clipboard.setData(ClipboardData(text: t));
      msg('لم يُفتح واتساب. نُسخت الرسالة، أرسلها إلى الرقم: ${s['phone']}');
    }
  }

  Future<void> shareFile(String name, String content, {String mime = 'text/plain'}) async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name');
      await f.writeAsString(content);
      await Share.shareXFiles([XFile(f.path, mimeType: mime)], subject: name);
    } catch (_) {
      ctl('io').text = content;
      msg('تعذّرت المشاركة، النص ظاهر في المربع');
      setState(() {});
    }
  }

  /* ---------- 3) Actions ---------- */
  void fillAtt() {
    final d = ATT.putIfAbsent(day, () => <String, dynamic>{}) as Map;
    for (final s in students()) {
      d[s['id']] ??= 'p';
    }
  }

  void cycAtt(String id) {
    ATT.putIfAbsent(day, () => <String, dynamic>{});
    if (apprd(day, S['cur'])) fillAtt();
    const o = ['p', 'a', 'l', 'e'];
    final m = ATT[day] as Map;
    final cur = (m[id] ?? 'p') as String;
    m[id] = o[(o.indexOf(cur) + 1) % 4];
    upd();
  }

  void okAtt() {
    fillAtt();
    APPR['$day|${S['cur']}'] = 1;
    upd();
    msg('تم اعتماد الحضور');
  }

  void unAtt() {
    if (!ok('ua')) return;
    APPR.remove('$day|${S['cur']}');
    upd();
    msg('أُلغي اعتماد هذا اليوم، يمكنك التعديل ثم اعتماده من جديد');
  }

  void pt(String id, int k) {
    final m = PART.putIfAbsent(day, () => <String, dynamic>{}) as Map;
    final n = ((m[id] ?? 0) as num).toInt() + k;
    if (n <= 0) {
      m.remove(id);
    } else {
      m[id] = n;
    }
    upd();
  }

  void bh(String id, String k) {
    final b = (BEH[id] ?? {'g': 0, 'b': 0}) as Map;
    b[k] = ((b[k] ?? 0) as num).toInt() + 1;
    BEH[id] = b;
    upd();
  }

  void bh0(String id) => upd(() => BEH.remove(id));
  void rb() {
    if (ok('rb')) upd(() => students().forEach((s) => BEH.remove(s['id'])));
  }

  void purge(List ids) {
    for (final id in ids) {
      GR.remove(id);
      BEH.remove(id);
      for (final m in ATT.values) {
        (m as Map).remove(id);
      }
      for (final m in PART.values) {
        (m as Map).remove(id);
      }
    }
  }

  void del(String id) {
    if (ok('d$id')) {
      upd(() {
        purge([id]);
        ALL.removeWhere((s) => s['id'] == id);
      });
    }
  }

  void stSet(String id, String k, String v) {
    final s = student(id);
    if (s == null) return;
    v = v.trim();
    if (k == 'name' && v.isEmpty) {
      setState(() {});
      return;
    }
    s[k] = v;
    upd();
  }

  void stMove(String id) {
    final t = mv[id];
    if (t == null || t.isEmpty) {
      msg('اختر الشعبة أولاً');
      return;
    }
    upd(() => student(id)!['c'] = t);
    msg('تم نقل الطالب');
  }

  void addBulk() {
    final ta = ctl('bulk');
    final lines = ta.text.split('\n');
    final have = <String, bool>{};
    var add = 0, dup = 0;
    for (final s in ALL) {
      if ((s['c'] ?? 'd') == S['cur']) have[nz('${s['name']}')] = true;
    }
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i].trim();
      if (l.isEmpty) continue;
      var p = l.split(RegExp(r'[,،\t;]'));
      if (p.length > 1 && RegExp(r'^\d+$').hasMatch(p[0].trim()) && !RegExp(r'^\d+$').hasMatch(p[1].trim())) {
        p = p.sublist(1);
      }
      if (add + dup == 0 && i == 0 &&
          RegExp(r'^(الاسم|اسم|الطالب|اسم الطالب|ت|name)$', caseSensitive: false).hasMatch(p[0].trim())) {
        continue;
      }
      final n = p[0].trim().replaceAll(RegExp(r'\s+'), ' ');
      if (n.isEmpty || RegExp(r'^\d+$').hasMatch(n)) continue;
      final k = nz(n);
      if (have[k] == true) {
        dup++;
        continue;
      }
      have[k] = true;
      var ph = (p.length > 1 ? p[1] : '').replaceAll(RegExp(r'\D'), '');
      if (RegExp(r'^7\d{9}$').hasMatch(ph)) ph = '0$ph';
      ALL.add({'id': 's${DateTime.now().millisecondsSinceEpoch}_$i', 'c': S['cur'], 'name': n, 'phone': ph});
      add++;
    }
    if (add == 0 && dup == 0) {
      msg('اكتب الأسماء في المربع أو اختر ملفاً أولاً');
      return;
    }
    ta.clear();
    upd();
    msg('تمت إضافة $add طالب${dup > 0 ? ' وتخطي $dup مكرر' : ''}');
  }

  void addC() {
    final n = ctl('nc').text.trim();
    if (n.isEmpty) return;
    final id = 'c${DateTime.now().millisecondsSinceEpoch}';
    upd(() {
      CLS.add({'id': id, 'name': n, 'sub': ctl('ns').text.trim()});
      S['cur'] = id;
    });
    ctl('nc').clear();
    ctl('ns').clear();
  }

  void renC() {
    final n = ctl('nc').text.trim(), u = ctl('ns').text.trim();
    final c = CLS.firstWhere((x) => x['id'] == S['cur'], orElse: () => null);
    if (c == null) return;
    if (n.isNotEmpty || u.isNotEmpty) {
      upd(() {
        if (n.isNotEmpty) c['name'] = n;
        if (u.isNotEmpty) c['sub'] = u;
      });
      ctl('nc').clear();
      ctl('ns').clear();
    }
  }

  void delC() {
    if (CLS.length < 2) {
      msg('لا يمكن حذف الشعبة الوحيدة');
      return;
    }
    if (ok('c${S['cur']}')) {
      final k = S['cur'];
      upd(() {
        purge(ALL.where((s) => (s['c'] ?? 'd') == k).map((s) => s['id']).toList());
        ALL.removeWhere((s) => (s['c'] ?? 'd') == k);
        CLS.removeWhere((x) => x['id'] == k);
        (S['ex'] as Map).remove(k);
        APPR.removeWhere((a, v) => a.toString().split('|').last == k);
        S['cur'] = CLS.first['id'];
      });
    }
  }

  /* الامتحانات */
  int xc = 0;
  String xid() => 'x${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${xc++}';

  void exSet(int i, int j, String k, String v) {
    final e = exs()[i] as Map;
    final t = j < 0 ? e : (e['subs'] as List)[j] as Map;
    if (k == 'max') {
      t[k] = math.max(0, num.tryParse(v) ?? 0);
    } else {
      t[k] = v.trim().isEmpty ? t['name'] : v.trim();
    }
    upd();
  }

  /// إزالة متحكمات نصية غير مستخدمة من الذاكرة (يُتخلّص منها بعد الإطار الحالي)
  void dropCtl(Iterable<String> keys) {
    final dead = <TextEditingController>[];
    for (final k in keys) {
      final c = _c.remove(k);
      if (c != null) dead.add(c);
    }
    if (dead.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in dead) {
        c.dispose();
      }
    });
  }

  void exDel(int i, int j) {
    if (!ok('x${i}_$j')) return;
    final E = exs();
    if (j < 0) {
      // الامتحانات اللاحقة تتزحزح فهرسها، فنصفّر متحكمات الملاحق من i فصاعداً
      dropCtl([for (var k = i; k < E.length; k++) ...['sn$k', 'sm$k']]);
    }
    upd(() {
      if (j < 0) {
        E.removeAt(i);
      } else {
        ((E[i] as Map)['subs'] as List).removeAt(j);
      }
    });
  }

  void exAdd() {
    final n = ctl('en').text.trim();
    final m = num.tryParse(ctl('em').text) ?? 100;
    if (n.isEmpty) {
      msg('اكتب اسم الامتحان');
      return;
    }
    upd(() => exs().add({'id': xid(), 'name': n, 'max': m == 0 ? 100 : m, 'subs': []}));
    ctl('en').clear();
    ctl('em').clear();
  }

  void subAdd(int i) {
    final n = ctl('sn$i').text.trim();
    final m = num.tryParse(ctl('sm$i').text) ?? 0;
    if (n.isEmpty || m == 0) {
      msg('اكتب اسم الملحق ودرجته');
      return;
    }
    upd(() => ((exs()[i] as Map)['subs'] as List).add({'id': xid(), 'name': n, 'max': m}));
    ctl('sn$i').clear();
    ctl('sm$i').clear();
  }

  void setG(String id, String k, String v, num mx) {
    var out = '';
    if (v.trim().isNotEmpty) {
      final n = num.tryParse(v.trim());
      if (n != null && n.isFinite) out = fmt(math.min(math.max(n, 0), mx));
    }
    final g = Map.of(GG(id));
    g[k] = out;
    GR[id] = g;
    upd();
  }

  /* الجدول الزمني */
  void setT(int p, String k, String v) {
    final times = S['times'] as Map;
    final o = Map.of(pTime(p));
    o[k] = v;
    times['$p'] = o;
    upd();
  }

  void autoT() {
    final du = int.tryParse(ctl('td').text) ?? 45;
    final br = int.tryParse(ctl('tb').text) ?? 0;
    var t = mins(tsv);
    if (t == null) {
      msg('اختر وقت بداية الحصة الأولى');
      return;
    }
    final times = <String, dynamic>{};
    for (var p = 0; p < 6; p++) {
      times['$p'] = {'s': hm(t!), 'e': hm(t + du)};
      t = t + du + br;
    }
    upd(() {
      S['times'] = times;
      S['tcfg'] = {'s': tsv, 'd': du, 'b': br};
    });
    msg('تم توزيع أوقات الحصص');
  }

  Future<String?> pickTime(String cur) async {
    final m = mins(cur);
    final t = await showTimePicker(
        context: context,
        initialTime: m == null ? const TimeOfDay(hour: 8, minute: 0) : TimeOfDay(hour: (m ~/ 60) % 24, minute: m % 60));
    if (t == null) return null;
    return hm(t.hour * 60 + t.minute);
  }

  /* الجولة */
  void tour(bool force) {
    if (!force && S['toured'] == true) return;
    setState(() {
      ti = 0;
      tab = kTour[0].tab;
    });
  }

  void tourGo(int d) => setState(() {
        ti = math.max(0, math.min(kTour.length - 1, ti! + d));
        tab = kTour[ti!].tab;
      });

  void tourEnd() {
    S['toured'] = true;
    save();
    setState(() => ti = null);
  }

  /* ---------- استيراد ---------- */
  Future<void> impFile() async {
    try {
      final r = await FilePicker.platform.pickFiles(
          type: FileType.custom, allowedExtensions: ['xlsx', 'docx', 'csv', 'tsv', 'txt'], withData: true);
      if (r == null || r.files.isEmpty) return;
      final f = r.files.first;
      Uint8List? bytes = f.bytes;
      if (bytes == null && f.path != null) bytes = await File(f.path!).readAsBytes();
      if (bytes == null) {
        msg('تعذّرت قراءة الملف');
        return;
      }
      final n = f.name.toLowerCase();
      try {
        final rows = n.endsWith('.xlsx') ? readXlsx(bytes) : n.endsWith('.docx') ? readDocx(bytes) : readText(bytes);
        impRows(rows);
      } catch (_) {
        msg('تعذّر فتح الملف. جرّب حفظه بصيغة xlsx أو docx أو CSV (صيغتا xls وdoc القديمتان غير مدعومتين)');
      }
    } catch (_) {
      msg('تعذّرت قراءة الملف');
    }
  }

  void impRows(List<List<String>> rows0) {
    var rows = rows0.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
    if (rows.isEmpty) {
      msg('الملف فارغ');
      return;
    }
    var ni = 0, pi = 1;
    final h = rows[0].map((c) => c.trim()).toList();
    final isH = h.any((c) =>
        RegExp(r'^(الاسم|اسم|الطالب|اسم الطالب|name|student)', caseSensitive: false).hasMatch(c) ||
        RegExp(r'(هاتف|موبايل|جوال|الرقم|رقم|phone|mobile|ولي)', caseSensitive: false).hasMatch(c));
    if (isH) {
      for (var i = 0; i < h.length; i++) {
        final c = h[i];
        if (RegExp(r'(هاتف|موبايل|جوال|phone|mobile|ولي|رقم)', caseSensitive: false).hasMatch(c) &&
            !RegExp(r'(تسلسل|^ت$|^#$)').hasMatch(c)) {
          pi = i;
        } else if (RegExp(r'(اسم|الطالب|name|student)', caseSensitive: false).hasMatch(c)) {
          ni = i;
        }
      }
      rows = rows.sublist(1);
    } else if (rows[0].length > 1 && RegExp(r'^\d+$').hasMatch(rows[0][0].trim())) {
      ni = 1;
      pi = 2;
    }
    String cell(List<String> r, int i) => i < r.length ? r[i] : '';
    final L = <String>[];
    for (final r in rows) {
      final n = cell(r, ni).trim().replaceAll(RegExp(r'\s+'), ' ').replaceFirst(RegExp(r'^\d+\s*[-.)\u060c]\s*'), '');
      if (n.isEmpty || RegExp(r'^\d+$').hasMatch(n)) continue;
      var p = cell(r, pi).replaceAll(RegExp(r'\D'), '');
      if (p.length == 10 && p.startsWith('7')) p = '0$p';
      L.add(p.isNotEmpty ? '$n, $p' : n);
    }
    if (L.isEmpty) {
      msg('لم أجد أسماء في الملف');
      return;
    }
    final ta = ctl('bulk');
    ta.text = (ta.text.trim().isNotEmpty ? '${ta.text.trim()}\n' : '') + L.join('\n');
    setState(() {});
    msg('تم تحميل ${L.length} اسم في المربع، راجعها ثم اضغط «إضافة الطلاب»');
  }

  Future<void> pasteCb() async {
    final d = await Clipboard.getData('text/plain');
    final x = d?.text ?? '';
    if (x.trim().isEmpty) {
      msg('الحافظة فارغة، انسخ الأسماء أولاً');
      return;
    }
    final ta = ctl('bulk');
    ta.text = (ta.text.trim().isNotEmpty ? '${ta.text.trim()}\n' : '') + x.trim();
    setState(() {});
    msg('تم اللصق، راجع الأسماء ثم اضغط «إضافة الطلاب»');
  }

  void exportTxt(String k) {
    String t;
    if (k == 'j') {
      t = Store.serialize();
    } else {
      final r = ['الطالب\tحاضر\tغائب\tمتأخر\tمجاز\tمعدل الدرجات'];
      for (final s in students()) {
        final c = cnt(s, '');
        final a = avg(s['id']);
        r.add([s['name'], c['p'], c['a'], c['l'], c['e'], a ?? '—'].join('\t'));
      }
      t = r.join('\n');
    }
    ctl('io').text = t;
    Clipboard.setData(ClipboardData(text: t));
    msg('تم النسخ');
    setState(() {});
  }

  void dlJson() {
    final t = Store.serialize();
    ctl('io').text = t;
    shareFile('idarati-backup-${lday()}.json', t, mime: 'application/json');
    msg('جارٍ تجهيز النسخة الاحتياطية، والنص ظاهر أيضاً في المربع');
  }

  Future<void> impJson() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
      if (r == null || r.files.isEmpty) return;
      final f = r.files.first;
      final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
      if (bytes == null) {
        msg('تعذّرت قراءة الملف');
        return;
      }
      final txt = utf8.decode(bytes, allowMalformed: true);
      try {
        Store.parse(txt);
        ctl('io').text = txt;
        setState(() {});
        msg('تم تحميل الملف في المربع. اضغط «استرجاع من النص» للتأكيد');
      } catch (_) {
        msg('الملف ليس نسخة احتياطية صالحة');
      }
    } catch (_) {
      msg('تعذّرت قراءة الملف');
    }
  }

  void rs() {
    Map o;
    try {
      o = Store.parse(ctl('io').text);
    } catch (_) {
      msg('النص غير صالح');
      return;
    }
    if (!ok('rs')) return;
    S = Store.merge(o);
    S['toured'] = true;
    save();
    ctl('brand').text = S['brand'] ?? '';
    final t = S['tcfg'] as Map;
    tsv = '${t['s'] ?? '08:00'}';
    ctl('td').text = '${t['d'] ?? 45}';
    ctl('tb').text = '${t['b'] ?? 5}';
    setTitle();
    setState(() {});
  }

  /* ---------- واجهة ---------- */
  List<Widget> none() => [card(Text('أضف طلابك أولاً من تبويب «الطلاب».', style: TextStyle(color: P.tx)))];

  bool matchQ(Map s) {
    final q = nz(sq);
    return q.isEmpty || nz('${s['name']}').contains(q);
  }

  Widget qbox() => card(
      TextField(
        controller: ctl('q'),
        style: TextStyle(color: P.tx, fontSize: 16),
        onChanged: (v) => setState(() => sq = v),
        decoration: deco('🔍 ابحث عن طالب...'),
      ),
      sc: true);

  Widget nm(Map s) {
    final t = top[s['id']] == true;
    return GestureDetector(
      onTap: () => showStudent(s['id']),
      child: Text('${s['name']}${t ? ' 🔴' : ''}',
          style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 17,
              color: t ? const Color(0xffe5484d) : P.tx,
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.dotted)),
    );
  }

  Color stCol(String v) => v == 'p' ? P.g : v == 'a' ? P.r : v == 'l' ? P.ac : P.b;

  /* ---- الحضور ---- */
  List<Widget> vAtt() {
    final L = students();
    if (L.isEmpty) return none();
    final d = (ATT[day] as Map?) ?? {};
    final c = {'p': 0, 'a': 0, 'l': 0, 'e': 0};
    final ap = apprd(day, S['cur']);
    final out = <Widget>[];
    out.add(card(
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          boldT('التاريخ'),
          OutlinedButton(
              onPressed: () async {
                DateTime init;
                try {
                  init = DateTime.parse(day);
                } catch (_) {
                  init = DateTime.now();
                }
                final r = await showDatePicker(
                    context: context, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (r != null) setState(() => day = lday(r));
              },
              child: Text(day, style: TextStyle(color: P.tx, fontSize: 16))),
        ]),
        sc: true));
    out.add(ap
        ? card(
            Row(children: [
              Expanded(child: mutT('✔ تم اعتماد حضور هذا اليوم. اضغط زر الطالب لتغيير حالته (حاضر ← غائب ← متأخر ← مجاز).')),
              const SizedBox(width: 6),
              btn('إلغاء الاعتماد', unAtt, c: P.ac),
            ]))
        : card(
            Row(children: [
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('⚠ لم يُعتمد حضور هذا اليوم بعد.', style: TextStyle(color: P.tx, fontWeight: FontWeight.w800)),
                mutT('الجميع حاضر افتراضياً. غيّر حالة الغائبين ثم اعتمد، ولا تدخل الأيام غير المعتمدة في التقارير.', s: 13),
              ])),
              const SizedBox(width: 6),
              btn('✔ اعتماد الحضور', okAtt, fs: 18),
            ]),
            warn: true));
    final rows = <Widget>[];
    for (final s in L) {
      final v = (d[s['id']] ?? 'p') as String;
      c[v] = c[v]! + 1;
      if (!matchQ(s)) continue;
      final t = kSt.firstWhere((x) => x[0] == v);
      final n = ((PART[day] as Map?)?[s['id']] ?? 0);
      rows.add(card(
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            nm(s),
            const SizedBox(height: 6),
            wrap([
              btn('${t[2]} ${t[1]}', () => cycAtt(s['id']), c: stCol(v), w: 96),
              btn('🙋 $n', () => pt(s['id'], 1), c: P.ac),
              btn('−', () => pt(s['id'], -1), c: P.mut),
              if ((v == 'a' || v == 'l') && '${s['phone'] ?? ''}'.isNotEmpty)
                btn('📲 إبلاغ ولي الأمر', () {
                  openWa(s, 'السلام عليكم، نُبلغكم بأن ولدكم ${s['name']}${v == 'a' ? ' غائب' : ' متأخر'} اليوم ($day).');
                }, c: P.b),
            ]),
          ]),
          sc: true));
    }
    out.add(card(stat(['حاضر ${c['p']}', 'غائب ${c['a']}', 'متأخر ${c['l']}', 'مجاز ${c['e']}']), sc: true));
    out.add(qbox());
    out.addAll(rows);
    return out;
  }

  /* ---- نافذة الطالب ---- */
  void showStudent(String id) {
    final s = student(id);
    if (s == null) return;
    final P0 = partStats(s);
    final T = cnt(s, '');
    final b = (BEH[id] ?? {'g': 0, 'b': 0}) as Map;
    final red = top[id] == true;
    final M = P0.mo.keys.toList()..sort();
    final mx = math.max(1, M.fold<int>(0, (a, k) => math.max(a, P0.mo[k]!)));
    final L = students();
    final tot = P0.tot;
    final rk = 1 +
        L.where((x) => ptot(x['id']) > tot).length +
        L.takeWhile((x) => x['id'] != id).where((x) => ptot(x['id']) == tot).length;
    showDialog(
        context: context,
        builder: (dc) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
                child: card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Expanded(
                    child: Text('${s['name']}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 17, color: red ? const Color(0xffe5484d) : P.tx))),
                btn('إغلاق', () => Navigator.pop(dc), c: P.mut),
              ]),
              if (red)
                Text('🔴 ${tab == 'rp' ? 'الأكثر غياباً في هذا الشهر' : 'الأكثر غياباً في الشعبة'}',
                    style: const TextStyle(color: Color(0xffe5484d), fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Center(
                  child: Column(children: [
                SizedBox(
                    width: 120,
                    height: 120,
                    child: CustomPaint(
                        painter: Donut(P0.pc.toDouble(), P.bd, P.ac),
                        child: Center(
                            child: Text('${P0.pc}%',
                                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: P.tx))))),
                boldT('نسبة المشاركة في الدروس'),
                mutT('(الأيام التي شارك فيها ÷ أيام حضوره)', s: 13),
              ])),
              const SizedBox(height: 8),
              stat(['مرات المشاركة ${P0.tot}', 'أيام شارك فيها ${P0.dp}', if (P0.tot > 0) 'ترتيبه $rk من ${L.length}']),
              const SizedBox(height: 8),
              mutT('الحضور: حاضر ${T['p']} · غائب ${T['a']} · متأخر ${T['l']} · مجاز ${T['e']}\nالسلوك: 👍 ${b['g']} · ⚠️ ${b['b']}'),
              const SizedBox(height: 8),
              boldT('عدد مشاركاته شهرياً'),
              const SizedBox(height: 6),
              M.isEmpty
                  ? mutT('لا توجد مشاركات مسجلة بعد. استعمل زر «🙋» في تبويب الحضور.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: M
                              .map((m) => Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 9),
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    Text('${P0.mo[m]}', style: TextStyle(color: P.tx, fontSize: 13)),
                                    Container(
                                        width: 36,
                                        height: (P0.mo[m]! / mx * 110).roundToDouble() + 6,
                                        decoration: BoxDecoration(color: P.ac, borderRadius: BorderRadius.circular(6))),
                                    Text(m.substring(2), style: TextStyle(color: P.tx, fontSize: 11)),
                                  ])))
                              .toList()),
                    ),
            ])))));
  }

  /* ---- السلوك ---- */
  List<Widget> vBh() {
    final L = students();
    if (L.isEmpty) return none();
    return [
      card(Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [mutT('سجل السلوك'), btn('تصفير الكل', rb, c: P.mut)]), sc: true),
      qbox(),
      ...L.where(matchQ).map((s) {
        final b = (BEH[s['id']] ?? {'g': 0, 'b': 0}) as Map;
        return card(
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [nm(s), mutT('👍 ${b['g']} · ⚠️ ${b['b']}')]),
              const SizedBox(height: 6),
              wrap([
                btn('👍', () => bh(s['id'], 'g')),
                btn('⚠️', () => bh(s['id'], 'b'), c: P.r),
                btn('تصفير', () => bh0(s['id']), c: P.mut),
              ]),
            ]),
            sc: true);
      }),
    ];
  }

  /* ---- الجدول ---- */
  List<Widget> vSc() {
    const D = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس'];
    const cw = 92.0;
    Widget timeCell(int p, String k) {
      final v = '${pTime(p)[k] ?? ''}';
      return GestureDetector(
        onTap: () async {
          final r = await pickTime(v);
          if (r != null) setT(p, k, r);
        },
        onLongPress: () => setT(p, k, ''),
        child: bc(Text(v.isEmpty ? '--:--' : v, style: TextStyle(color: v.isEmpty ? P.mut : P.tx, fontSize: 15)), cw, bg: P.bg),
      );
    }

    final head = Row(children: [hc('', cw), for (var p = 1; p <= 6; p++) hc('$p', cw)]);
    final trows = <Widget>[head];
    for (final k in ['s', 'e']) {
      trows.add(Row(children: [
        hc(k == 's' ? 'تبدأ' : 'تنتهي', cw),
        for (var p = 0; p < 6; p++) timeCell(p, k),
      ]));
    }
    for (var i = 0; i < D.length; i++) {
      trows.add(Row(children: [
        hc(D[i], cw),
        for (var p = 0; p < 6; p++)
          bc(
              CommitField(
                key: ValueKey('sch_$i-$p'),
                initial: '${SCH['$i-$p'] ?? ''}',
                onCommit: (v) {
                  SCH['$i-$p'] = v;
                  save();
                },
              ),
              cw),
      ]));
    }
    return [
      card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        boldT('أوقات الحصص'),
        const SizedBox(height: 8),
        wrap([
          Text('تبدأ الأولى', style: TextStyle(color: P.tx)),
          OutlinedButton(
              onPressed: () async {
                final r = await pickTime(tsv);
                if (r != null) setState(() => tsv = r);
              },
              child: Text(tsv, style: TextStyle(color: P.tx))),
          Text('المدة (دقيقة)', style: TextStyle(color: P.tx)),
          SizedBox(width: 64, child: TextField(controller: ctl('td'), keyboardType: TextInputType.number, style: TextStyle(color: P.tx), decoration: deco(null))),
          Text('الاستراحة', style: TextStyle(color: P.tx)),
          SizedBox(width: 64, child: TextField(controller: ctl('tb'), keyboardType: TextInputType.number, style: TextStyle(color: P.tx), decoration: deco(null))),
          btn('توزيع تلقائي', autoT, c: P.ac),
        ]),
        const SizedBox(height: 8),
        stat([nowP()]),
        const SizedBox(height: 4),
        mutT('أو اضغط على أي وقت في الجدول لتعديله يدوياً (ضغطة مطولة لمسحه).', s: 13),
      ])),
      card(SingleChildScrollView(scrollDirection: Axis.horizontal, child: Column(children: trows))),
      card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        boldT('خطة الأسبوع'),
        const SizedBox(height: 6),
        CommitField(
          key: const ValueKey('plan'),
          initial: '${S['plan'] ?? ''}',
          minLines: 5,
          maxLines: 12,
          hint: 'اكتب خطتك الأسبوعية...',
          onCommit: (v) {
            S['plan'] = v;
            save();
          },
        ),
      ])),
    ];
  }

  /* ---- الدرجات ---- */
  Widget exEditor(List E) {
    final ch = <Widget>[
      boldT('إدارة الامتحانات'),
      mutT('غيّر الاسم أو الدرجة مباشرة في الحقول. الملحق جزء من الامتحان (مثل اصغاء وقراءة)، ومجموع الامتحان = الدرجة الأساسية + درجات الملاحق.', s: 14),
    ];
    for (var i = 0; i < E.length; i++) {
      final e = E[i] as Map;
      final subs = e['subs'] as List;
      ch.add(card(
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            wrap([
              CommitField(key: ValueKey('en_${e['id']}'), initial: '${e['name']}', width: 120, onCommit: (v) { if (v.trim() != '${e['name']}') exSet(i, -1, 'name', v); }),
              CommitField(key: ValueKey('em_${e['id']}'), initial: fmt(e['max']), width: 64, kb: const TextInputType.numberWithOptions(decimal: true), onCommit: (v) { if (num.tryParse(v) != num.tryParse('${e['max']}')) exSet(i, -1, 'max', v); }),
              mutT('الأساسية'),
              btn('حذف', () => exDel(i, -1), c: P.r),
            ]),
            for (var j = 0; j < subs.length; j++)
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: wrap([
                    Text('↳ ملحق:', style: TextStyle(color: P.tx)),
                    CommitField(key: ValueKey('sn_${subs[j]['id']}'), initial: '${subs[j]['name']}', width: 110, onCommit: (v) { if (v.trim() != '${subs[j]['name']}') exSet(i, j, 'name', v); }),
                    CommitField(key: ValueKey('sm_${subs[j]['id']}'), initial: fmt(subs[j]['max']), width: 64, kb: const TextInputType.numberWithOptions(decimal: true), onCommit: (v) { if (num.tryParse(v) != num.tryParse('${subs[j]['max']}')) exSet(i, j, 'max', v); }),
                    btn('حذف', () => exDel(i, j), c: P.r),
                  ])),
            const SizedBox(height: 8),
            wrap([
              SizedBox(width: 150, child: TextField(controller: ctl('sn$i'), style: TextStyle(color: P.tx), decoration: deco('اسم ملحق (اصغاء، قراءة...)'))),
              SizedBox(width: 70, child: TextField(controller: ctl('sm$i'), keyboardType: TextInputType.number, style: TextStyle(color: P.tx), decoration: deco('الدرجة'))),
              btn('+ ملحق امتحان', () => subAdd(i), c: P.ac),
            ]),
            mutT('المجموع: ${fmt(emax(e))}'),
          ])));
    }
    ch.add(wrap([
      SizedBox(width: 150, child: TextField(controller: ctl('en'), style: TextStyle(color: P.tx), decoration: deco('اسم امتحان جديد'))),
      SizedBox(width: 70, child: TextField(controller: ctl('em'), keyboardType: TextInputType.number, style: TextStyle(color: P.tx), decoration: deco('الدرجة'))),
      btn('+ إضافة امتحان', exAdd, c: P.ac),
    ]));
    return card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: ch));
  }

  String gradesTsv(List<Map> L, List E) {
    final h = ['الطالب'];
    for (final e in E) {
      h.add('${e['name']} (${fmt(e['max'])})');
      for (final x in (e['subs'] as List)) {
        h.add('${x['name']} (${fmt(x['max'])})');
      }
      if ((e['subs'] as List).isNotEmpty) h.add('المجموع (${fmt(emax(e))})');
    }
    h.add('المعدل');
    final r = [h.join('\t')];
    for (final s in L) {
      final g = GG(s['id']);
      final row = ['${s['name']}'];
      for (final e in E) {
        row.add('${g[e['id']] ?? ''}');
        for (final x in (e['subs'] as List)) {
          row.add('${g[x['id']] ?? ''}');
        }
        if ((e['subs'] as List).isNotEmpty) {
          final t = escore(s['id'], e);
          row.add(t == null ? '' : fmt(t));
        }
      }
      final a = avg(s['id']);
      row.add(a == null ? '' : '$a%');
      r.add(row.join('\t'));
    }
    return r.join('\n');
  }

  List<Widget> vGr() {
    final L = students();
    if (L.isEmpty) return none();
    final E = exs();
    const nameW = 130.0, cw = 80.0;
    final out = <Widget>[
      card(
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Expanded(child: mutT('الدرجات حسب الامتحانات المعرّفة', s: 14)),
            wrap([
              btn(edit ? 'إنهاء التعديل' : 'تعديل الجدول', () => setState(() => edit = !edit), c: edit ? P.mut : P.b),
              btn('مشاركة', () => shareFile('grades-${cname()}-${lday()}.csv', '\uFEFF${gradesTsv(L, E).replaceAll('\t', ',')}', mime: 'text/csv'), c: P.ac),
            ]),
          ]),
          ),
      qbox(),
    ];
    if (edit) out.add(exEditor(E));
    final h1 = <Widget>[hc('الطالب', nameW)];
    final h2 = <Widget>[hc('', nameW)];
    for (final e in E) {
      final subs = e['subs'] as List;
      if (subs.isEmpty) {
        h1.add(hc('${e['name']}', cw));
        h2.add(hc('(${fmt(e['max'])})', cw));
      } else {
        h1.add(hc('${e['name']}', cw * (subs.length + 2)));
        h2.add(hc('الأساسي (${fmt(e['max'])})', cw));
        for (final x in subs) {
          h2.add(hc('${x['name']} (${fmt(x['max'])})', cw));
        }
        h2.add(hc('المجموع (${fmt(emax(e))})', cw));
      }
    }
    h1.addAll([hc('المعدل', cw), hc('', cw)]);
    h2.addAll([hc('', cw), hc('', cw)]);
    final rows = <Widget>[Row(children: h1), Row(children: h2)];
    for (final s in L.where(matchQ)) {
      rows.add(ValueListenableBuilder<int>(
        key: ValueKey('gr_${s['id']}'),
        valueListenable: gn('${s['id']}'),
        builder: (_, __, ___) => Row(children: gRowCells(s, E, nameW, cw)),
      ));
    }
    out.add(card(SingleChildScrollView(scrollDirection: Axis.horizontal, child: Column(children: rows))));
    return out;
  }

  List<Widget> gRowCells(Map s, List E, double nameW, double cw) {
    final g = GG(s['id']);
    final a = avg(s['id']);
    final cells = <Widget>[bc(nm(s), nameW, a: Alignment.centerRight)];
    for (final e in E) {
      for (final x in [e, ...(e['subs'] as List)]) {
        final v = g[x['id']];
        final mx = num.tryParse('${x['max']}') ?? 0;
        final vs = (v == null) ? '' : '$v';
        final pv = num.tryParse(vs);
        cells.add(bc(
            CommitField(
              key: ValueKey('g_${s['id']}_${x['id']}'),
              initial: vs,
              align: TextAlign.center,
              kb: const TextInputType.numberWithOptions(decimal: true),
              fill: gc(pv == null || mx == 0 ? null : pv / mx * 100),
              onLive: (t) {
                final n = num.tryParse(t.trim());
                final gg = Map.of(GG(s['id']));
                gg[x['id']] = (t.trim().isEmpty || n == null) ? '' : fmt(math.min(math.max(n, 0), mx));
                GR[s['id']] = gg;
                saveSoon();
                gn('${s['id']}').value++; // تحديث لون الخانة والمجموع والمعدل لهذا الصف فقط
              },
              onCommit: (t) => setG(s['id'], x['id'], t, mx),
            ),
            cw));
      }
      if ((e['subs'] as List).isNotEmpty) {
        final t = escore(s['id'], e);
        cells.add(bc(Text(t == null ? '—' : '${fmt(t)}/${fmt(emax(e))}', style: TextStyle(color: P.tx, fontWeight: FontWeight.w800)), cw));
      }
    }
    cells.add(bc(
        Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: gc(a), borderRadius: BorderRadius.circular(8)),
            child: Text(a == null ? '—' : '$a%', style: TextStyle(color: P.tx, fontWeight: FontWeight.w800))),
        cw));
    cells.add(bc('${s['phone'] ?? ''}'.isNotEmpty ? btn('إبلاغ', () => notifyG(s['id']), c: P.ac) : const SizedBox(), cw));
    return cells;
  }

  void notifyG(String id) {
    final s = student(id)!;
    final g = GG(id);
    final p = <String>[];
    for (final e in exs()) {
      final v = escore(id, e as Map);
      if (v == null) continue;
      final d = (e['subs'] as List)
          .where((x) => g[x['id']] != null && g[x['id']] != '')
          .map((x) => '${x['name']} ${g[x['id']]}/${fmt(x['max'])}')
          .toList();
      p.add('${e['name']}: ${fmt(v)}/${fmt(emax(e))}${d.isNotEmpty ? ' (${d.join('، ')})' : ''}');
    }
    if (p.isEmpty) {
      msg('لا توجد درجات لهذا الطالب بعد');
      return;
    }
    final a = avg(id);
    openWa(s, 'السلام عليكم، درجات ولدكم ${s['name']} (${cname()}): ${p.join('، ')}، المعدل: ${a == null ? '—' : '$a%'}.');
  }

  /* ---- التقرير الشهري ---- */
  void shiftMon(int d) {
    final y = int.tryParse(mon.substring(0, 4)) ?? DateTime.now().year;
    final m = int.tryParse(mon.substring(5, 7)) ?? 1;
    final t = DateTime(y, m + d, 1);
    setState(() => mon = lday(t).substring(0, 7));
  }

  List<Widget> vRp() {
    final L = students();
    if (L.isEmpty) return none();
    final data = <List>[];
    for (var i = 0; i < L.length; i++) {
      data.add([i, L[i], cnt(L[i], mon)]);
    }
    data.sort((x, y) {
      final c = (y[2] as Map)['a'].compareTo((x[2] as Map)['a']);
      return c != 0 ? c : (x[0] as int).compareTo(y[0] as int);
    });
    const nameW = 140.0, cw = 64.0;
    final rows = <Widget>[
      Row(children: [hc('الطالب', nameW), hc('حاضر', cw), hc('غائب', cw), hc('متأخر', cw), hc('مجاز', cw), hc('نسبة الحضور', 90)])
    ];
    final tsv = StringBuffer('الطالب,حاضر,غائب,متأخر,مجاز,نسبة الحضور\n');
    for (final o in data) {
      final s = o[1] as Map;
      final c = o[2] as Map<String, int>;
      final t = c['p']! + c['a']! + c['l']! + c['e']!;
      final pc = t > 0 ? '${((c['p']! + c['l']!) / t * 100).round()}%' : '—';
      tsv.write('${s['name']},${c['p']},${c['a']},${c['l']},${c['e']},$pc\n');
      TextStyle ts() => TextStyle(color: P.tx, fontSize: 16);
      rows.add(Row(children: [
        bc(nm(s), nameW, a: Alignment.centerRight),
        bc(Text('${c['p']}', style: ts()), cw),
        bc(Text('${c['a']}', style: ts()), cw),
        bc(Text('${c['l']}', style: ts()), cw),
        bc(Text('${c['e']}', style: ts()), cw),
        bc(Text(pc, style: ts().copyWith(fontWeight: FontWeight.w800)), 90),
      ]));
    }
    return [
      card(Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Row(children: [
          IconButton(onPressed: () => shiftMon(1), icon: Icon(Icons.chevron_right, color: P.tx)),
          Text(mon, style: TextStyle(color: P.tx, fontSize: 18, fontWeight: FontWeight.w800)),
          IconButton(onPressed: () => shiftMon(-1), icon: Icon(Icons.chevron_left, color: P.tx)),
        ]),
        btn('مشاركة', () => shareFile('report-$mon.csv', '\uFEFF$tsv', mime: 'text/csv'), c: P.ac),
      ])),
      card(SingleChildScrollView(scrollDirection: Axis.horizontal, child: Column(children: rows))),
      card(mutT('نسبة الحضور = (حاضر + متأخر) ÷ كل الأيام المعتمدة. الجدول مرتب من الأكثر غياباً في الشهر المحدد، واضغط على اسم الطالب لرسم مشاركته.')),
    ];
  }

  /* ---- الطلاب ---- */
  List<Widget> vSt() {
    final L = students();
    final out = <Widget>[
      card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        boldT('أضف طلابك دفعة واحدة'),
        mutT('الصق الأسماء، كل اسم في سطر. يمكنك كتابة رقم ولي الأمر بعد فاصلة.', s: 14),
        const SizedBox(height: 6),
        TextField(controller: ctl('bulk'), minLines: 5, maxLines: 10, keyboardType: TextInputType.multiline, style: TextStyle(color: P.tx), decoration: deco('علي حسين كاظم, 0770xxxxxxx\nيوسف مصطفى جاسم')),
        const SizedBox(height: 8),
        btn('إضافة الطلاب', addBulk, c: P.ac),
      ])),
      card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        boldT('أو استورد الطلاب من ملف'),
        mutT('يدعم ملفات Excel (xlsx) وWord (docx) وCSV ونص عادي. بعد اختيار الملف تظهر الأسماء في المربع أعلاه لتراجعها، ثم اضغط «إضافة الطلاب». العمود الأول الاسم والثاني رقم ولي الأمر.', s: 14),
        const SizedBox(height: 8),
        wrap([
          btn('📂 اختيار ملف', impFile, c: P.ac),
          btn('تحميل نموذج', () => shareFile('نموذج_الطلاب.csv', '\uFEFFالاسم,رقم ولي الأمر\nعلي حسين كاظم,07701234567\nيوسف مصطفى جاسم,07801234567\n', mime: 'text/csv'), c: P.b),
          btn('لصق من الحافظة', pasteCb, c: P.ac),
        ]),
      ])),
      card(
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            boldT('الطلاب (${L.length})'),
            btn(eds ? 'إنهاء التعديل' : 'تعديل الطلاب', () => setState(() => eds = !eds), c: eds ? P.mut : P.b),
          ])),
    ];
    for (final s in L) {
      if (!eds) {
        out.add(card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [boldT('${s['name']}'), mutT('${s['phone'] ?? ''}'.isEmpty ? 'بدون رقم' : '${s['phone']}', s: 14)]), sc: true));
        continue;
      }
      final others = CLS.where((c) => c['id'] != S['cur']).toList();
      out.add(card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: CommitField(key: ValueKey('nm_${s['id']}'), initial: '${s['name']}', onCommit: (v) { if (v.trim() != '${s['name']}') stSet(s['id'], 'name', v); })),
          const SizedBox(width: 6),
          CommitField(key: ValueKey('ph_${s['id']}'), initial: '${s['phone'] ?? ''}', width: 130, hint: 'رقم ولي الأمر', kb: TextInputType.phone, onCommit: (v) { if (v.trim() != '${s['phone'] ?? ''}') stSet(s['id'], 'phone', v); }),
        ]),
        const SizedBox(height: 8),
        wrap([
          if (others.isNotEmpty)
            DropdownButton<String>(
              value: others.any((c) => c['id'] == mv[s['id']]) ? mv[s['id']] : null,
              hint: Text('اختر الشعبة...', style: TextStyle(color: P.mut)),
              dropdownColor: P.card,
              style: TextStyle(color: P.tx, fontSize: 16),
              items: others.map((c) => DropdownMenuItem<String>(value: c['id'], child: Text('${c['name']}${(c['sub'] ?? '') != '' ? ' – ${c['sub']}' : ''}'))).toList(),
              onChanged: (v) => setState(() => mv[s['id']] = v ?? ''),
            ),
          if (others.isNotEmpty) btn('نقل', () => stMove(s['id']), c: P.b),
          btn('حذف', () => del(s['id']), c: P.r),
        ]),
        if (CLS.length < 2) mutT('أضف شعبة أخرى من الشريط أعلاه لتتمكن من نقل الطلاب.', s: 13),
      ])));
    }
    out.add(card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      boldT('التصدير والنسخ الاحتياطي'),
      const SizedBox(height: 8),
      wrap([
        btn('جدول Excel', () => exportTxt('x'), c: P.b),
        btn('نسخة نصية', () => exportTxt('j')),
        btn('⬇ تنزيل / مشاركة JSON', dlJson),
        btn('⬆ استيراد ملف JSON', impJson, c: P.ac),
        btn('استرجاع من النص', rs, c: P.ac),
        btn('🧭 جولة تعريفية', () => tour(true), c: P.ac),
      ]),
      const SizedBox(height: 8),
      TextField(controller: ctl('io'), minLines: 5, maxLines: 10, keyboardType: TextInputType.multiline, style: TextStyle(color: P.tx), decoration: deco('هنا يظهر النص المصدَّر. للاسترجاع الصق النسخة الاحتياطية هنا ثم اضغط «استرجاع من النص».')),
      mutT('«تنزيل / مشاركة JSON» يفتح قائمة المشاركة لحفظ الملف في الجهاز أو إرساله.', s: 13),
    ])));
    return out;
  }

  /* ---- شريط الشعب ---- */
  Widget classBar() {
    // تأكد أن الشعبة الحالية موجودة فعلاً، وإلا اضبطها على أول شعبة
    if (CLS.isNotEmpty && !CLS.any((c) => c['id'] == S['cur'])) {
      S['cur'] = CLS.first['id'];
      save();
    }
    final String? curId = CLS.isEmpty ? null : '${S['cur']}';
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 6),
        child: wrap([
          DropdownButton<String>(
            value: curId,
            dropdownColor: P.card,
            style: TextStyle(color: P.tx, fontSize: 16),
            items: CLS.map((c) => DropdownMenuItem<String>(value: '${c['id']}', child: Text('${c['name']}${(c['sub'] ?? '') != '' ? ' – ${c['sub']}' : ''}'))).toList(),
            onChanged: (v) => upd(() => S['cur'] = v),
          ),
          SizedBox(width: 110, child: TextField(controller: ctl('nc'), style: TextStyle(color: P.tx), decoration: deco('اسم الشعبة'))),
          SizedBox(width: 80, child: TextField(controller: ctl('ns'), style: TextStyle(color: P.tx), decoration: deco('المادة'))),
          btn('+ إضافة', addC, c: P.ac),
          btn('تسمية', renC, c: P.mut),
          btn('حذف', delC, c: P.r),
        ]));
  }

  Widget tourCard() {
    final s = kTour[ti!];
    final last = ti == kTour.length - 1;
    return Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(10),
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                                color: P.card,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: P.ac, width: 2),
                                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 24)]),
                            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(s.t, style: TextStyle(color: P.tx, fontWeight: FontWeight.w800, fontSize: 18)),
                              const SizedBox(height: 6),
                              Text(s.x, style: TextStyle(color: P.tx, height: 1.6, fontSize: 15)),
                              const SizedBox(height: 10),
                              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                for (var i = 0; i < kTour.length; i++)
                                  Container(margin: const EdgeInsets.symmetric(horizontal: 3), width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: i == ti ? P.ac : P.bd)),
                              ]),
                              const SizedBox(height: 10),
                              wrap([
                                if (ti! > 0) btn('السابق', () => tourGo(-1), c: P.ac),
                                if (!last) btn('تخطي', tourEnd, c: P.ac),
                                btn(last ? 'ابدأ' : 'التالي', last ? tourEnd : () => tourGo(1)),
                              ]),
                            ])))))));
  }

  @override
  Widget build(BuildContext context) {
    P = MediaQuery.of(context).platformBrightness == Brightness.dark ? Pal.dk : Pal.lt;
    top = topAbs(tab == 'rp' ? mon : '');
    final body = {'att': vAtt, 'gr': vGr, 'bh': vBh, 'sc': vSc, 'rp': vRp, 'st': vSt}[tab]!();
    final hlTab = ti != null ? kTour[ti!].tab : null;
    final hlBrand = ti != null && kTour[ti!].hl == 'brand';

    final nav = Container(
      color: P.bg,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: kTabs.map((t) {
          final on = t[0] == tab;
          final hl = hlTab == t[0] && !hlBrand;
          return Padding(
              padding: const EdgeInsets.only(left: 6),
              child: GestureDetector(
                onTap: () => setState(() => tab = t[0]),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: on ? const LinearGradient(colors: [kGoldL, Color(0xffc4902f)]) : null,
                    color: on ? null : P.card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: hl ? P.ac : (on ? P.ac : P.bd), width: hl ? 3 : 1),
                    boxShadow: hl ? [BoxShadow(color: al(P.ac, .5), blurRadius: 8, spreadRadius: 3)] : null,
                  ),
                  child: Text(t[1], style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: on ? kPurple : P.tx)),
                ),
              ));
        }).toList(),
      ),
    );

    final header = Column(children: [
      const SizedBox(height: 10),
      Text('♛', style: TextStyle(color: P.ac, fontSize: 34, height: 1)),
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 40, vertical: 4),
        decoration: hlBrand ? BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: P.ac, width: 3), boxShadow: [BoxShadow(color: al(P.ac, .5), blurRadius: 8, spreadRadius: 3)]) : null,
        child: TextField(
          controller: ctl('brand'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: P.ac),
          decoration: InputDecoration(border: InputBorder.none, hintText: 'اكتب اسم إدارتك هنا', hintStyle: TextStyle(color: al(P.ac, .5), fontSize: 22)),
          onChanged: (v) {
            S['brand'] = v;
            setTitle();
            save();
          },
        ),
      ),
      Text('إعداد الأستاذ عبد الرحمن المشهداني', style: TextStyle(color: P.ac, fontWeight: FontWeight.w700, fontSize: 14)),
      Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 60, vertical: 8), decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.transparent, P.ac, Colors.transparent]))),
    ]);

    return Scaffold(
      backgroundColor: P.bg,
      body: Container(
        decoration: BoxDecoration(
          color: P.bg,
          gradient: RadialGradient(center: const Alignment(0, -1), radius: 1.1, colors: [al(P.ac, .22), Colors.transparent]),
        ),
        child: SafeArea(
          child: Stack(children: [
            DefaultTextStyle(
              style: TextStyle(color: P.tx, fontSize: 17, height: 1.5),
              child: CustomScrollView(slivers: [
                SliverToBoxAdapter(child: header),
                SliverPersistentHeader(pinned: true, delegate: _NavDelegate(nav)),
                SliverToBoxAdapter(
                    child: Center(
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 720),
                            child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  classBar(),
                                  ...body,
                                  Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(top: 18),
                                      padding: const EdgeInsets.all(18),
                                      decoration: BoxDecoration(border: Border(top: BorderSide(color: P.ac, width: 2))),
                                      child: Text('إعداد الأستاذ عبد الرحمن المشهداني', textAlign: TextAlign.center, style: TextStyle(color: P.ac, fontWeight: FontWeight.w700))),
                                  SizedBox(height: ti != null ? 280 : 20),
                                ]))))),
              ]),
            ),
            if (ti != null) tourCard(),
          ]),
        ),
      ),
    );
  }
}
