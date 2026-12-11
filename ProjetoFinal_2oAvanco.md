# Segundo Avanço do Projeto Final – Assistente Virtual IA

**Aluno:** Higor Eduardo Borges Oliveira
**Disciplina:** Programação para Dispositivos Móveis
**Projeto:** Tutor Dev Mobile – Assistente Virtual IA em Flutter
**Etapa:** segunda entrega – arquitetura híbrida, conversa com IA e persistência

---

## 1. Visão geral

Na primeira entrega, o foco foi a arquitetura e o armazenamento local do histórico, com a resposta da IA ainda simulada. Nesta segunda entrega, o assistente passou a conversar de verdade com uma IA. A base foi a estrutura do Laboratório 7, que reúne a comunicação com a API de IA (Laboratório 6) e a persistência em JSON (Laboratório 5).

O aplicativo agora:

- conversa com o Google Gemini, que lembra o que foi dito nas mensagens anteriores;
- guarda toda a conversa no aparelho, mesmo depois de fechar ou recarregar o app;
- continua funcionando quando a API em nuvem está fora do ar, graças ao **Modo Contingência**, que usa uma IA local ou, na falta dela, uma resposta simulada.

## 2. Especialização do assistente

O assistente foi especializado como **tutor acadêmico de programação mobile**, com o nome **Tutor Dev Mobile**. O público são estudantes de Engenharia da Computação que estão aprendendo Flutter e Dart, como na própria disciplina.

A especialização foi aplicada em dois pontos:

- **Comportamento:** uma instrução de sistema (`instrucaoSistema`) é enviada à IA em toda conversa. Ela pede respostas em português, curtas e didáticas, com exemplos simples de Flutter e Dart, e que a IA convide o estudante a voltar ao tema quando a pergunta fugir de programação.
- **Identidade visual:** cor principal verde-azulada (`Colors.teal`), ícone de capelo (`Icons.school`) na barra superior e uma tela inicial de boas-vindas com três sugestões de perguntas em botões (chips): “O que é um StatefulWidget?”, “Como funciona o setState?” e “Para que serve o Navigator?”.

## 3. Arquitetura de 4 camadas

![Arquitetura de 4 camadas com provedores em nuvem e local](imagens/diagrama_arquitetura.png)

| Camada | Arquivo / classe | Responsabilidade |
|---|---|---|
| 1. Apresentação | `lib/main.dart` – `ChatScreen` | Balões do chat, chips de sugestão, interruptor do Modo Contingência e botão de limpar |
| 2. Gestão de estado | `_ChatScreenState` | Lista de mensagens, indicador de carregamento e estado do Modo Contingência, atualizados com `setState()` |
| 3. Serviços | `lib/services/api_service.dart` e `chat_storage_service.dart` | Comunicação com a IA (com o chaveamento entre provedores) e gravação do histórico |
| 4. Provedores de IA | Google Gemini, IA local (Ollama / LM Studio) e resposta simulada | Gerar a resposta |

A tela não sabe qual provedor respondeu nem como o histórico é salvo: ela só chama os serviços. Por isso, trocar de provedor não exige mudar a interface.

## 4. Chaveamento entre nuvem e IA local

![Como o ApiService escolhe o provedor](imagens/diagrama_chaveamento.png)

Todo o chaveamento acontece dentro de um único método, `enviarConversa`, do `ApiService`. A tela sempre chama esse mesmo método, passando apenas a lista de mensagens e se o Modo Contingência está ligado:

```dart
final resultado = await _apiService.enviarConversa(
  _messages,
  usarModoContingencia: _modoContingencia,
);
```

**Modo normal (nuvem).** O serviço tenta os modelos do Gemini em ordem (`gemini-3.8-flash`, `gemini-flash-lite-latest` e `gemini-2.5-flash-lite`). Se um modelo estiver sobrecarregado (503), sem cota (429), indisponível para a chave (404) ou não responder em 20 segundos, o serviço passa para o próximo modelo da lista. Se todos falharem, aparece uma mensagem pedindo para ativar o Modo Contingência.

**Modo Contingência (local).** O serviço envia a conversa para um servidor de IA local, no padrão do Ollama (`http://localhost:11434/api/chat`, modelo `llama3.2`). Se não houver servidor local em até 5 segundos, ele devolve uma resposta simulada. Assim, o app continua funcionando mesmo sem internet.

```dart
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
    // Sem servidor de IA local: segue para a resposta simulada.
  }

  await Future.delayed(const Duration(seconds: 1));
  return {
    'modelo': 'contingencia-simulada',
    'resposta': '[Modo Contingencia] Contexto recebido (${historico.length} mensagens). '
        'Resposta simulada para: "$ultimaMensagem".',
  };
}
```

O endereço e o modelo da IA local podem ser trocados sem mexer no código, com `--dart-define=LOCAL_AI_ENDPOINT=...` e `--dart-define=LOCAL_AI_MODEL=...`, por exemplo para usar o LM Studio ou outro computador da rede local.

Cada resposta guarda o nome de quem respondeu, que aparece no topo do balão: o modelo do Gemini, `ia-local (llama3.2)` ou `contingencia-simulada`.

## 5. Conversa multi-turno

Para a IA lembrar do assunto, cada pedido envia as **últimas 10 mensagens** da conversa, e não só a última pergunta. No Gemini, cada mensagem vai com o papel de quem a escreveu: `user` para o estudante e `model` para a IA. A instrução de sistema do tutor vai separada, no campo `systemInstruction`.

```dart
final janelaContexto = historico.length > 10
    ? historico.sublist(historico.length - 10)
    : historico;

final contentsPayload = janelaContexto.map((msg) {
  return {
    'role': msg.isUser ? 'user' : 'model',
    'parts': [
      {'text': msg.text}
    ],
  };
}).toList();
```

O limite de 10 mensagens evita pedidos muito grandes, que gastam mais cota e demoram mais.

## 6. Persistência local

Cada mensagem é representada pela classe `ChatMessage`, com o texto, quem enviou, o modelo que respondeu e o horário. O `ChatStorageService` converte a lista inteira em JSON e grava no `SharedPreferences`, na chave `lab07_chat_history`. Ao abrir o app, a conversa é lida de volta.

```dart
Future<void> saveHistory(List<ChatMessage> messages) async {
  final prefs = await SharedPreferences.getInstance();
  final mappedList = messages.map((msg) => msg.toMap()).toList();
  await prefs.setString(_historyKey, jsonEncode(mappedList));
}
```

O histórico é salvo duas vezes a cada envio: logo depois da pergunta e de novo depois da resposta. Assim, a pergunta não se perde se o app for fechado enquanto a IA responde.

Na primeira entrega, o histórico ficava no banco Hive, que grava mensagem por mensagem. Nesta entrega, foi adotada a estrutura base obrigatória do Laboratório 7, com `SharedPreferences` e JSON. Como o envio já é limitado às últimas 10 mensagens, essa solução atende bem às conversas da etapa atual. Para históricos muito longos, o `ChatStorageService` pode voltar a usar o Hive sem mudar a tela, já que só ele acessa o armazenamento.

## 7. Segurança da chave da API

A chave do Gemini **não está no código** nem neste documento. Ela é lida com `String.fromEnvironment('GEMINI_API_KEY')` e informada só na hora de rodar:

```bash
flutter run -d chrome --dart-define=GEMINI_API_KEY=SUA_CHAVE
```

No computador do aluno, um atalho pede a chave uma única vez e a guarda no arquivo `chave_gemini.env`, que está no `.gitignore` e nunca é compartilhado.

## 8. Funcionamento

As imagens a seguir foram capturadas com o aplicativo rodando no Chrome e conversando com o Gemini.

**Tela inicial**, com a identidade do Tutor Dev Mobile e as sugestões de perguntas:

![Tela inicial do Tutor Dev Mobile](imagens/01_tela_inicial.png)

**Conversa multi-turno:** na primeira mensagem, o aluno informa o nome e pergunta sobre o `StatefulWidget`. Na segunda, pergunta o próprio nome e qual widget foi explicado. A IA responde “Seu nome é Higor, e o widget que acabei de explicar é o `StatefulWidget`”, o que mostra que o contexto foi mantido.

![Conversa com retenção de contexto](imagens/02_conversa_multiturno.png)

**Persistência:** depois de recarregar a página, a conversa continua na tela.

![Histórico mantido após recarregar o app](imagens/03_historico_apos_recarregar.png)

**Modo Contingência:** com o interruptor ligado, a resposta vem marcada como `contingencia-simulada` e informa quantas mensagens de contexto recebeu. Neste computador não há servidor de IA local instalado, por isso o fallback simulado foi usado.

![Resposta no Modo Contingência](imagens/04_modo_contingencia.png)

**Limpar histórico:** o botão de lixeira apaga a conversa e mostra a confirmação “Historico de conversa apagado.”.

![Histórico apagado](imagens/05_historico_limpo.png)

## 9. Testes

O comando `flutter analyze` não encontrou problemas, e os 8 testes automatizados foram aprovados (`flutter test`). Os testes simulam as respostas da API, sem gastar a cota nem precisar da chave.

| O que foi testado | Resultado |
|---|---|
| A tela inicial mostra o nome do tutor e as 3 sugestões | aprovado |
| O histórico é salvo em JSON, lido de volta e apagado | aprovado |
| Sem IA local, o Modo Contingência devolve a resposta simulada | aprovado |
| Com IA local respondendo, ela é usada e recebe a instrução do tutor e a conversa | aprovado |
| Modelo sobrecarregado (503) passa para o próximo da lista | aprovado |
| Modelo que não responde a tempo passa para o próximo da lista | aprovado |
| A conversa vai ao Gemini com os papéis `user` e `model` e com a instrução do tutor | aprovado |
| No máximo as 10 últimas mensagens são enviadas | aprovado |

Além disso, a conversa real com o Gemini foi testada no navegador, como mostram as imagens da seção 8.

## 10. Como executar

Com o Flutter instalado, dentro da pasta `assistente_ia_v2`:

```bash
flutter pub get
flutter run -d chrome --dart-define=GEMINI_API_KEY=SUA_CHAVE
```

Para os testes:

```bash
flutter analyze
flutter test
```

Para usar uma IA local no Modo Contingência, basta instalar o Ollama, baixar o modelo com `ollama pull llama3.2` e deixá-lo aberto antes de ligar o interruptor.

## 11. Cuidados e próximos passos

- **IA local:** o chaveamento para a IA local foi verificado por teste automatizado, mas não com um servidor Ollama real, que não está instalado neste computador. O próximo passo é instalar o Ollama e registrar uma resposta local.
- **Formatação das respostas:** o Gemini às vezes responde com marcações de Markdown (como `**` e blocos de código), que hoje aparecem como texto comum. Uma melhoria é exibir essas respostas já formatadas.
- **Chave no navegador:** na versão web, a chave fica embutida no app compilado. Isso é aceitável para a disciplina e para testes locais. Em uma versão publicada, a chamada ao Gemini deveria passar por um servidor próprio.

---

## Referências

- FLUTTER. *Flutter documentation*. Disponível em: https://docs.flutter.dev. Acesso em: 24 nov. 2026.
- GOOGLE. *Gemini API – Text generation*. Disponível em: https://ai.google.dev/gemini-api/docs/text-generation. Acesso em: 24 nov. 2026.
- OLLAMA. *Ollama API*. Disponível em: https://github.com/ollama/ollama/blob/main/docs/api.md. Acesso em: 24 nov. 2026.
- DART. *http package*. Disponível em: https://pub.dev/packages/http. Acesso em: 24 nov. 2026.
- FLUTTER. *shared_preferences*. Disponível em: https://pub.dev/packages/shared_preferences. Acesso em: 24 nov. 2026.
