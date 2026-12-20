class ChatMessageData {
  final String role;
  final String content;

  ChatMessageData({required this.role, required this.content});

  Map<String, dynamic> toJson() => {'role': role, 'content': content};

  factory ChatMessageData.fromJson(Map<String, dynamic> json) =>
      ChatMessageData(role: json['role'], content: json['content']);
}

class ChatConversation {
  static const marcaCicloConcierto = 'CONCIERTO_FINAL_CICLO:';
  // Una conversación de continuidad por ciclo cerrado; sobrevive a la
  // sincronización con Supabase porque vive en los mensajes persistidos.
  static const marcaCicloDiagnosticoContinuidad =
      'DIAGNOSTICO_CONTINUIDAD_CICLO:';

  final String id;
  String title;
  final DateTime createdAt;
  List<ChatMessageData> messages;
  /// Señal persistente: Ágora terminó el diagnóstico y emitió el marcador.
  /// Permite recuperar la propuesta visual aunque falle la llamada posterior.
  bool diagnosticoCompleto;

  ChatConversation({
    required this.id,
    required this.title,
    required this.createdAt,
    List<ChatMessageData>? messages,
    this.diagnosticoCompleto = false,
  }) : messages = messages ?? [];

  String? get cicloConciertoId {
    for (final mensaje in messages) {
      if (mensaje.role != 'system') continue;
      final contenido = mensaje.content.trim();
      if (contenido.startsWith(marcaCicloConcierto)) {
        final idCiclo = contenido.substring(marcaCicloConcierto.length).trim();
        if (idCiclo.isNotEmpty) return idCiclo;
      }
    }
    return null;
  }

  String? get cicloDiagnosticoContinuidadId {
    for (final mensaje in messages) {
      if (mensaje.role != 'system') continue;
      final contenido = mensaje.content.trim();
      if (contenido.startsWith(marcaCicloDiagnosticoContinuidad)) {
        final id = contenido
            .substring(marcaCicloDiagnosticoContinuidad.length)
            .trim();
        if (id.isNotEmpty) return id;
      }
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'messages': messages.map((m) => m.toJson()).toList(),
        'diagnosticoCompleto': diagnosticoCompleto,
      };

  factory ChatConversation.fromJson(Map<String, dynamic> json) =>
      ChatConversation(
        id: json['id'],
        title: json['title'],
        createdAt: DateTime.parse(json['createdAt']),
        messages: (json['messages'] as List)
            .map((m) => ChatMessageData.fromJson(m))
            .toList(),
        diagnosticoCompleto: json['diagnosticoCompleto'] == true,
      );
}
