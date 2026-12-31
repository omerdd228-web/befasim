import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../widgets/glass_ui.dart';
import 'fund_detail_screen.dart';

class _ChatMsg {
  final String role; // 'user' | 'model'
  final String text;
  final List<String> referencedFunds;
  final String? disclaimer;
  final bool isError;

  _ChatMsg({
    required this.role,
    required this.text,
    this.referencedFunds = const [],
    this.disclaimer,
    this.isError = false,
  });
}

class AiScreen extends StatefulWidget {
  final ApiClient api;
  final bool asPage;
  final String? initialFundCode;
  final String? autoPrompt;

  const AiScreen({
    super.key,
    required this.api,
    this.asPage = false,
    this.initialFundCode,
    this.autoPrompt,
  });

  @override
  State<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends State<AiScreen> {
  final _ctrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  static const _defaultDisclaimer =
      'Yatırım tavsiyesi değildir · yalnızca gerçek BEFAS verilerine dayalı analizdir.';

  final List<_ChatMsg> _messages = [
    _ChatMsg(
      role: 'model',
      text:
          'Merhaba! Ben Befasım AI. Gerçek BEFAS verilerin ve 12 metrikli Befasım Puanı üzerinden fonları karşılaştırabilir, risk-getiri dengesini senin için özetleyebilirim.\n\nAşağıdaki hazır sorulardan birine dokunabilir veya bir fon kodu yazabilirsin.',
      disclaimer: _defaultDisclaimer,
    ),
  ];
  bool _loading = false;

  final _quickPrompts = const [
    'En yüksek puanlı fonlar hangileri?',
    'Düşük riskli güçlü fonları özetle',
    '12 metrik puanı nasıl hesaplanıyor?',
    'Altın ve hisse fon farkı nedir?',
  ];

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _loading) return;
    _ctrl.clear();

    final historyPayload = _messages
        .where((m) => !m.isError)
        .map((m) => {'role': m.role, 'text': m.text})
        .toList();

    setState(() {
      _messages.add(_ChatMsg(role: 'user', text: text));
      _loading = true;
    });
    _scrollToBottom();

    try {
      final res = await widget.api.askAi(
        question: text,
        fundCode: widget.initialFundCode,
        history: historyPayload,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatMsg(
            role: 'model',
            text: res.answer,
            referencedFunds: res.referencedFunds,
            disclaimer: res.disclaimer.isNotEmpty ? res.disclaimer : _defaultDisclaimer,
          ),
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatMsg(
            role: 'model',
            text: e.toString().replaceFirst('Exception: ', ''),
            isError: true,
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        _scrollToBottom();
      }
    }
  }

  /// Raw **kalın** işaretlerini temizleyip ferah paragraflar ve gerçek kalın yazılar oluşturur.
  Widget _buildFormattedAiText(String raw, bool isError) {
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    final lines = normalized.split('\n');
    final baseColor = isError ? BefasimColors.coral : Colors.white.withOpacity(0.92);

    final widgets = <Widget>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) {
        if (widgets.isNotEmpty) {
          widgets.add(const SizedBox(height: 8));
        }
        continue;
      }

      // Markdown başlık işaretlerini temizle (### vb.)
      final cleaned = line.replaceFirst(RegExp(r'^#{1,4}\s*'), '');
      final isBullet = cleaned.startsWith('* ') || cleaned.startsWith('- ');
      final displayLine = isBullet ? cleaned.substring(2).trim() : cleaned;

      final spans = _parseBoldSpans(displayLine, baseColor);

      widgets.add(
        Padding(
          padding: EdgeInsets.only(bottom: isBullet ? 7 : 6),
          child: isBullet
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 8),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: BefasimColors.mint,
                        ),
                      ),
                    ),
                    Expanded(
                      child: RichText(
                        text: TextSpan(
                          style: TextStyle(fontSize: 13.2, height: 1.5, color: baseColor),
                          children: spans,
                        ),
                      ),
                    ),
                  ],
                )
              : RichText(
                  text: TextSpan(
                    style: TextStyle(fontSize: 13.2, height: 1.5, color: baseColor),
                    children: spans,
                  ),
                ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  List<TextSpan> _parseBoldSpans(String text, Color baseColor) {
    final parts = text.split('**');
    final spans = <TextSpan>[];
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      final isBold = i % 2 == 1;
      spans.add(
        TextSpan(
          text: parts[i],
          style: TextStyle(
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w400,
            color: isBold ? Colors.white : baseColor,
          ),
        ),
      );
    }
    return spans;
  }

  @override
  void initState() {
    super.initState();
    final ap = widget.autoPrompt;
    if (ap != null && ap.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _send(ap));
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: GlassCard(
            glow: true,
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        BefasimColors.emerald.withOpacity(0.35),
                        BefasimColors.teal.withOpacity(0.20),
                      ],
                    ),
                    border: Border.all(color: BefasimColors.mint.withOpacity(0.6)),
                  ),
                  child: const Icon(Icons.auto_awesome_rounded, color: BefasimColors.mint, size: 18),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Befasım AI',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Canlı BEFAS · 12 Metrikli Veri Analisti',
                        style: TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 34,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _quickPrompts.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final prompt = _quickPrompts[i];
              return GestureDetector(
                onTap: () => _send(prompt),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: Colors.white.withOpacity(0.06),
                    border: Border.all(color: BefasimColors.mint.withOpacity(0.28)),
                  ),
                  child: Text(
                    prompt,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white70),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            controller: _scrollCtrl,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            itemCount: _messages.length + (_loading ? 1 : 0),
            itemBuilder: (context, i) {
              if (_loading && i == _messages.length) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: GlassCard(
                      radius: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: BefasimColors.mint),
                          ),
                          SizedBox(width: 10),
                          Text(
                            'BEFAS verileri analiz ediliyor...',
                            style: TextStyle(fontSize: 12, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              final msg = _messages[i];
              final isUser = msg.role == 'user';
              return Align(
                alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.86),
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  child: isUser
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(18),
                              topRight: Radius.circular(18),
                              bottomLeft: Radius.circular(18),
                              bottomRight: Radius.circular(5),
                            ),
                            gradient: LinearGradient(
                              colors: [
                                BefasimColors.emerald.withOpacity(0.32),
                                BefasimColors.teal.withOpacity(0.20),
                              ],
                            ),
                            border: Border.all(color: BefasimColors.mint.withOpacity(0.45)),
                          ),
                          child: Text(
                            msg.text,
                            style: const TextStyle(fontSize: 13, height: 1.4, color: Colors.white),
                          ),
                        )
                      : GlassCard(
                          radius: 18,
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildFormattedAiText(msg.text, msg.isError),
                              if (msg.referencedFunds.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: msg.referencedFunds.map((code) {
                                    return GestureDetector(
                                      onTap: () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => FundDetailScreen(
                                              api: widget.api,
                                              fundCode: code,
                                              initialName: code,
                                            ),
                                          ),
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(10),
                                          color: BefasimColors.emerald.withOpacity(0.18),
                                          border: Border.all(color: BefasimColors.mint.withOpacity(0.45)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              code,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: BefasimColors.mint,
                                              ),
                                            ),
                                            const SizedBox(width: 3),
                                            const Icon(Icons.open_in_new_rounded, size: 11, color: BefasimColors.mint),
                                          ],
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                              if (!msg.isError) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    color: BefasimColors.amber.withOpacity(0.10),
                                    border: Border.all(color: BefasimColors.amber.withOpacity(0.32)),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.info_outline_rounded,
                                        size: 13,
                                        color: BefasimColors.amber,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          msg.disclaimer ?? _defaultDisclaimer,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            height: 1.35,
                                            fontWeight: FontWeight.w600,
                                            color: BefasimColors.amber.withOpacity(0.95),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 2, 16, widget.asPage ? 20 : 98),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.shield_outlined, size: 12, color: BefasimColors.amber.withOpacity(0.8)),
                  const SizedBox(width: 4),
                  Text(
                    'Yatırım tavsiyesi değildir · veri analizi amaçlıdır.',
                    style: TextStyle(
                      fontSize: 10.2,
                      color: BefasimColors.amber.withOpacity(0.82),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _send,
                      decoration: const InputDecoration(
                        hintText: 'Bir fon veya strateji sor...',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _send(_ctrl.text),
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: _loading
                            ? Colors.white.withOpacity(0.08)
                            : BefasimColors.emerald.withOpacity(0.28),
                        border: Border.all(
                          color: _loading
                              ? Colors.white.withOpacity(0.16)
                              : BefasimColors.mint.withOpacity(0.65),
                        ),
                      ),
                      child: Icon(
                        Icons.send_rounded,
                        size: 20,
                        color: _loading ? Colors.white38 : BefasimColors.mint,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    if (!widget.asPage) return content;
    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(
            widget.initialFundCode != null
                ? '${widget.initialFundCode} · AI Analiz'
                : 'Befasım AI',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: content,
      ),
    );
  }
}
