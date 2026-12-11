import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chat_message.dart';

typedef RespostaIA = Map<String, String>;

class ApiService {
  // Injecao segura via --dart-define=GEMINI_API_KEY=...
  // (o atalho "Rodar Lab 7 com a chave.bat" usa --dart-define-from-file).
  static const String _apiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: 'SUA_API_KEY_AQUI',
  );

  // Endpoint padrao para IA Local (ex.: Ollama / LM Studio).
  static const String _localEndpoint = String.fromEnvironment(
    'LOCAL_AI_ENDPOINT',
    defaultValue: 'http://localhost:11434/api/chat',
  );
  static const String _localModel = String.fromEnvironment(
    'LOCAL_AI_MODEL',
    defaultValue: 'llama3.2',
  );

  static const List<String> _modelosDisponiveis = [
    'gemini-3.8-flash',
    'gemini-flash-lite-latest',
    'gemini-2.5-flash-lite',
  ];

  // Especializacao do assistente: tutor academico de programacao mobile.
  static const String instrucaoSistema =
      'Voce e o Tutor Dev Mobile, um tutor academico de programacao mobile '
      'para estudantes de Engenharia da Computacao. Responda em portugues do '
      'Brasil, de forma didatica e curta, explicando os conceitos de Flutter e '
      'Dart com exemplos simples. Quando a pergunta fugir de programacao, '
      'responda brevemente e convide o estudante a voltar ao tema.';

  final http.Client _client;
  final String _chave;
  final Duration limiteDeTempo;

  ApiService({
    http.Client? client,
    String? apiKey,
    this.limiteDeTempo = const Duration(seconds: 20),
  })  : _client = client ?? http.Client(),
        _chave = apiKey ?? _apiKey;

  Future<RespostaIA> enviarConversa(
    List<ChatMessage> historico, {
    bool usarModoContingencia = false,
  }) async {
    final ultimaMensagem = historico.last.text;

    final janelaContexto = historico.length > 10
        ? historico.sublist(historico.length - 10)
        : historico;

    // Modo Contingencia: tenta o servidor de IA Local e faz fallback simulado.
    if (usarModoContingencia) {
      try {
        final localResponse = await _client
            .post(
              Uri.parse(_localEndpoint),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'model': _localModel,
                'messages': [
                  {'role': 'system', 'content': instrucaoSistema},
                  ...janelaContexto.map((msg) => {
                        'role': msg.isUser ? 'user' : 'assistant',
                        'content': msg.text,
                      }),
                ],
                'stream': false,
              }),
            )
            .timeout(const Duration(seconds: 5));

        if (localResponse.statusCode == 200) {
          final data = jsonDecode(utf8.decode(localResponse.bodyBytes));
          return {
            'modelo': 'ia-local ($_localModel)',
            'resposta': data['message']['content'],
          };
        }
      } catch (_) {
        // Fallback caso nao haja servidor Ollama ativo na maquina.
      }

      await Future.delayed(const Duration(seconds: 1));
      return {
        'modelo': 'contingencia-simulada',
        'resposta':
            '[Modo Contingencia] Contexto recebido (${historico.length} mensagens). '
            'Resposta simulada para: "$ultimaMensagem".',
      };
    }

    if (_chave.isEmpty || _chave == 'SUA_API_KEY_AQUI') {
      throw Exception(
        'Chave da API nao configurada. Rode pelo atalho "Rodar Lab 7 com a chave.bat" '
        'ou ative o Modo Contingencia.',
      );
    }

    // Gemini usa os papeis 'user' e 'model' para manter o fio da conversa.
    final contentsPayload = janelaContexto.map((msg) {
      return {
        'role': msg.isUser ? 'user' : 'model',
        'parts': [
          {'text': msg.text}
        ],
      };
    }).toList();

    String ultimoErro = '';

    for (final modelo in _modelosDisponiveis) {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$modelo:generateContent?key=$_chave',
      );

      try {
        // Sem resposta em 20 s (servidor sobrecarregado), passa ao proximo modelo.
        final response = await _client
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'systemInstruction': {
                  'parts': [
                    {'text': instrucaoSistema}
                  ]
                },
                'contents': contentsPayload,
              }),
            )
            .timeout(limiteDeTempo);

        if (response.statusCode == 200) {
          final data = jsonDecode(utf8.decode(response.bodyBytes));
          final texto = data['candidates'][0]['content']['parts'][0]['text'];
          return {
            'modelo': modelo,
            'resposta': texto,
          };
        } else {
          ultimoErro = 'HTTP ${response.statusCode} ($modelo): ${response.body}';
          // 503/429: servidor ocupado ou limite gratuito. 404: modelo
          // inexistente para esta chave. Nos tres casos, tenta o proximo.
          if (response.statusCode == 503 ||
              response.statusCode == 429 ||
              response.statusCode == 404) {
            continue;
          }
          throw Exception(ultimoErro);
        }
      } catch (e) {
        ultimoErro = e.toString().replaceAll('Exception: ', '');
        if (modelo == _modelosDisponiveis.last) {
          throw Exception(
            'Nao foi possivel obter resposta dos modelos.\nDetalhe: $ultimoErro\n\nAtive o Modo Contingencia para continuar.',
          );
        }
      }
    }

    throw Exception(
      'Nao foi possivel obter resposta dos modelos.\nDetalhe: $ultimoErro\n\nAtive o Modo Contingencia para continuar.',
    );
  }
}
