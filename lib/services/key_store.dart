import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// مفاتيح Gemini و Groq المشتركة: الأدمن يحفظها في Firebase وكل الأجهزة تقرأها.
/// التشفير هنا يمنع قراءة المفاتيح مباشرة من قاعدة البيانات، لكنه لا يمنع
/// شخصًا يفكك ملف الـ APK. الحماية الكاملة تحتاج سيرفر وسيط.
class KeyStore {
  static const String _url = String.fromEnvironment('CLOUD_URL',
      defaultValue: 'https://hamo-a8a89-default-rtdb.asia-southeast1.firebasedatabase.app');
  static const String webApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const String _secret = String.fromEnvironment('CFG_SECRET');
  static const String _cache = 'ai_keys_cache';
  static const String _cacheAt = 'ai_keys_at';

  static String get _base =>
      (_url.isEmpty ? 'https://hamo-a8a89-default-rtdb.asia-southeast1.firebasedatabase.app' : _url)
          .replaceAll(RegExp(r'/+$'), '');

  static List<int> _xor(List<int> data, List<int> nonce) {
    final mac = Hmac(sha256, utf8.encode(_secret.isEmpty ? 'almaei-default' : _secret));
    final out = List<int>.filled(data.length, 0);
    var block = <int>[];
    for (var i = 0; i < data.length; i++) {
      if (i % 32 == 0) block = mac.convert([...nonce, ...utf8.encode('${i ~/ 32}')]).bytes;
      out[i] = data[i] ^ block[i % 32];
    }
    return out;
  }

  static String _seal(Map<String, List<String>> keys) {
    final r = Random.secure();
    final nonce = List<int>.generate(16, (_) => r.nextInt(256));
    return base64Encode([...nonce, ..._xor(utf8.encode(jsonEncode(keys)), nonce)]);
  }

  static Map<String, List<String>> _open(String? sealed) {
    final out = <String, List<String>>{'gemini': [], 'groq': []};
    if (sealed == null || sealed.isEmpty) return out;
    try {
      final b = base64Decode(sealed);
      final j = jsonDecode(utf8.decode(_xor(b.sublist(16), b.sublist(0, 16)))) as Map;
      for (final p in out.keys.toList()) {
        out[p] = [for (final k in (j[p] as List? ?? [])) k.toString()];
      }
    } catch (_) {}
    return out;
  }

  /// المفاتيح الحالية. تُحدَّث من السحابة كل 5 دقائق، وتعمل من النسخة المحفوظة بدون ذلك.
  static Future<Map<String, List<String>>> load({bool force = false}) async {
    final p = await SharedPreferences.getInstance();
    final age = DateTime.now().millisecondsSinceEpoch - (p.getInt(_cacheAt) ?? 0);
    if (force || age > 5 * 60 * 1000 || !p.containsKey(_cache)) {
      try {
        final res = await http.get(Uri.parse('$_base/ai_keys.json')).timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}: ${res.body}');
        final j = jsonDecode(res.body);
        await p.setString(_cache, j is Map ? (j['data'] ?? '').toString() : '');
        await p.setInt(_cacheAt, DateTime.now().millisecondsSinceEpoch);
      } catch (_) {
        if (force) rethrow;
      }
    }
    return _open(p.getString(_cache));
  }

  /// دخول الأدمن بحساب Firebase Authentication. يرجع (التوكن، الـ UID).
  static Future<(String, String)> signIn(String email, String password, String apiKey) async {
    final res = await http
        .post(
          Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$apiKey'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'password': password, 'returnSecureToken': true}),
        )
        .timeout(const Duration(seconds: 20));
    final j = jsonDecode(res.body) as Map;
    if (res.statusCode != 200) throw Exception(j['error']?['message'] ?? res.body);
    return (j['idToken'] as String, j['localId'] as String);
  }

  /// يحفظ المفاتيح. قواعد Firebase ترفض أي حساب غير مسجَّل في admins.
  static Future<void> save(Map<String, List<String>> keys, String idToken) async {
    final sealed = _seal(keys);
    final res = await http
        .put(Uri.parse('$_base/ai_keys.json?auth=$idToken'), body: jsonEncode({'data': sealed}))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 401 || res.statusCode == 403) throw Exception('NOT_ADMIN');
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}: ${res.body}');
    final p = await SharedPreferences.getInstance();
    await p.setString(_cache, sealed);
    await p.setInt(_cacheAt, DateTime.now().millisecondsSinceEpoch);
  }
}
