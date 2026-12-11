import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:assistente_ia_v2/main.dart';
import 'package:assistente_ia_v2/models/chat_message.dart';
import 'package:assistente_ia_v2/services/api_service.dart';
import 'package:assistente_ia_v2/services/chat_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChatMessage _msg(String texto, bool doUsuario) =>
    ChatMessage(text: texto, isUser: doUsuario, timestamp: '10:00');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Renderiza a tela inicial do Tutor Dev Mobile', (WidgetTester tester) async {
    await tester.pumpWidget(const TutorDevApp());
    expect(find.text('Tutor Dev Mobile'), findsOneWidget);
    expect(find.byType(ActionChip), findsNWidgets(3));
  });

  test('ChatStorageService salva, carrega e limpa o historico em JSON', () async {
    final storage = ChatStorageService();
    await storage.saveHistory([_msg('Oi', true), _msg('Ola!', false)]);

    final carregado = await storage.loadHistory();
    expect(carregado.map((m) => m.text), ['Oi', 'Ola!']);
    expect(carregado.first.isUser, isTrue);

    await storage.clearHistory();
    expect(await storage.loadHistory(), isEmpty);
  });

  test('Modo Contingencia sem servidor local devolve resposta simulada', () async {
    final api = ApiService(
      client: MockClient((_) async => throw http.ClientException('sem servidor')),
    );
    final r = await api.enviarConversa([_msg('Teste', true)], usarModoContingencia: true);
    expect(r['modelo'], 'contingencia-simulada');
    expect(r['resposta'], contains('Teste'));
  });

  test('Modo Contingencia usa a IA local quando ela responde', () async {
    late Map corpo;
    final api = ApiService(
      client: MockClient((req) async {
        corpo = jsonDecode(req.body);
        return http.Response(
          jsonEncode({'message': {'content': 'resposta local'}}),
          200,
        );
      }),
    );
    final r = await api.enviarConversa(
      [_msg('Meu nome e Higor', true), _msg('Prazer!', false), _msg('Qual meu nome?', true)],
      usarModoContingencia: true,
    );
    expect(r['resposta'], 'resposta local');
    expect(r['modelo'], startsWith('ia-local'));
    expect((corpo['messages'] as List).length, 4);
    expect(corpo['messages'][0]['role'], 'system');
    expect(corpo['messages'][2]['role'], 'assistant');
  });

  http.Response respostaGemini(String texto) => http.Response.bytes(
        utf8.encode(jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': texto}
                ]
              }
            }
          ]
        })),
        200,
      );

  String modeloDaUrl(http.Request req) =>
      RegExp(r'models/([^:]+)').firstMatch(req.url.path)!.group(1)!;

  test('Modelo sobrecarregado (503) passa para o proximo da lista', () async {
    final tentados = <String>[];
    final api = ApiService(
      apiKey: 'chave-de-teste',
      client: MockClient((req) async {
        tentados.add(modeloDaUrl(req));
        if (tentados.length == 1) return http.Response('{}', 503);
        return respostaGemini('ok');
      }),
    );
    final r = await api.enviarConversa([_msg('Oi', true)]);
    expect(r['resposta'], 'ok');
    expect(tentados, ['gemini-3.8-flash', 'gemini-flash-lite-latest']);
  });

  test('Modelo que nao responde a tempo passa para o proximo da lista', () async {
    final tentados = <String>[];
    final api = ApiService(
      apiKey: 'chave-de-teste',
      limiteDeTempo: const Duration(milliseconds: 100),
      client: MockClient((req) async {
        tentados.add(modeloDaUrl(req));
        if (tentados.length == 1) {
          await Future.delayed(const Duration(seconds: 2));
        }
        return respostaGemini('respondeu');
      }),
    );
    final r = await api.enviarConversa([_msg('Oi', true)]);
    expect(r['resposta'], 'respondeu');
    expect(r['modelo'], 'gemini-flash-lite-latest');
  });

  test('Conversa multi-turno envia papeis user e model ao Gemini', () async {
    late Map corpo;
    final api = ApiService(
      apiKey: 'chave-de-teste',
      client: MockClient((req) async {
        corpo = jsonDecode(req.body);
        return respostaGemini('Seu nome e Higor.');
      }),
    );
    await api.enviarConversa([
      _msg('Meu nome e Higor', true),
      _msg('Prazer!', false),
      _msg('Qual meu nome?', true),
    ]);
    expect(corpo['systemInstruction']['parts'][0]['text'], contains('Tutor Dev Mobile'));
    final contents = corpo['contents'] as List;
    expect(contents.map((c) => c['role']), ['user', 'model', 'user']);
  });

  test('Janela de contexto envia no maximo as 10 ultimas mensagens', () async {
    late Map corpo;
    final api = ApiService(
      client: MockClient((req) async {
        corpo = jsonDecode(req.body);
        return http.Response(jsonEncode({'message': {'content': 'ok'}}), 200);
      }),
    );
    final historico = [for (var i = 0; i < 15; i++) _msg('m$i', i.isEven)];
    await api.enviarConversa(historico, usarModoContingencia: true);
    final enviadas = corpo['messages'] as List;
    expect(enviadas.length, 11);
    expect(enviadas.first['role'], 'system');
    expect(enviadas[1]['content'], 'm5');
  });
}
