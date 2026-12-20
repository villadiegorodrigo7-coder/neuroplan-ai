import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroplan_ai/models/chat_conversation.dart';
import 'package:neuroplan_ai/screens/chat_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('Abre una conversación larga por el mensaje más reciente',
      (tester) async {
    final mensajes = [
      for (var n = 1; n <= 75; n++)
        ChatMessageData(
          role: n.isOdd ? 'user' : 'model',
          content: 'Mensaje número $n',
        ),
    ];
    final chat = ChatConversation(
      id: 'conversacion-larga',
      title: 'Mi conversación',
      createdAt: DateTime(2026, 12, 20),
      messages: mensajes,
    );

    SharedPreferences.setMockInitialValues({
      'agora_chat_activo_local': chat.id,
      'chat_conversations': jsonEncode([chat.toJson()]),
    });
    await tester.runAsync(() => Supabase.initialize(
          url: 'https://example.com',
          anonKey: 'prueba',
          authOptions: const FlutterAuthClientOptions(
            autoRefreshToken: false,
            detectSessionInUri: false,
          ),
        ));

    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await tester.pump(const Duration(milliseconds: 800));

    final lista = find.byKey(
      const ValueKey('agora-conversacion-conversacion-larga'),
    );
    expect(lista, findsOneWidget);
    expect(tester.widget<ListView>(lista).reverse, isTrue);
    expect(find.text('Mensaje número 75'), findsOneWidget);
    expect(tester.widget<ListView>(lista).controller!.offset, 0);
  });
}
