import 'package:flutter/material.dart';

import 'models/chat_message.dart';
import 'services/api_service.dart';
import 'services/chat_storage_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TutorDevApp());
}

class TutorDevApp extends StatelessWidget {
  const TutorDevApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Tutor Dev Mobile',
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
      ),
      home: const ChatScreen(),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ApiService _apiService = ApiService();
  final ChatStorageService _storageService = ChatStorageService();

  List<ChatMessage> _messages = [];
  bool _carregando = false;
  bool _modoContingencia = false;

  static const List<String> _sugestoes = [
    'O que e um StatefulWidget?',
    'Como funciona o setState?',
    'Para que serve o Navigator?',
  ];

  @override
  void initState() {
    super.initState();
    _carregarHistorico();
  }

  Future<void> _carregarHistorico() async {
    final salvo = await _storageService.loadHistory();
    if (!mounted) return;
    setState(() {
      _messages = salvo;
    });
    _rolarParaOFinal();
  }

  String _horaAtual() {
    final now = DateTime.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  void _rolarParaOFinal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _enviarMensagem() async {
    final texto = _controller.text.trim();
    if (texto.isEmpty || _carregando) return;

    _controller.clear();

    final msgUsuario = ChatMessage(
      text: texto,
      isUser: true,
      timestamp: _horaAtual(),
    );

    setState(() {
      _messages.add(msgUsuario);
      _carregando = true;
    });
    _rolarParaOFinal();
    await _storageService.saveHistory(_messages);

    try {
      final resultado = await _apiService.enviarConversa(
        _messages,
        usarModoContingencia: _modoContingencia,
      );

      final msgIA = ChatMessage(
        text: resultado['resposta'] ?? 'Sem resposta.',
        isUser: false,
        modelo: resultado['modelo'] ?? 'Desconhecido',
        timestamp: _horaAtual(),
      );

      if (!mounted) return;
      setState(() {
        _messages.add(msgIA);
      });
    } catch (e) {
      final msgErro = ChatMessage(
        text: e.toString().replaceAll('Exception: ', ''),
        isUser: false,
        modelo: 'erro-requisicao',
        timestamp: _horaAtual(),
      );

      if (!mounted) return;
      setState(() {
        _messages.add(msgErro);
      });
    } finally {
      await _storageService.saveHistory(_messages);
      if (mounted) {
        setState(() {
          _carregando = false;
        });
        _rolarParaOFinal();
      }
    }
  }

  Future<void> _limparConversa() async {
    await _storageService.clearHistory();
    if (!mounted) return;
    setState(() {
      _messages.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Historico de conversa apagado.')),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.school),
            SizedBox(width: 8),
            Text('Tutor Dev Mobile'),
          ],
        ),
        actions: [
          Row(
            children: [
              const Text('Contingencia', style: TextStyle(fontSize: 12)),
              Switch(
                value: _modoContingencia,
                onChanged: (val) => setState(() => _modoContingencia = val),
              ),
            ],
          ),
          IconButton(
            tooltip: 'Limpar historico',
            icon: const Icon(Icons.delete_outline),
            onPressed: _messages.isEmpty ? null : _limparConversa,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.school, size: 56, color: colorScheme.primary),
                          const SizedBox(height: 12),
                          const Text(
                            'Ola! Sou o Tutor Dev Mobile.\nTire suas duvidas de Flutter e Dart.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final sugestao in _sugestoes)
                                ActionChip(
                                  label: Text(sugestao),
                                  onPressed: () {
                                    _controller.text = sugestao;
                                    _enviarMensagem();
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'O historico fica salvo automaticamente.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      return Align(
                        alignment: msg.isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(12),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.78,
                          ),
                          decoration: BoxDecoration(
                            color: msg.isUser
                                ? colorScheme.primaryContainer
                                : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!msg.isUser && msg.modelo.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    'IA (${msg.modelo})',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ),
                              Text(
                                msg.text,
                                style: const TextStyle(fontSize: 15),
                              ),
                              const SizedBox(height: 4),
                              Align(
                                alignment: Alignment.bottomRight,
                                child: Text(
                                  msg.timestamp,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Colors.black54,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_carregando) const LinearProgressIndicator(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      enabled: !_carregando,
                      onSubmitted: (_) => _enviarMensagem(),
                      decoration: const InputDecoration(
                        hintText: 'Digite sua mensagem...',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _carregando ? null : _enviarMensagem,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
