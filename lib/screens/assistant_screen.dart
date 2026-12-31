import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import '../chat_style.dart';
import '../l10n.dart';
import '../services/ai_service.dart';
import '../services/local_db.dart';
import '../services/session.dart';
import '../widgets.dart';
import '../widgets/model_picker.dart';
import 'tool_hub_screen.dart';

/// قسم المساعد الذكي: محادثات حرة بدون ملفات، كل محادثة تُحفظ وتُستكمل لاحقًا
class AssistantHub extends StatelessWidget {
  const AssistantHub({super.key});

  @override
  Widget build(BuildContext context) {
    return ToolHubScreen(
      tool: 'assistant',
      title: tr(context, 'المساعد الذكي', 'AI Assistant'),
      icon: Icons.smart_toy_rounded,
      color: const Color(0xFF0EA5E9),
      newLabel: tr(context, 'محادثة جديدة مع المساعد', 'New chat with the assistant'),
      needsContent: false,
      onCreate: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AssistantChatScreen()));
      },
      onOpen: (row) async {
        List<Map<String, String>> hist = [];
        try {
          final d = jsonDecode(row['body'].toString()) as List;
          hist = [
            for (final m in d)
              {for (final e in (m as Map).entries) e.key.toString(): e.value.toString()}
          ];
        } catch (_) {}
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => AssistantChatScreen(history: hist, outputId: row['id'] as int)));
      },
    );
  }
}

class AssistantChatScreen extends StatefulWidget {
  final List<Map<String, String>>? history;
  final int? outputId;
  const AssistantChatScreen({super.key, this.history, this.outputId});

  @override
  State<AssistantChatScreen> createState() => _AssistantChatScreenState();
}

class _AssistantChatScreenState extends State<AssistantChatScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final ChatStyleController _style = ChatStyleController('ai');
  late List<Map<String, String>> _msgs;
  int? _outId;
  bool _sending = false;
  FileItem? _attach;

  static const _mimes = {
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp',
    'pdf': 'application/pdf', 'txt': 'text/plain', 'md': 'text/markdown', 'csv': 'text/csv',
    'json': 'text/plain', 'py': 'text/plain', 'dart': 'text/plain', 'java': 'text/plain',
    'c': 'text/plain', 'cpp': 'text/plain', 'js': 'text/plain', 'html': 'text/html',
  };

  Future<void> _pickAttachment() async {
    final res = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: _mimes.keys.toList());
    final f = res?.files.single;
    final path = f?.path;
    if (f == null || path == null || !mounted) return;
    final mime = _mimes[(f.extension ?? '').toLowerCase()];
    if (mime == null) return;
    var item = FileItem(await File(path).readAsBytes(), mime, f.name);
    if (item.isImage) item = (await ContentEngine.prepareImages([item])).first;
    if (!mounted) return;
    if (item.data.length > 14 * 1024 * 1024) {
      toast(context, tr(context, 'الملف أكبر من 14 ميجا', 'File is larger than 14 MB'));
      return;
    }
    setState(() => _attach = item);
  }

  Future<String> _keep(FileItem f) async {
    final dir = await getApplicationDocumentsDirectory();
    final ext = f.name.contains('.') ? f.name.split('.').last : 'bin';
    final path = '${dir.path}/att_${DateTime.now().microsecondsSinceEpoch}.$ext';
    await File(path).writeAsBytes(f.data);
    return path;
  }

  @override
  void initState() {
    super.initState();
    _msgs = widget.history != null ? List<Map<String, String>>.from(widget.history!) : [];
    _outId = widget.outputId;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    _style.dispose();
    super.dispose();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send() async {
    final typed = _ctrl.text.trim();
    final file = _attach;
    if ((typed.isEmpty && file == null) || _sending) return;
    final ar = isAr(context);
    final q = typed.isNotEmpty ? typed : (ar ? 'اشرح هذا المرفق' : 'Explain this attachment');
    setState(() => _sending = true); // يمنع الإرسال مرتين أثناء تحميل المفاتيح
    final cfg = await StudySession.cfg();
    if (!mounted) return;
    if (cfg == null) {
      setState(() => _sending = false);
      toast(context, tr(context, 'لا توجد مفاتيح ذكاء بعد. تواصل مع الأدمن', 'No AI keys yet. Contact the admin'));
      return;
    }
    _ctrl.clear();
    setState(() => _sending = true);
    try {
      final path = file == null ? null : await _keep(file);
      final future = ContentEngine.assistantReply(cfg, _msgs, q, attachment: file, attachmentPath: path);
      if (mounted) setState(() => _attach = null);
      _toBottom();
      await future;
      final body = jsonEncode(_msgs);
      if (_outId == null) {
        final t = q.length > 50 ? '${q.substring(0, 50)}…' : q;
        _outId = await LocalDB.instance.saveOutput(tool: 'assistant', title: t, body: body);
      } else {
        await LocalDB.instance.updateOutput(_outId!, body: body);
      }
    } catch (e) {
      if (mounted) {
        _ctrl.text = typed;
        setState(() => _attach = file);
        toast(context, ContentEngine.errText(e, ar));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _toBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'المساعد الذكي', 'AI Assistant')),
        actions: [
          IconButton(
              tooltip: tr(context, 'النموذج والموديل', 'Provider & model'),
              onPressed: () => showModalBottomSheet(
                  context: context,
                  showDragHandle: true,
                  builder: (_) => const SafeArea(
                      child: Padding(padding: EdgeInsets.all(16), child: ModelPicker()))),
              icon: const Icon(Icons.tune_rounded)),
          IconButton(tooltip: tr(context, 'الثيم والخلفية', 'Theme & background'), onPressed: () => _style.showPicker(context), icon: const Icon(Icons.palette_outlined))],
      ),
      body: ChatBackdrop(
        style: _style,
        child: Column(
        children: [
          Expanded(
            child: _msgs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        tr(context, 'اسألني عن أي شيء في دراستك — بدون الحاجة لرفع أي ملف.',
                            'Ask me anything about your studies — no files needed.'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _msgs.length + (_sending ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i >= _msgs.length) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                          ),
                        );
                      }
                      final m = _msgs[i];
                      final mine = m['role'] == 'user';
                      return ChatBubble(
                        style: _style,
                        mine: mine,
                        builder: (fg) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if ((m['mime'] ?? '').startsWith('image/') && File(m['file'] ?? '').existsSync())
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Image.file(File(m['file']!), height: 160, cacheHeight: 480),
                              )
                            else if (m['name'] != null)
                              Text('📎 ${m['name']}', style: TextStyle(color: fg, fontWeight: FontWeight.bold)),
                            SelectableText(m['text'] ?? '', style: TextStyle(color: fg, height: 1.6)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          if (_attach != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: InputChip(
                  avatar: Icon(_attach!.isImage ? Icons.image_outlined : Icons.description_outlined, size: 18),
                  label: Text(_attach!.name, overflow: TextOverflow.ellipsis),
                  onDeleted: () => setState(() => _attach = null),
                ),
              ),
            ),
          ChatInputBar(
            onAttach: _pickAttachment,
            style: _style,
            controller: _ctrl,
            hint: tr(context, 'اكتب سؤالك...', 'Type your question...'),
            sending: _sending,
            onSend: _send,
          ),
        ],
        ),
      ),
    );
  }
}
