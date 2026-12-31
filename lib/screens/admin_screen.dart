import 'package:flutter/material.dart';
import '../l10n.dart';
import '../services/ai_service.dart';
import '../services/key_store.dart';
import '../widgets.dart';

/// لوحة الأدمن: دخول بحساب Firebase ثم إدارة مفاتيح Gemini و Groq
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _apiKey = TextEditingController(text: KeyStore.webApiKey);
  final _add = {'gemini': TextEditingController(), 'groq': TextEditingController()};
  Map<String, List<String>> _keys = {'gemini': [], 'groq': []};
  final Map<String, String> _status = {};
  String? _token;
  String _uid = '';
  bool _busy = false;
  bool _dirty = false;

  @override
  void dispose() {
    for (final c in [_email, _pass, _apiKey, ..._add.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    final ar = isAr(context);
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) {
        toast(
            context,
            e.toString().contains('NOT_ADMIN')
                ? (ar ? 'هذا الحساب ليس أدمن. أضف الـ UID التالي في admins: $_uid' : 'Not an admin. Add this UID under admins: $_uid')
                : ContentEngine.errText(e, ar));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() => _run(() async {
        final (token, uid) = await KeyStore.signIn(_email.text.trim(), _pass.text, _apiKey.text.trim());
        final keys = await KeyStore.load(force: true);
        if (!mounted) return;
        setState(() {
          _token = token;
          _uid = uid;
          _keys = keys;
        });
      });

  void _addKeys(String p) {
    final fresh = _add[p]!.text.split(RegExp(r'[\s,;]+')).where((k) => k.isNotEmpty);
    setState(() {
      _keys[p] = {..._keys[p]!, ...fresh}.toList();
      _add[p]!.clear();
      _dirty = true;
    });
  }

  Future<void> _save() => _run(() async {
        final ar = isAr(context);
        await KeyStore.save(_keys, _token!);
        if (!mounted) return;
        setState(() => _dirty = false);
        toast(context, ar ? 'تم حفظ المفاتيح ✅' : 'Keys saved ✅');
      });

  Future<void> _test(String p) => _run(() async {
        for (final k in List<String>.from(_keys[p]!)) {
          try {
            p == 'groq' ? await ContentEngine.listGroqModels(k) : await ContentEngine.listModels(k);
            _status[k] = '✅';
          } catch (_) {
            _status[k] = '❌';
          }
          if (!mounted) return;
          setState(() {});
        }
      });

  String _mask(String k) => k.length <= 10 ? '••••' : '${k.substring(0, 6)}••••${k.substring(k.length - 4)}';

  Widget _section(String p, String title) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('$title (${_keys[p]!.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              TextField(
                controller: _add[p],
                minLines: 2,
                maxLines: 5,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                    hintText: tr(context, 'الصق مفتاحًا أو أكثر (كل مفتاح في سطر)', 'Paste keys, one per line')),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: FilledButton.tonal(
                      onPressed: () => _addKeys(p), child: Text(tr(context, 'إضافة', 'Add'))),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                    onPressed: _busy ? null : () => _test(p), child: Text(tr(context, 'فحص المفاتيح', 'Test keys'))),
              ]),
              for (final k in _keys[p]!)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Text(_status[k] ?? '🔑'),
                  title: Text(_mask(k), textDirection: TextDirection.ltr),
                  trailing: IconButton(
                    tooltip: tr(context, 'حذف', 'Delete'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() {
                      _keys[p]!.remove(k);
                      _dirty = true;
                    }),
                  ),
                ),
            ],
          ),
        ),
      );

  Widget _field(TextEditingController c, String label, {bool hide = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          obscureText: hide,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'لوحة الأدمن', 'Admin panel'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: _token == null
            ? [
                _field(_email, tr(context, 'إيميل الأدمن', 'Admin email')),
                _field(_pass, tr(context, 'كلمة المرور', 'Password'), hide: true),
                if (KeyStore.webApiKey.isEmpty) _field(_apiKey, 'Firebase Web API Key'),
                FilledButton(onPressed: _busy ? null : _login, child: Text(tr(context, 'دخول', 'Sign in'))),
              ]
            : [
                _section('gemini', 'Gemini'),
                _section('groq', 'Groq'),
                const SizedBox(height: 8),
                FilledButton(
                    onPressed: _busy || !_dirty ? null : _save,
                    child: Text(tr(context, 'حفظ ونشر المفاتيح', 'Save & publish keys'))),
              ],
      ),
    );
  }
}
