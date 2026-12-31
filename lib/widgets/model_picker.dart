import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n.dart';
import '../services/ai_service.dart';
import '../services/key_store.dart';
import '../services/session.dart';
import '../widgets.dart';

/// اختيار النموذج (Gemini / Groq) والموديل. يُحفظ فورًا عند التغيير.
class ModelPicker extends StatefulWidget {
  const ModelPicker({super.key});

  @override
  State<ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<ModelPicker> {
  String _provider = 'gemini';
  String _model = StudySession.defaultGemini;
  List<String> _models = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    final p = await SharedPreferences.getInstance();
    final provider = p.getString('ai_provider') ?? 'gemini';
    final def = provider == 'groq' ? StudySession.defaultGroq : StudySession.defaultGemini;
    var models = p.getStringList('models_$provider') ?? <String>[];
    if (!mounted) return;
    setState(() {
      _provider = provider;
      _model = p.getString('model_$provider') ?? def;
      _models = models;
      _loading = refresh || models.isEmpty;
    });
    if (!_loading) return;
    final ar = isAr(context);
    try {
      final keys = (await KeyStore.load(force: refresh))[provider]!;
      if (keys.isEmpty) throw Exception('NO_KEYS');
      Object? last;
      for (final k in keys) {
        try {
          models = provider == 'groq' ? await ContentEngine.listGroqModels(k) : await ContentEngine.listModels(k);
          last = null;
          break;
        } catch (e) {
          last = e;
        }
      }
      if (last != null) throw last;
      await p.setStringList('models_$provider', models);
      var model = p.getString('model_$provider') ?? def;
      if (models.isNotEmpty && !models.contains(model)) {
        model = models.contains(def) ? def : models.first;
        await p.setString('model_$provider', model);
      }
      if (mounted && _provider == provider) {
        setState(() {
          _models = models;
          _model = model;
        });
      }
    } catch (e) {
      if (mounted) toast(context, ContentEngine.errText(e, ar));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = {_model, ..._models}.toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr(context, '🧠 النموذج والموديل', '🧠 Provider & model'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'gemini', label: Text('Gemini')),
            ButtonSegment(value: 'groq', label: Text('Groq')),
          ],
          selected: {_provider},
          onSelectionChanged: (s) async {
            final p = await SharedPreferences.getInstance();
            await p.setString('ai_provider', s.first);
            await _load();
          },
        ),
        const SizedBox(height: 10),
        DropdownButton<String>(
          isExpanded: true,
          value: _model,
          items: [for (final m in items) DropdownMenuItem(value: m, child: Text(m, textDirection: TextDirection.ltr))],
          onChanged: (v) async {
            if (v == null) return;
            setState(() => _model = v);
            final p = await SharedPreferences.getInstance();
            await p.setString('model_$_provider', v);
          },
        ),
        TextButton.icon(
          onPressed: _loading ? null : () => _load(refresh: true),
          icon: _loading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.refresh),
          label: Text(tr(context, 'تحديث قائمة الموديلات', 'Refresh models')),
        ),
        if (_provider == 'groq')
          Text(
            tr(context, 'ملفات PDF والفيديو وإنشاء الصور تعمل تلقائيًا عبر Gemini.',
                'PDF, video and image creation run on Gemini automatically.'),
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
      ],
    );
  }
}
