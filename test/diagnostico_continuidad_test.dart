import 'package:flutter_test/flutter_test.dart';
import 'package:neuroplan_ai/models/chat_conversation.dart';

void main() {
  test('Un diagnóstico de continuidad conserva el ciclo en su historia', () {
    final conversacion = ChatConversation(
      id: 'diagnostico-2',
      title: 'Diagnóstico conversacional · 2026-12-20',
      createdAt: DateTime(2026, 12, 20),
      messages: [
        ChatMessageData(
          role: 'system',
          content:
              '${ChatConversation.marcaCicloDiagnosticoContinuidad}ciclo-1',
        ),
        ChatMessageData(
          role: 'model',
          content: '¿Qué te gustaría contarme primero?',
        ),
        ChatMessageData(role: 'user', content: 'He cambiado algunas rutinas.'),
      ],
    );

    expect(conversacion.cicloDiagnosticoContinuidadId, 'ciclo-1');
    expect(conversacion.cicloConciertoId, isNull);
    final recuperada = ChatConversation.fromJson(conversacion.toJson());
    expect(recuperada.cicloDiagnosticoContinuidadId, 'ciclo-1');
    expect(recuperada.messages.length, 3);
    expect(recuperada.messages.last.content, 'He cambiado algunas rutinas.');
  });

  test('Una conversación común o inicial no es diagnóstico de continuidad', () {
    final inicial = ChatConversation(
      id: 'inicial',
      title: 'Diagnóstico inicial',
      createdAt: DateTime(2026, 12, 1),
      messages: [
        ChatMessageData(role: 'user', content: 'Quiero conocerme mejor.'),
      ],
    );
    final sinCiclo = ChatConversation(
      id: 'sin-ciclo',
      title: 'Diagnóstico conversacional',
      createdAt: DateTime(2026, 12, 20),
      messages: [
        ChatMessageData(
          role: 'system',
          content: ChatConversation.marcaCicloDiagnosticoContinuidad,
        ),
      ],
    );

    expect(inicial.cicloDiagnosticoContinuidadId, isNull);
    expect(sinCiclo.cicloDiagnosticoContinuidadId, isNull);
  });
}
