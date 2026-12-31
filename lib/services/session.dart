import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ai_service.dart';
import 'key_store.dart';
import 'text_utils.dart';

/// حالة المحتوى الحالي (الملف/الفيديو المستخرج) المشتركة بين شاشات التطبيق.
class StudySession extends ChangeNotifier {
  static final StudySession I = StudySession._();
  StudySession._();

  String content = '';
  List<Unit> units = [];

  /// المحتوى المحفوظ في قاعدة البيانات الذي تُربط به النواتج
  int? contentId;
  String contentTitle = '';

  /// صفوف النواتج الجارية (لتحديثها بدل إنشاء نسخة جديدة كل مرة)
  int? quizOutputId;
  int? chatOutputId;

  /// 'video' | 'page' | 'image'
  String unitKind = '';

  /// 'video' | 'files'
  String source = '';
  List<FileItem> files = [];

  /// أسئلة سابقة لتجنب تكرارها
  List<String> history = [];
  List<Map<String, String>> chat = [];

  /// المستوى -> الأسئلة
  Map<String, List<Map<String, dynamic>>> quizzes = {};
  Map<String, int> scores = {};
  int quizHints = 2;

  bool get hasContent => content.trim().isNotEmpty;
  bool get hasImages => files.any((f) => f.isImage);

  void setContent({
    required List<Unit> newUnits,
    required String kind,
    required String src,
    List<FileItem> newFiles = const [],
  }) {
    units = newUnits;
    unitKind = kind;
    source = src;
    files = List<FileItem>.from(newFiles);
    content = newUnits.map((u) => u.text).where((t) => t.isNotEmpty).join('\n\n').trim();
    history = [];
    chat = [];
    quizzes = {};
    scores = {};
    contentId = null;
    contentTitle = '';
    quizOutputId = null;
    chatOutputId = null;
    notifyListeners();
  }

  /// النص كما يُخزَّن في قاعدة البيانات (مع الدقائق أو فواصل الصفحات ليمكن إعادة تحميله)
  String get storageText {
    if (unitKind == 'video') {
      return units.map((u) => u.label.isEmpty ? u.text : '[${u.label}] ${u.text}').join('\n');
    }
    final sb = StringBuffer();
    for (var i = 0; i < units.length; i++) {
      sb.writeln('=== PAGE ${i + 1} ===');
      sb.writeln(units[i].text);
    }
    return sb.toString().trim();
  }

  void clear() {
    content = '';
    units = [];
    unitKind = '';
    source = '';
    files = [];
    history = [];
    chat = [];
    quizzes = {};
    scores = {};
    contentId = null;
    contentTitle = '';
    quizOutputId = null;
    chatOutputId = null;
    notifyListeners();
  }

  /// يربط المحتوى الحالي بصفّه المحفوظ
  void bind(int? id, String title) {
    contentId = id;
    contentTitle = title;
  }

  static const String defaultGemini = 'gemini-3.5-flash-lite';
  static const String defaultGroq = 'openai/gpt-oss-120b';

  /// المفاتيح المشتركة + اختيار المستخدم للنموذج والموديل
  static Future<AiCfg?> cfg() async {
    final keys = await KeyStore.load();
    final gemini = keys['gemini']!;
    final groq = keys['groq']!;
    if (gemini.isEmpty && groq.isEmpty) return null;
    final p = await SharedPreferences.getInstance();
    var provider = p.getString('ai_provider') ?? 'gemini';
    if (provider == 'gemini' && gemini.isEmpty) provider = 'groq';
    if (provider == 'groq' && groq.isEmpty) provider = 'gemini';
    return AiCfg(
      provider: provider,
      geminiModel: p.getString('model_gemini') ?? defaultGemini,
      groqModel: p.getString('model_groq') ?? defaultGroq,
      geminiKeys: gemini,
      groqKeys: groq,
      groqModels: p.getStringList('models_groq') ?? const [...ContentEngine.groqVisionModels],
    );
  }
}
