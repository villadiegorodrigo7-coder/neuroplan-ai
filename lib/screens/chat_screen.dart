import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/chat_conversation.dart';
import '../models/entrada_diario.dart';
import '../models/objetivo_rueda.dart';
import '../models/productividad_data.dart';
import '../services/acciones_agora.dart';
import '../services/chat_history_service.dart';
import '../services/concierto_final_service.dart';
import '../services/contexto_diagnostico_rueda.dart';
import '../services/diario_store.dart';
import '../services/gemini_service.dart';
import '../services/herramientas_service.dart';
import '../services/historial_rueda_service.dart';
import '../services/tasks_service.dart';
import '../services/voice_service.dart';
import '../theme/app_theme.dart';
import '../utils/fechas_breves.dart';
import '../widgets/agora_constellation_painter.dart';
import '../widgets/agora_immersive_voice.dart';
import '../widgets/plan_siguiente_ciclo_dialog.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    this.conciertoFinalSnapshot,
    this.diagnosticoContinuidadCicloId,
    this.onExit,
  });

  final ConciertoFinalSnapshot? conciertoFinalSnapshot;

  /// Si se solicita explícitamente desde Mi Pulso, recupera o abre el
  /// encuentro de continuidad de este ciclo ya cerrado.
  final String? diagnosticoContinuidadCicloId;

  /// Regresa a la navegación principal sin destruir el estado del chat.
  final VoidCallback? onExit;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _agoraMotionController;

  final _accionesPendientes = <String, AccionAgora>{};
  bool _guardandoAccion = false;
  List<ChatConversation> _conversations = [];
  ChatConversation? _current;

  bool _isLoading = false;

  /// La voz de Ágora empieza apagada: solo habla si la persona activa la bocina.
  /// La elección se recuerda en este dispositivo.
  bool _voiceReplyEnabled = false;

  /// La experiencia inmersiva solo se abre cuando Ágora va a responder con voz.
  bool _immersiveVoiceMode = false;
  bool _isListening = false;
  bool _deteniendoDictadoPorUsuario = false;
  String _textoAntesDeDictar = '';

  /// Cada vez que se empieza a dictar sube este número. Lo que llegue del
  /// micrófono con un número viejo se ignora: así un resultado tardío nunca
  /// vuelve a escribir en la caja después de enviar o de editar a mano.
  int _sesionDictado = 0;
  static const String _prefVoz = 'chat_voz_activada';

  bool _loadingHistory = true;
  List<CicloNeuroplan> _ciclosConcierto = const [];
  bool _cerrandoConcierto = false;
  bool _proponerInicioCiclo = false;
  bool _esPrimerCiclo = true;
  bool _iniciandoCiclo = false;
  bool _abriendoDiagnosticoContinuidad = false;

  @override
  void initState() {
    super.initState();
    _agoraMotionController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    HerramientasService.cambios.addListener(_actualizarCiclosConcierto);
    _loadHistory();
    _loadVoicePreference();
  }

  Future<void> _actualizarCiclosConcierto() async {
    final datos = await HerramientasService.cargar(consultarNube: false);
    if (mounted) setState(() => _ciclosConcierto = datos.ciclos);
  }

  Future<void> _loadVoicePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final activada = prefs.getBool(_prefVoz) ?? false;
      if (mounted) setState(() => _voiceReplyEnabled = activada);
    } catch (_) {
      // Si no se puede leer, la voz queda apagada.
    }
  }

  Future<void> _toggleVoiceReply() async {
    final nueva = !_voiceReplyEnabled;
    setState(() => _voiceReplyEnabled = nueva);
    if (!nueva) VoiceService.stopSpeaking();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefVoz, nueva);
    } catch (_) {}
  }

  /// Envía una sola vez el dictado de una sesión inmersiva. El callback
  /// onDone y el botón de detener pueden coincidir; la sesión evita duplicados.
  void _enviarDictadoInmersivoSiCorresponde(int sesion) {
    if (!mounted ||
        sesion != _sesionDictado ||
        !_immersiveVoiceMode ||
        _isLoading) {
      return;
    }

    final dictado = _controller.text.trim();
    if (dictado.isEmpty) return;

    // Se invalida la sesión antes de enviar: cualquier callback tardío queda
    // descartado y no puede volver a enviar el mismo reconocimiento.
    _sesionDictado++;
    _sendMessage(dictado);
  }

  /// Dictado: pulsa el micrófono, habla con calma y pulsa de nuevo para
  /// terminar. En el chat escrito el texto queda disponible para revisarlo.
  Future<void> _toggleDictado() async {
    if (_isListening) {
      final sesion = _sesionDictado;
      _deteniendoDictadoPorUsuario = true;
      try {
        await VoiceService.stopListening();
      } catch (error) {
        debugPrint('No se pudo detener el dictado: $error');
      } finally {
        _deteniendoDictadoPorUsuario = false;
      }
      if (!mounted) return;

      setState(() => _isListening = false);
      // Solo el botón de detener envía una sesión de voz inmersiva.
      _enviarDictadoInmersivoSiCorresponde(sesion);
      return;
    }

    _textoAntesDeDictar = _controller.text.trim();
    final sesion = ++_sesionDictado;
    setState(() => _isListening = true);

    final activado = await VoiceService.startListening(
      onResult: (texto, esFinal) {
        if (!mounted || sesion != _sesionDictado) return;
        final base = _textoAntesDeDictar;
        final unido = base.isEmpty ? texto : '$base $texto';
        _controller.text = unido;
        _controller.selection = TextSelection.collapsed(offset: unido.length);
        if (esFinal) _textoAntesDeDictar = unido;
      },
      onDone: () {
        if (!mounted || sesion != _sesionDictado) return;
        final terminoPorUsuario = _deteniendoDictadoPorUsuario;
        setState(() {
          _isListening = false;
          // Si Android cierra la escucha inesperadamente, permitimos
          // revisar el borrador en vez de enviarlo a medias.
          if (!terminoPorUsuario) _immersiveVoiceMode = false;
        });
        if (!terminoPorUsuario && _controller.text.trim().isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text(
              'El micrófono se interrumpió, pero tu dictado se conservó. '
              'Toca el micrófono para continuar o corrige el texto.',
            )),
          );
        }
      },
      onError: (mensaje) => debugPrint('Dictado interrumpido: $mensaje'),
    );

    if (!activado && mounted && sesion == _sesionDictado) {
      // Invalida cualquier callback tardío de una activación fallida.
      _sesionDictado++;
      setState(() => _isListening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No pude activar el micrófono. Revisa el permiso del navegador, o prueba con Chrome o Edge.',
          ),
        ),
      );
    }
  }

  static final _tituloSeguimientoAutomatico = RegExp(
    r'^(Revisión semanal · semana [0-9]+|Seguimiento de hábitos · [0-9]{4}-[0-9]{2}-[0-9]{2})$',
  );

  bool _visibleEnHistorial(ChatConversation conversacion) {
    if (!_tituloSeguimientoAutomatico.hasMatch(conversacion.title)) return true;
    final primerMensaje = conversacion.messages
        .where((mensaje) => mensaje.role != 'system')
        .firstOrNull;
    return primerMensaje?.role != 'model';
  }

  Iterable<ChatConversation> get _historialVisible =>
      _conversations.where(_visibleEnHistorial);

  Future<void> _loadHistory() async {
    final list = await ChatHistoryService.loadConversations();
    // Los borradores vacíos de compilaciones anteriores no son conversaciones.
    // Se ocultan sin eliminarlos de la base de datos.
    list.removeWhere(
      (c) => c.title == 'Nueva conversación' && c.messages.isEmpty,
    );

    final datos = await HerramientasService.cargar();
    if (!mounted) return;
    _ciclosConcierto = datos.ciclos;
    if (widget.conciertoFinalSnapshot != null) {
      _conversations = list;
      await _abrirConciertoFinalSiCorresponde();
      return;
    }

    // El diagnóstico conversacional se inicia una sola vez por cuenta.
    // La conversación queda guardada en el historial para poder retomarla
    // si la persona cierra la aplicación antes de terminar.
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid != null) {
      final prefs = await SharedPreferences.getInstance();
      final claveInicio = 'agora_diagnostico_inicial_v1_$uid';
      final yaIniciado = prefs.getBool(claveInicio) ?? false;
      if (!yaIniciado) {
        ChatConversation? diagnostico;
        for (final c in list) {
          if (c.title == 'Diagnóstico inicial') {
            diagnostico = c;
            break;
          }
        }
        if (diagnostico == null) {
          diagnostico = await ChatHistoryService.createConversation();
          diagnostico.title = 'Diagnóstico inicial';
          diagnostico.messages.add(
            ChatMessageData(role: 'model', content: 'Hola, ¿cómo te llamas?'),
          );
          list.insert(0, diagnostico);
          await ChatHistoryService.saveConversations(list);
        }
        await prefs.setBool(claveInicio, true);
      }
    }

    if (widget.diagnosticoContinuidadCicloId != null) {
      _conversations = list;
      if (await _abrirDiagnosticoContinuidad(
        widget.diagnosticoContinuidadCicloId!,
      )) {
        return;
      }
    }

    final prefsSeleccion = await SharedPreferences.getInstance();
    final usuarioSeleccion =
        Supabase.instance.client.auth.currentUser?.id ?? 'local';
    final idSeleccionado = prefsSeleccion.getString(
      'agora_chat_activo_$usuarioSeleccion',
    );
    ChatConversation? conversacionInicial;
    if (idSeleccionado != null) {
      for (final candidata in list) {
        if (candidata.id == idSeleccionado && _visibleEnHistorial(candidata)) {
          conversacionInicial = candidata;
          break;
        }
      }
    }
    conversacionInicial ??= list.where(_visibleEnHistorial).firstOrNull;

    if (!mounted) return;
    setState(() {
      _conversations = list;
      _current = conversacionInicial;
      _loadingHistory = false;
    });
    // No crear seguimientos automáticamente al abrir Ágora: la apertura
    // puede repetirse en distintas sesiones y generar conversaciones duplicadas.
    // Primero mostramos el final de la conversación: ninguna consulta
    // adicional de diagnóstico debe retrasar el desplazamiento inicial.
    _scrollToBottom(inmediato: true);
    // Los seguimientos existentes permanecen disponibles en el historial.
    await _recuperarDiagnosticoCompleto();
    await _actualizarPropuestaInicioCiclo();
  }

  /// Crea o recupera la conversación especial del ciclo. El contexto queda
  /// guardado en Supabase junto con la conversación para poder retomarla.
  Future<void> _abrirConciertoFinalSiCorresponde() async {
    final snapshot = widget.conciertoFinalSnapshot;
    if (snapshot == null || !mounted) return;

    final cicloId = snapshot.ciclo.id;
    final existente = _conversations.where((c) => c.cicloConciertoId == cicloId).firstOrNull;
    if (snapshot.ciclo.tieneConciertoCerrado) {
      setState(() {
        _current = existente;
        _loadingHistory = false;
      });
      return;
    }

    final esNueva = existente == null;
    final conv = existente ?? await ChatHistoryService.createConversation();
    conv.title = 'Concierto Final';

    final indiceContexto = conv.messages.indexWhere(
      (m) =>
          m.role == 'system' &&
          m.content.startsWith('CONCIERTO_FINAL_CONTEXTO:'),
    );
    final contextoGuardado =
        'CONCIERTO_FINAL_CONTEXTO:\n${snapshot.contextoParaAgora}';
    if (indiceContexto >= 0) {
      conv.messages[indiceContexto] = ChatMessageData(
        role: 'system',
        content: contextoGuardado,
      );
    } else {
      conv.messages.add(ChatMessageData(
        role: 'system',
        content: '${ChatConversation.marcaCicloConcierto}$cicloId',
      ));
      conv.messages.add(
        ChatMessageData(role: 'system', content: contextoGuardado),
      );
    }

    if (esNueva) {
      conv.messages.add(
        ChatMessageData(
          role: 'model',
          content: 'Podemos mirar juntos los momentos que marcaron este ciclo. ¿Qué te gustaría reconocer primero de tu recorrido?',
        ),
      );
      _conversations.insert(0, conv);
    }

    if (!mounted) return;
    setState(() {
      _current = conv;
      _loadingHistory = false;
      _proponerInicioCiclo = false;
    });
    await _persist();
    _scrollToBottom();
  }

  /// Una sola conversación fechada por ciclo ya cerrado. Se recupera si la
  /// persona vuelve desde Mi Pulso; nunca se duplica al abrir la pantalla.
  Future<bool> _abrirDiagnosticoContinuidad(String cicloId) async {
    if (_abriendoDiagnosticoContinuidad) return false;
    _abriendoDiagnosticoContinuidad = true;
    try {
      final datos = await HerramientasService.cargar();
      final ciclo = datos.ciclos
          .where((item) => item.id == cicloId && item.tieneConciertoCerrado)
          .firstOrNull;
      if (ciclo == null || !mounted) return false;

      var conversacion = _conversations
          .where((item) => item.cicloDiagnosticoContinuidadId == cicloId)
          .firstOrNull;
      if (conversacion == null) {
        conversacion = await ChatHistoryService.createConversation();
        conversacion.title =
            'Diagnóstico conversacional · ${ciclo.fechaFin ?? ciclo.fechaInicio}';
        conversacion.messages.add(ChatMessageData(
          role: 'system',
          content:
              '${ChatConversation.marcaCicloDiagnosticoContinuidad}$cicloId',
        ));
        conversacion.messages.add(ChatMessageData(
          role: 'model',
          content: 'Podemos revisar cómo estás ahora teniendo en cuenta '
              'lo que viviste, sin empezar de cero ni volver a calificar tu '
              'vida. ¿Qué te gustaría contarme primero?',
        ));
        _conversations.insert(0, conversacion);
        await _persist();
      }
      if (!mounted) return false;
      setState(() {
        _current = conversacion;
        _loadingHistory = false;
        _proponerInicioCiclo = false;
      });
      await _recordarChatActivo(conversacion);
      _scrollToBottom();
      return true;
    } catch (error) {
      debugPrint('No se pudo abrir el diagnóstico de continuidad: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No pude abrir esta conversación. Inténtalo de nuevo.'),
        ));
      }
      return false;
    } finally {
      _abriendoDiagnosticoContinuidad = false;
    }
  }

  CicloNeuroplan? get _cicloPendienteDeContinuidad {
    if (widget.conciertoFinalSnapshot != null) return null;
    final cerrados = _ciclosConcierto
        .where((item) => item.tieneConciertoCerrado)
        .toList();
    if (cerrados.isEmpty) return null;
    final ultimo = cerrados.last;
    if (_conversations.any(
      (conversacion) =>
          conversacion.cicloDiagnosticoContinuidadId == ultimo.id,
    )) {
      return null;
    }
    return ultimo;
  }

  /// Recupera una conversación que ya terminó pero cuya rueda no se generó.
  /// La comprobación se limita a una vez al día mientras no exista propuesta.
  Future<void> _recuperarDiagnosticoCompleto() async {
    try {
      ChatConversation? diagnostico;
      for (final conv in _conversations) {
        if (conv.title == 'Diagnóstico inicial') {
          diagnostico = conv;
          break;
        }
      }
      if (diagnostico == null) return;

      final data = await HerramientasService.cargar();
      final existente = data.diagnosticoConversacional;
      if (existente != null &&
          (existente.valoresPropuestos.isNotEmpty || existente.confirmado)) {
        return;
      }

      final historial = diagnostico.messages
          .where((m) => m.role != 'system' && m.content.trim().isNotEmpty)
          .map(
            (m) => {
              'role': m.role == 'user' ? 'user' : 'model',
              'content': m.content,
            },
          )
          .toList();
      final respuestasUsuario = historial
          .where((m) => m['role'] == 'user')
          .length;
      if (respuestasUsuario == 0) return;

      // La conversación puede cubrir varias preguntas en una sola respuesta.
      // No imponemos un mínimo artificial de turnos: el clasificador evalúa
      // el contenido real y el cierre integrador, no el número de mensajes.
      final tieneMarcador =
          diagnostico.diagnosticoCompleto ||
          diagnostico.messages.any(
            (m) => m.content.contains('[[DIAGNOSTICO_COMPLETO]]'),
          );
      var completo = tieneMarcador;
      if (!completo) {
        final uid = Supabase.instance.client.auth.currentUser?.id;
        if (uid == null) return;
        final prefs = await SharedPreferences.getInstance();
        final claveRevision =
            'agora_diagnostico_recuperacion_v1_${uid}_${diagnostico.id}';
        final hoy = EntradaDiario.claveFecha(DateTime.now());
        // Si el sondeo sigue abierto, no volvemos a clasificarlo cada vez
        // que se abre el chat. Se permite una nueva comprobación al día.
        if (prefs.getString(claveRevision) == hoy) return;
        completo = await GeminiService.diagnosticoConversacionalCompleto(
          historial,
        );
        await prefs.setString(claveRevision, hoy);
      }
      if (!completo) return;

      diagnostico.diagnosticoCompleto = true;
      if (!diagnostico.messages.any(
        (m) => m.role == 'system' && m.content == 'DIAGNOSTICO_COMPLETO',
      )) {
        diagnostico.messages.add(
          ChatMessageData(role: 'system', content: 'DIAGNOSTICO_COMPLETO'),
        );
      }
      await _persist();
      await _generarPropuestaDiagnostico(diagnostico);
    } catch (_) {
      // La recuperación nunca debe impedir entrar a la aplicación.
    }
  }

  /// La propuesta solo aparece al completar el diagnóstico y si no existe
  /// un ciclo activo. La persona debe confirmar con un botón explícito.
  Future<void> _actualizarPropuestaInicioCiclo() async {
    try {
      final conv = _current;
      if (conv == null ||
          conv.title != 'Diagnóstico inicial' ||
          !conv.diagnosticoCompleto) {
        if (mounted) setState(() => _proponerInicioCiclo = false);
        return;
      }
      final data = await HerramientasService.cargar();
      final anterior = data.ciclos.lastOrNull;
      if (mounted) {
        setState(() {
          _proponerInicioCiclo = anterior == null &&
              data.cicloActivo == null;
          _esPrimerCiclo = anterior == null;
        });
      }
    } catch (_) {
      // Un fallo al consultar el ciclo no debe bloquear la conversación.
    }
  }

  Future<void> _confirmarInicioCiclo() async {
    if (_iniciandoCiclo || !_proponerInicioCiclo) return;
    setState(() => _iniciandoCiclo = true);
    try {
      final datos = await HerramientasService.cargar();
      if (!mounted) return;
      if (datos.cicloActivo != null) {
        setState(() => _proponerInicioCiclo = false);
        return;
      }
      final anterior = datos.ciclos.lastOrNull;
      final plan = anterior == null
          ? null
          : await mostrarPlanSiguienteCiclo(
              context,
              anterior: anterior,
              objetivos: datos.objetivosRueda,
            );
      if (!mounted || (anterior != null && plan == null)) return;
      final ciclo = await HerramientasService.iniciarCiclo(
        despuesDe: anterior?.id,
        objetivosPausados: plan?.objetivosPausados ?? const {},
        primerPaso: plan?.primerPaso ?? '',
      );
      if (!mounted) return;
      final fecha = ciclo.inicio;
      final fechaTexto = fecha == null
          ? ciclo.fechaInicio
          : '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';
      final conv = _current;
      setState(() {
        _proponerInicioCiclo = false;
        if (conv != null) {
          conv.messages.add(
            ChatMessageData(
              role: 'model',
              content:
                  '${anterior == null ? 'Tu primer ciclo' : 'Tu nuevo ciclo'} de NEUROPLAN ha comenzado el $fechaTexto y tendrá una duración de 30 días. No se trata de hacerlo todo perfecto: vamos a observar tu tiempo, tu energía y aquello que quieras transformar, un día a la vez.',
            ),
          );
        }
      });
      await _persist();
      _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No pude iniciar el ciclo. Inténtalo de nuevo.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _iniciandoCiclo = false);
    }
  }

  Future<void> _generarPropuestaDiagnostico(ChatConversation conv) async {
    try {
      final data = await HerramientasService.cargar();
      final existente = data.diagnosticoConversacional;
      if (existente != null &&
          (existente.valoresPropuestos.isNotEmpty || existente.confirmado)) {
        return;
      }
      final historial = conv.messages
          .where((m) => m.role != 'system' && m.content.trim().isNotEmpty)
          .map(
            (m) => {
              'role': m.role == 'user' ? 'user' : 'model',
              'content': m.content,
            },
          )
          .toList();
      // Solo compartimos los antecedentes del diario con el generador:
      // las tareas pendientes no son evidencia para puntuar dimensiones vitales.
      final contextoDiario = await _construirContextoDiario();
      final propuesta = await GeminiService.proponerDiagnosticoConversacional(
        historial,
        contextoUsuario: contextoDiario,
      );
      if (propuesta == null) return;

      final actual = await HerramientasService.cargar();
      if (!mounted) return;
      final diagnostico =
          actual.diagnosticoConversacional ?? DiagnosticoConversacional();
      if (diagnostico.confirmado || diagnostico.valoresPropuestos.isNotEmpty)
        return;
      diagnostico
        ..valoresPropuestos = Map<String, int>.from(
          propuesta['valoresPropuestos'] as Map,
        )
        ..fundamentos = Map<String, String>.from(
          propuesta['fundamentos'] as Map,
        )
        ..resumen = (propuesta['resumen'] ?? '').toString();
      actual.diagnosticoConversacional = diagnostico;
      await HerramientasService.guardar(actual);

      final aviso = ChatMessageData(
        role: 'model',
        content: 'He preparado una primera hipótesis visual de tu Rueda de la Vida a partir de lo que conversamos. No es una calificación ni una conclusión definitiva. Puedes revisarla, ajustar cada dimensión y confirmarla cuando te represente, desde Mi Pulso.',
      );
      conv.messages.add(aviso);
      await _persist();
      if (mounted && _current?.id == conv.id) {
        setState(() {});
        _scrollToBottom();
      }
    } catch (_) {
      // La conversación sigue disponible aunque falle la propuesta visual.
    }
  }

  Future<void> _persist() async {
    await ChatHistoryService.saveConversations(_conversations);
  }

  Future<void> _recordarChatActivo(ChatConversation? conv) async {
    final uid = Supabase.instance.client.auth.currentUser?.id ?? 'local';
    final prefs = await SharedPreferences.getInstance();
    if (conv == null) {
      await prefs.remove('agora_chat_activo_$uid');
    } else {
      await prefs.setString('agora_chat_activo_$uid', conv.id);
    }
  }

  Future<void> _startNewChat() async {
    // Una conversación vacía es un borrador, no un chat que deba
    // duplicarse o guardarse cada vez que se pulsa «Nuevo chat».
    ChatConversation? conv;
    for (final candidata in _conversations) {
      if (candidata.title == 'Nueva conversación' &&
          candidata.messages.isEmpty) {
        conv = candidata;
        break;
      }
    }
    conv ??= await ChatHistoryService.createConversation();
    if (!mounted) return;
    final yaExiste = _conversations.any((c) => c.id == conv!.id);
    setState(() {
      if (!yaExiste) _conversations.insert(0, conv!);
      _current = conv;
    });
    // El borrador solo se persiste cuando se envía el primer mensaje.
    await _recordarChatActivo(conv);
    // El historial ya se cerró desde su propio botón «Nuevo».
  }

  void _selectConversation(ChatConversation conv) {
    setState(() {
      _current = conv;
    });
    _actualizarPropuestaInicioCiclo();
    _recordarChatActivo(conv);
    Navigator.of(context).maybePop();
    _scrollToBottom(inmediato: true);
  }

  Future<void> _deleteConversation(ChatConversation conv) async {
    setState(() {
      _conversations.removeWhere((c) => c.id == conv.id);
      _accionesPendientes.remove(conv.id);
      if (_current?.id == conv.id) {
        _current = _historialVisible.firstOrNull;
      }
    });
    await _persist();
  }

  String? _cicloDeConcierto(ChatConversation? conversacion) =>
      conversacion?.cicloConciertoId;

  String? _periodoConcierto(ChatConversation? conversacion) {
    final id = _cicloDeConcierto(conversacion);
    if (id == null) return null;
    final acceso = widget.conciertoFinalSnapshot?.ciclo;
    final ciclo = acceso?.id == id
        ? acceso
        : _ciclosConcierto.where((c) => c.id == id).firstOrNull;
    final inicio = ciclo?.inicio;
    final fin = ciclo?.fechaFin;
    return inicio == null || fin == null ? null : periodoBreve(inicio, fin);
  }

  Widget _panelConciertoFinal(ColorScheme scheme) {
    final cerrado = _conciertoFinalYaCerrado;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(
            cerrado
                ? Icons.check_circle_outline_rounded
                : Icons.music_note_rounded,
            color: scheme.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Concierto Final',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  cerrado
                      ? 'Ciclo cerrado · Disponible en tu historial'
                      : _cierreConciertoDisponible
                      ? 'Puedes cerrar tu ciclo cuando quieras.'
                      : 'Reflexión de cierre con Ágora',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  CicloNeuroplan? get _cicloConciertoActual {
    final id = _cicloDeConcierto(_current);
    return _ciclosConcierto.where((ciclo) => ciclo.id == id).firstOrNull;
  }

  bool get _cierreConciertoDisponible =>
      _cicloConciertoActual?.puedeRealizarConciertoFinal == true;

  bool get _conciertoFinalYaCerrado {
    final id = _cicloDeConcierto(_current);
    return id != null &&
        (_leyendoConciertoArchivado ||
            _cicloConciertoActual?.tieneConciertoCerrado == true ||
            _current!.messages.any((m) =>
                m.role == 'system' && m.content == 'CONCIERTO_FINAL_CERRADO:$id'));
  }

  bool get _leyendoConciertoArchivado =>
      widget.conciertoFinalSnapshot?.ciclo.tieneConciertoCerrado == true;

  Future<void> _confirmarCierreConciertoFinal() async {
    final conv = _current;
    final cicloId = _cicloDeConcierto(conv);
    if (conv == null ||
        cicloId == null ||
        !_cierreConciertoDisponible ||
        _conciertoFinalYaCerrado ||
        _cerrandoConcierto ||
        _isLoading) {
      return;
    }

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cerrar este ciclo'),
        content: const Text(
          'La reflexión del Concierto Final quedará concluida y el recorrido '
          'se conservará en Mi Pulso. Esta decisión no elimina tus registros. '
          '¿Deseas cerrar el ciclo?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Todavía no'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sí, cerrar ciclo'),
          ),
        ],
      ),
    );
    if (confirmar != true ||
        !mounted ||
        _current != conv ||
        _isLoading ||
        _cerrandoConcierto ||
        _conciertoFinalYaCerrado) {
      return;
    }

    _sesionDictado++;
    if (_isListening) VoiceService.stopListening();
    setState(() {
      _isListening = false;
      _cerrandoConcierto = true;
    });
    try {
      final pendiente = await ConciertoFinalService.cerrar(cicloId);
      _ciclosConcierto =
          (await HerramientasService.cargar(consultarNube: false)).ciclos;
      conv.messages.add(
        ChatMessageData(
          role: 'system',
          content: 'CONCIERTO_FINAL_CERRADO:$cicloId',
        ),
      );
      await _persist();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(pendiente
              ? 'Ciclo cerrado en este dispositivo. Se sincronizará al recuperar la conexión.'
              : 'Tu ciclo quedó cerrado. El recorrido permanece en Mi Pulso.'),
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Concierto Final: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo guardar el cierre. Vuelve a intentarlo.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _cerrandoConcierto = false);
    }
  }

  Future<void> _confirmarAccion(
    ChatConversation conversacion,
    AccionAgora accion,
  ) async {
    if (_guardandoAccion || _accionesPendientes[conversacion.id] != accion)
      return;
    final auth = Supabase.instance.client.auth;
    final cuenta = auth.currentUser?.id;
    setState(() {
      _guardandoAccion = true;
      _accionesPendientes.remove(conversacion.id);
    });
    try {
      await accion.guardar(
        cuentaVigente: () => mounted && auth.currentUser?.id == cuenta,
      );
      if (!mounted || auth.currentUser?.id != cuenta) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (accion.tipo) {
            TipoAccionAgora.notaRueda => 'Nota guardada en la rueda.',
            TipoAccionAgora.valorRueda => 'Valoración guardada en la rueda.',
            TipoAccionAgora.tarea => 'Tarea creada en la matriz.',
            TipoAccionAgora.avanceObjetivo => 'Avance guardado en la Rueda de Objetivos.',
          }),
        ),
      );
    } catch (_) {
      if (!mounted || auth.currentUser?.id != cuenta) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo confirmar el guardado. Revisa el destino antes de volver a intentarlo.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _guardandoAccion = false);
    }
  }

  Widget _confirmacionAccion(
    ChatConversation conversacion,
    AccionAgora accion,
  ) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(accion.titulo, style: Theme.of(context).textTheme.titleSmall),
            if (accion.tipo == TipoAccionAgora.avanceObjetivo) ...[
              Text(accion.objetivo!.meta),
              Text('Puntuación: ${accion.valor}/10'),
            ],
            if (accion.texto.isNotEmpty)
              Text(accion.texto, maxLines: 3, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: _guardandoAccion
                      ? null
                      : () => _confirmarAccion(conversacion, accion),
                  child: const Text('Confirmar guardado'),
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _accionesPendientes.remove(conversacion.id),
                  ),
                  child: const Text('Descartar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool _permiteAcciones(ChatConversation conversacion) =>
      conversacion.title != 'Diagnóstico inicial' &&
      conversacion.cicloDiagnosticoContinuidadId == null &&
      _cicloDeConcierto(conversacion) == null;

  Future<void> _sendMessage([String? voiceText]) async {
    if (_loadingHistory ||
        _isLoading ||
        _cerrandoConcierto ||
        _conciertoFinalYaCerrado) {
      return;
    }
    // Se cierra el dictado y se ignora lo que el micrófono todavía entregue.
    _sesionDictado++;
    if (_isListening) {
      setState(() => _isListening = false);
      VoiceService.stopListening();
    }
    final text = (voiceText ?? _controller.text).trim();
    if (text.isEmpty) return;

    if (_current == null) {
      final conv = await ChatHistoryService.createConversation();
      setState(() {
        _conversations.insert(0, conv);
        _current = conv;
      });
    }

    final conv = _current!;
    final isFirstMessage = conv.messages.isEmpty;

    setState(() {
      conv.messages.add(ChatMessageData(role: 'user', content: text));
      if (isFirstMessage) {
        conv.title = ChatHistoryService.buildTitle(text);
      }
      _isLoading = true;
      _controller.clear();
    });
    _scrollToBottom();

    // Mostrar el mensaje inmediatamente y preparar el contexto local mientras
    // se persiste. Esperar estas tres operaciones en paralelo evita varias
    // demoras consecutivas antes de consultar a Ágora.
    final herramientasFuturas =
        HerramientasService.cargar(consultarNube: false);
    await Future.wait<void>([
      _persist(),
      _recordarChatActivo(conv),
    ]);

    // El último mensaje (el que acaba de escribir el usuario) se envía aparte
    // en sendMessage, así que se excluye del historial para no duplicarlo.
    final history = conv.messages
        .sublist(0, conv.messages.length - 1)
        .where((m) => m.role != 'system')
        .map((m) => {'role': m.role, 'content': m.content})
        .toList();

    // El historial completo sigue almacenado en la cuenta, pero enviar
    // cientos de turnos en cada consulta aumenta el costo y la latencia.
    // Los antecedentes estructurados de la persona llegan por separado.
    const maxMensajesDeContexto = 40;
    if (history.length > maxMensajesDeContexto) {
      history.removeRange(0, history.length - maxMensajesDeContexto);
    }

    // Una conversación que empieza con un mensaje de Ágora (como el diagnóstico
    // inicial) se envía con un primer turno de la persona, porque el servicio
    // de IA exige que la conversación empiece por ella.
    if (history.isNotEmpty && history.first['role'] == 'model') {
      final mensajeDeContexto = conv.title == 'Diagnóstico inicial'
          ? 'Estoy comenzando el diagnóstico inicial de NEUROPLAN y respondo al saludo de Ágora.'
          : 'Quiero continuar esta conversación con Ágora.';
      history.insert(0, {'role': 'user', 'content': mensajeDeContexto});
    }

    final auth = Supabase.instance.client.auth;
    final cuenta = auth.currentUser?.id;
    final datos = await herramientasFuturas;
    if (!mounted || auth.currentUser?.id != cuenta) return;
    final objetivos = _permiteAcciones(conv) &&
            datos.puedeCrearRuedaObjetivos(DateTime.now())
        ? datos.objetivosEnCurso.take(20).toList()
        : const <ObjetivoRueda>[];
    final contexto = await _construirContextoUsuario(
      conv, datos, objetivos: objetivos,
      incluirAntecedentesDiagnostico: conv.title == 'Diagnóstico inicial',
    );
    if (!mounted || auth.currentUser?.id != cuenta) return;
    final respuestaAgora = await GeminiService.sendMessage(
      text,
      history: history,
      contextoUsuario: contexto,
    );
    final esDiagnostico = conv.title == 'Diagnóstico inicial';
    final extraccion = ContextoDiagnosticoRueda.extraer(
      respuestaAgora,
      esDiagnostico
          ? conv.messages
                .where((mensaje) => mensaje.role == 'user')
                .map((mensaje) => mensaje.content)
          : const <String>[],
    );
    if (esDiagnostico &&
        extraccion.notas.isNotEmpty &&
        mounted &&
        Supabase.instance.client.auth.currentUser?.id == cuenta) {
      try {
        final datos = await HerramientasService.cargar();
        if (mounted &&
            Supabase.instance.client.auth.currentUser?.id == cuenta) {
          final rueda =
              datos.diagnosticoConversacional ?? DiagnosticoConversacional();
          if (rueda.agregarContexto(extraccion.notas)) {
            datos.diagnosticoConversacional = rueda;
            await HerramientasService.guardar(datos);
          }
        }
      } catch (_) {
        // El chat sigue disponible si no se puede guardar el contexto.
      }
    }
    final diagnosticoCompleto =
        conv.title == 'Diagnóstico inicial' &&
        (respuestaAgora.contains('[[DIAGNOSTICO_COMPLETO]]') ||
            conv.diagnosticoCompleto);
    if (diagnosticoCompleto) {
      conv.diagnosticoCompleto = true;
      if (!conv.messages.any(
        (m) => m.role == 'system' && m.content == 'DIAGNOSTICO_COMPLETO',
      )) {
        conv.messages.add(
          ChatMessageData(role: 'system', content: 'DIAGNOSTICO_COMPLETO'),
        );
      }
    }
    const marcadorCierre = '[[CONCIERTO_FINAL_CIERRE_DISPONIBLE]]';
    final interpretada = AccionAgora.interpretar(
      extraccion.mensaje, objetivos: objetivos,
    );
    final response = interpretada.mensaje
        .replaceAll('[[DIAGNOSTICO_COMPLETO]]', '')
        .replaceAll(marcadorCierre, '')
        .trim();

    if (!mounted || auth.currentUser?.id != cuenta) return;
    setState(() {
      if (_permiteAcciones(conv) && interpretada.accion != null) {
        _accionesPendientes[conv.id] = interpretada.accion!;
      }
      if (response.isNotEmpty) {
        conv.messages.add(ChatMessageData(role: 'model', content: response));
      }
      _isLoading = false;
    });
    _scrollToBottom();
    await _persist();

    if (diagnosticoCompleto) {
      await _generarPropuestaDiagnostico(conv);
      await _actualizarPropuestaInicioCiclo();
    }

    if (_voiceReplyEnabled &&
        mounted &&
        response.isNotEmpty &&
        interpretada.accion == null) {
      setState(() => _immersiveVoiceMode = true);
      await VoiceService.speak(response);
    }
  }

  Future<String?> _construirContextoUsuario(
    ChatConversation conversacionActual,
    HerramientasData data, {
    required List<ObjetivoRueda> objetivos,
    bool incluirAntecedentesDiagnostico = false,
  }) async {
    final partes = <String>[];
    final diagnostico = data.diagnosticoConversacional;

    if (incluirAntecedentesDiagnostico) {
      partes.add(ContextoDiagnosticoRueda.instrucciones);
    }
    if (conversacionActual.cicloDiagnosticoContinuidadId case final id?) {
      final cicloAnterior = data.ciclos
          .where((ciclo) => ciclo.id == id && ciclo.tieneConciertoCerrado)
          .firstOrNull;
      if (cicloAnterior != null) {
        partes.insert(
          0,
          'MODO DIAGNÓSTICO CONVERSACIONAL DE CONTINUIDAD. '
          'La persona eligió abrir una conversación nueva después del ciclo '
          'que comenzó ${cicloAnterior.fechaInicio} y terminó '
          '${cicloAnterior.fechaFin ?? 'sin fecha registrada'}. '
          'No repitas el diagnóstico inicial ni sus doce preguntas. '
          'No hagas nuevas propuestas numéricas para la Rueda de la Vida. '
          'La Rueda de la Vida conserva su historia; preguntar por el '
          'significado de una valoración no equivale a modificarla. '
          'Pregúntale qué cambió, qué permanece y qué le importa hoy '
          'sin convertir esas áreas en un cuestionario ni asumir mejoría '
          'o empeoramiento por una cifra. La conversación es voluntaria, '
          'no clínica, admite pausas y mantiene las decisiones en manos '
          'de la persona.',
        );
        final concierto = _conversations
            .where((c) => c.cicloConciertoId == id)
            .firstOrNull;
        if (concierto != null) {
          final experiencias = concierto.messages
              .where((m) => m.role == 'user' && m.content.trim().isNotEmpty)
              .toList()
              .reversed
              .take(5)
              .toList()
              .reversed
              .map((m) => '- ${_recortar(m.content, max: 280)}')
              .join('\n');
          if (experiencias.isNotEmpty) {
            partes.add('Lo que la persona expresó en el Concierto Final '
                'del ciclo anterior, no necesariamente vigente hoy:\n'
                '$experiencias');
          }
        }
        final diagnosticosAnteriores = _conversations
            .where((c) =>
                c.cicloDiagnosticoContinuidadId != null &&
                c.id != conversacionActual.id &&
                c.createdAt.isBefore(conversacionActual.createdAt))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        for (final anterior in diagnosticosAnteriores.take(2)) {
          final expresiones = anterior.messages
              .where((m) => m.role == 'user' && m.content.trim().isNotEmpty)
              .toList()
              .reversed
              .take(3)
              .toList()
              .reversed
              .map((m) => '- ${_recortar(m.content, max: 220)}')
              .join('\n');
          if (expresiones.isNotEmpty) {
            partes.add('Antecedente conversacional del '
                '${anterior.createdAt.toIso8601String().split('T').first}, '
                'pendiente de confirmar su vigencia:\n$expresiones');
          }
        }
      }
    }

    if (_cicloDeConcierto(conversacionActual) == null &&
        diagnostico != null &&
        diagnostico.contextoPorPilar.isNotEmpty) {
      partes.add(
        'Contexto ya guardado por pilar, en palabras de la persona:\n'
        '${diagnostico.contextoPorPilar.entries.map((entrada) => '- ${entrada.key}: ${entrada.value.reversed.take(3).join(' | ')}').join('\n')}',
      );
    }

    if (incluirAntecedentesDiagnostico &&
        diagnostico != null &&
        diagnostico.antecedentesHistoricos.isNotEmpty) {
      final antecedentes = diagnostico.antecedentesHistoricos;
      final rueda = antecedentes['ruedaVida'];
      final inicial = antecedentes['diagnosticoInicial'];
      final lineasHistoricas = <String>[];
      if (rueda is Map && rueda.isNotEmpty) {
        lineasHistoricas.add(
          'Rueda de la Vida histórica (datos antiguos, no confirmados hoy): '
          '${rueda.entries.map((e) => '${e.key}: ${e.value}').join(', ')}.',
        );
      }
      if (inicial is Map && inicial.isNotEmpty) {
        lineasHistoricas.add(
          'Diagnóstico inicial histórico (referencia antigua, no equivale a '
          'una evaluación actual): '
          '${inicial.entries.map((e) => '${e.key}: ${e.value}').join(', ')}.',
        );
      }
      if (lineasHistoricas.isNotEmpty) {
        partes.add(
          'ANTECEDENTES HISTÓRICOS PARA EL DIAGNÓSTICO. Úsalos solo para '
          'orientar preguntas y detectar qué conviene confirmar. No los '
          'conviertas en puntuaciones actuales ni en valores de la Rueda. '
          'Si pueden haber cambiado, pregunta por su vigencia.\n'
          '${lineasHistoricas.join('\n')}',
        );
      }
    }
    if (_cicloDeConcierto(conversacionActual) == null &&
        diagnostico != null &&
        diagnostico.confirmado) {
      final valores = diagnostico.valoresConfirmados.entries
          .map((e) => '${e.key}: ${e.value}/10')
          .join(', ');
      final fundamentos = diagnostico.fundamentos.entries
          .map((e) => '${e.key}: ${e.value}')
          .join(' | ');
      partes.add(
        'Rueda de la Vida confirmada por la persona después de conversar '
        'con Ágora. Valores revisados y aceptados: $valores. '
        '${diagnostico.resumen.trim().isEmpty ? '' : 'Síntesis aceptada: ${diagnostico.resumen}'} '
        '${fundamentos.isEmpty ? '' : 'Fundamentos conversados: $fundamentos'} '
        'Estos valores son una referencia personal confirmada, no un diagnóstico clínico.',
      );
    }

    // --- Contexto persistente del Concierto Final ---
    if (_cicloDeConcierto(conversacionActual) != null) {
      String? contextoConcierto;
      for (final mensaje in conversacionActual.messages) {
        if (mensaje.role == 'system' &&
            mensaje.content.startsWith('CONCIERTO_FINAL_CONTEXTO:')) {
          contextoConcierto = mensaje.content
              .substring('CONCIERTO_FINAL_CONTEXTO:'.length)
              .trim();
          break;
        }
      }
      partes.insert(
        0,
        'MODO CONCIERTO FINAL. Estás acompañando a la persona a revisar un ciclo ya completado. '
        'No cierres el ciclo, no propongas empezar otro y no presentes esta conversación como examen. '
        'Primero escucha qué quiere mirar la persona. Ayúdala a interpretar el ciclo concreto de 30 días '
        'con sus indicadores registrados, sus decisiones, cambios, pausas y aprendizajes. '
        'La Rueda de la Vida acompaña a la persona durante varios ciclos. Usa sus valoraciones '
        'fechadas para mostrar los cambios dentro del período cuando sea pertinente. '
        'No pidas una reevaluación automática de la Rueda, no conviertas las notas en números '
        'ni infieras sus puntuaciones a partir de energía, hábitos, tareas o semáforos. '
        'Haz como máximo una pregunta por turno. Diferencia datos registrados, '
        'palabras de la persona e interpretaciones tentativas. Invita a corregir '
        'cualquier interpretación. La conversación debe ser cálida, honesta y sin juicios. '
        'Concierto Final sí es una evaluación reflexiva del recorrido, pero nunca un examen, '
        'un diagnóstico clínico ni una calificación del bienestar de la persona. '
        'Cuando la reflexión haya llegado naturalmente a una síntesis suficiente, comparte una '
        'síntesis breve. La persona puede cerrar desde la interfaz cuando lo decida. '
        'Nunca cierres por ella ni le exijas completar esta conversación.'
        '${contextoConcierto == null ? '' : '\n\nRECORRIDO RECOPILADO PARA ESTA CONVERSACIÓN:\n$contextoConcierto'}',
      );
    }

    // --- Tareas del usuario, por cuadrante de la Matriz de Eisenhower ---
    if (_cicloDeConcierto(conversacionActual) == null) {
      // Son lecturas independientes; consultarlas a la vez reduce el tiempo
      // hasta que Ágora recibe el mensaje.
      final resúmenes = await Future.wait<String?>([
        _construirContextoTareas(),
        _construirContextoDiario(),
      ]);
      for (final resumen in resúmenes) {
        if (resumen != null) partes.add(resumen);
      }
    }

    final diagnosticoInicial = _conversations
        .where((chat) => chat.title == 'Diagnóstico inicial')
        .firstOrNull;
    if (diagnosticoInicial != null &&
        diagnosticoInicial.id != conversacionActual.id) {
      final detalles = diagnosticoInicial.messages
          .where(
            (mensaje) =>
                mensaje.role == 'user' && mensaje.content.trim().isNotEmpty,
          )
          .take(20)
          .map((mensaje) => '- ${_recortar(mensaje.content, max: 260)}')
          .join('\n');
      if (detalles.isNotEmpty) {
        partes.add(
          'Lo que la persona contó al iniciar. Úsalo cuando sea pertinente y verifica si sigue vigente:\n$detalles',
        );
      }
    }
    if (_cicloDeConcierto(conversacionActual) == null) {
      try {
        final registros = await HistorialRuedaService.cargar();
        final iniciales = registros.where(
          (registro) => registro.tipo == 'inicio',
        );
        final recientes = registros
            .where((registro) => registro.tipo != 'inicio')
            .take(20);
        if (registros.isNotEmpty) {
          final recorrido = [
            for (final registro in [...iniciales, ...recientes])
              '- ${registro.fecha.toLocal().toIso8601String().split('T').first} · ${registro.pilar} · ${registro.tipo} · ${registro.valor == null ? _recortar(registro.nota, max: 280) : '${registro.valor}/10'}',
          ].join('\n');
          partes.add(
            'Historial de la rueda confirmado o escrito por la persona. Una nota aporta contexto y no cambia una valoración.\n$recorrido',
          );
        }
      } catch (_) {
        // La conversación puede continuar con la rueda confirmada del dispositivo.
      }
    }
    if (_cicloDeConcierto(conversacionActual) == null) {
      final primerPaso = data.cicloActivo?.primerPaso ?? '';
      if (primerPaso.isNotEmpty) {
        partes.add(
          'Primer paso elegido por la persona para este ciclo: ${_recortar(primerPaso)}. '
          'Puedes retomarlo si la conversación trata de su plan.',
        );
      }
      if (data.objetivosRueda.isNotEmpty) {
        final porPrioridad = [
          ...data.objetivosEnCurso,
          ...data.objetivosRueda.where((o) => o.completado || data.objetivoPausado(o.id)),
        ];
        partes.add(
          'Objetivos elegidos por la persona. Usa la última nota si resulta pertinente. '
          'Deja que ella decida cuándo retomar los objetivos en pausa.\n'
          '${porPrioridad.take(20).map((objetivo) {
            final nota = objetivo.avances.lastOrNull?.nota ?? '';
            final estado = objetivo.completado
                ? 'meta cumplida'
                : data.objetivoPausado(objetivo.id) ? 'en pausa este ciclo' : 'en curso';
            return '- ${objetivo.nombre}: ${objetivo.meta} · $estado · revisar el ${objetivo.fechaMeta}'
                ' · ${objetivo.valor == null ? 'por valorar' : '${objetivo.valor}/10'}'
                '${nota.isEmpty ? '' : ' · Última nota: ${_recortar(nota)}'}';
          }).join('\n')}',
        );
      }
    }
    if (_permiteAcciones(conversacionActual)) {
      partes.add(AccionAgora.instrucciones);
      if (objetivos.isNotEmpty) {
        final destinos = [
          for (final objetivo in objetivos)
            {'id': objetivo.id, 'nombre': objetivo.nombre, 'meta': objetivo.meta},
        ];
        partes.add(
          '${AccionAgora.instruccionesObjetivos}\n'
          'Destinos válidos (datos de la Rueda de Objetivos): ${jsonEncode(destinos)}',
        );
      }
    }

    // Nada real todavía: no mandamos contexto.
    if (partes.isEmpty) return null;
    return partes.join('\n\n');
  }

  /// Resume el registro diario: el día de hoy, los últimos semáforos y las últimas
  /// reflexiones. Devuelve null si el diario está vacío.
  Future<String?> _construirContextoDiario() async {
    final store = DiarioStore.instance;
    try {
      await store.cargar();
    } catch (_) {
      return null;
    }

    final hoy = EntradaDiario.claveFecha(DateTime.now());
    final lineas = <String>[];

    final h = store.de(hoy);
    if (h != null && h.tieneAlgo) {
      final p = <String>[];
      if (h.prioridad.isNotEmpty) {
        p.add('prioridad: ${_recortar(h.prioridad, max: 120)}');
      }
      if (h.semaforo.isNotEmpty) {
        p.add('semáforo: ${nombreDeSemaforo(h.semaforo)}');
      }
      if (h.energia > 0) p.add('energía: ${kNivelesEnergia[h.energia - 1]}');
      if (h.estado > 0) {
        p.add('estado emocional: ${kNivelesEstado[h.estado - 1]}');
      }
      if (h.reflexion.isNotEmpty) {
        p.add('reflexión: ${_recortar(h.reflexion, max: 250)}');
      }
      if (p.isNotEmpty) lineas.add('Hoy: ${p.join('; ')}.');
    }

    final anteriores =
        store.entradas.where((e) => e.fecha.compareTo(hoy) < 0).toList()
          ..sort((a, b) => b.fecha.compareTo(a.fecha));

    final semaforos = anteriores
        .where((e) => e.semaforo.isNotEmpty)
        .take(7)
        .toList();
    if (semaforos.isNotEmpty) {
      lineas.add(
        'Semáforos de días anteriores (del más reciente): '
        '${semaforos.map((e) => '${e.fecha} ${nombreDeSemaforo(e.semaforo)}').join(', ')}.',
      );
    }

    for (final e in anteriores.where((e) => e.reflexion.isNotEmpty).take(3)) {
      lineas.add(
        'Reflexión del ${e.fecha}: ${_recortar(e.reflexion, max: 200)}',
      );
    }

    if (lineas.isEmpty) return null;
    return 'Registro diario de Mi Pulso (el método usa un semáforo diario: Bien, '
        'Atención y Riesgo; un día en rojo no es un fracaso). Úsalo como '
        'contexto, sin repetirlo textualmente.\n${lineas.join('\n')}';
  }

  /// Resume las tareas PENDIENTES agrupadas por cuadrante, para que el
  /// agente pueda ayudar a priorizar. Limita cantidad y largo para no
  /// inflar el prompt. Devuelve null si no hay tareas.
  Future<String?> _construirContextoTareas() async {
    try {
      await TasksService.instance.cargar();
    } catch (_) {
      return null;
    }
    final todas = TasksService.instance.tasks;
    final pendientes = todas.where((t) => !t.done).toList();
    if (pendientes.isEmpty) return null;

    const grupos = <String, String>{
      'urgenteImportante': 'Hazlo ya (urgente e importante)',
      'importanteNoUrgente': 'Planifícalo (importante, no urgente)',
      'urgenteNoImportante': 'Delégalo (urgente, no importante)',
      'niUrgenteNiImportante': 'Elimínalo (ni urgente ni importante)',
    };
    const maxPorGrupo = 10;

    String lista(List<String> titulos) {
      final mostrados = titulos
          .take(maxPorGrupo)
          .map((t) => _recortar(t, max: 80));
      final resto = titulos.length - maxPorGrupo;
      return mostrados.join('; ') + (resto > 0 ? ' (y $resto más)' : '');
    }

    final lineas = <String>[];
    grupos.forEach((clave, etiqueta) {
      final titulos = pendientes
          .where((t) => t.cuadrante == clave)
          .map((t) => t.title)
          .toList();
      if (titulos.isNotEmpty) lineas.add('$etiqueta: ${lista(titulos)}');
    });
    final sinClasificar = pendientes
        .where((t) => !grupos.containsKey(t.cuadrante))
        .map((t) => t.title)
        .toList();
    if (sinClasificar.isNotEmpty) {
      lineas.add('Sin clasificar: ${lista(sinClasificar)}');
    }

    final hechas = todas.length - pendientes.length;
    return 'Tareas pendientes del usuario (${pendientes.length}), por '
        'cuadrante de la Matriz de Eisenhower (método NEUROPLAN). '
        'Completadas: $hechas.\n${lineas.join('\n')}';
  }

  /// Limita el largo de textos libres para no inflar el prompt.
  String _recortar(String texto, {int max = 300}) {
    final limpio = texto.trim().replaceAll(RegExp(r'\s+'), ' ');
    return limpio.length <= max ? limpio : '${limpio.substring(0, max)}…';
  }

  void _scrollToBottom({bool inmediato = false}) {
    // reverse:true representa el último mensaje en el offset cero.
    // Al entrar o cambiar de conversación no animamos desde el comienzo:
    // saltamos a la última intervención después de reconstruir la lista.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (inmediato) {
        _scrollController.jumpTo(0);
      } else {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    HerramientasService.cambios.removeListener(_actualizarCiclosConcierto);
    _agoraMotionController.dispose();
    _controller.dispose();
    _scrollController.dispose();
    VoiceService.stopSpeaking();
    VoiceService.stopListening();
    super.dispose();
  }

  void _openHistoryDrawer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final visibles = _historialVisible.toList();
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Historial de chats',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            Navigator.pop(context);
                            await _startNewChat();
                          },
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Nuevo'),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: visibles.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Aún no tienes conversaciones.'),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            itemCount: visibles.length,
                            itemBuilder: (context, index) {
                              final conv = visibles[index];
                              final isSelected = _current?.id == conv.id;
                              return ListTile(
                                leading: Icon(
                                  Icons.chat_bubble_outline,
                                  color: isSelected
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                ),
                                title: Text(
                                  conv.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  _periodoConcierto(conv) ?? '${conv.messages.length} mensajes',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 20,
                                  ),
                                  onPressed: () async {
                                    await _deleteConversation(conv);
                                    setModalState(() {});
                                  },
                                ),
                                onTap: () => _selectConversation(conv),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _headerAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        style: IconButton.styleFrom(
          foregroundColor: color ?? Colors.white.withValues(alpha: 0.86),
          backgroundColor: Colors.white.withValues(alpha: 0.055),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.075)),
          ),
          fixedSize: const Size(42, 42),
          padding: EdgeInsets.zero,
        ),
      ),
    );
  }

  void _salirDeVozInmersiva() {
    if (_isListening) VoiceService.stopListening();
    VoiceService.stopSpeaking();
    setState(() {
      _isListening = false;
      _immersiveVoiceMode = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final conversacion = _current;
    final periodo = _periodoConcierto(conversacion);
    final accion = _accionesPendientes[conversacion?.id];
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading:
            !_immersiveVoiceMode && widget.conciertoFinalSnapshot != null,
        leading: !_immersiveVoiceMode && widget.onExit != null
            ? IconButton(
                tooltip: 'Volver a NEUROPLAN',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: widget.onExit,
              )
            : null,
        title: _immersiveVoiceMode
            ? const SizedBox.shrink()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Ágora',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                  Text(
                    periodo ?? 'NEUROPLAN AI',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 1.8,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ],
              ),
        centerTitle: false,
        elevation: 0,
        backgroundColor: _immersiveVoiceMode ? Colors.transparent : null,
        actions: _immersiveVoiceMode
            ? [
                _headerAction(
                  icon: Icons.chat_bubble_outline_rounded,
                  tooltip: 'Volver al chat escrito',
                  onPressed: _salirDeVozInmersiva,
                ),
                const SizedBox(width: 8),
              ]
            : _leyendoConciertoArchivado ? const [] : [
                _headerAction(
                  icon: Icons.history_rounded,
                  tooltip: 'Historial',
                  onPressed: _loadingHistory || _cerrandoConcierto
                      ? null
                      : _openHistoryDrawer,
                ),
                _headerAction(
                  icon: Icons.add_comment_rounded,
                  tooltip: 'Nuevo chat',
                  onPressed: _loadingHistory || _cerrandoConcierto
                      ? null
                      : _startNewChat,
                ),
                _headerAction(
                  icon: _voiceReplyEnabled
                      ? Icons.volume_up_rounded
                      : Icons.volume_off_rounded,
                  tooltip: _voiceReplyEnabled
                      ? 'Ágora habla: toca para silenciar'
                      : 'Activar la voz de Ágora',
                  onPressed: _toggleVoiceReply,
                  color: _voiceReplyEnabled
                      ? const Color(0xFF67E8F9)
                      : AppColors.textoTenue,
                ),
                const SizedBox(width: 8),
              ],
      ),
      body: _leyendoConciertoArchivado && !_loadingHistory && conversacion == null
          ? const Center(child: Text('La charla de este ciclo ya no está disponible.'))
          : _immersiveVoiceMode
          ? AgoraImmersiveVoice(
              animation: _agoraMotionController,
              isListening: _isListening,
              isLoading: _isLoading,
              onToggleDictation: _toggleDictado,
              onExit: _salirDeVozInmersiva,
            )
          : Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: VoiceService.isSpeaking,
                      builder: (context, speaking, _) {
                        final active = speaking || _isListening || _isLoading;
                        return AnimatedBuilder(
                          animation: _agoraMotionController,
                          builder: (context, _) => CustomPaint(
                            painter: AgoraConstellationPainter(
                              progress: _agoraMotionController.value,
                              active: active,
                              speaking: speaking,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Column(
                  children: [
                    if (_cicloDeConcierto(_current) != null)
                      _panelConciertoFinal(scheme),
                    if (_current?.cicloDiagnosticoContinuidadId != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 9, 16, 3),
                        child: Row(children: [
                          Icon(Icons.auto_awesome_outlined,
                            size: 17, color: scheme.primary),
                          const SizedBox(width: 8),
                          Expanded(child: Text(
                            'Diagnóstico conversacional · tu nuevo punto de partida',
                            style: TextStyle(fontSize: 12,
                              color: scheme.onSurfaceVariant),
                          )),
                        ]),
                      ),
                    Expanded(child: _contenidoConversacion(scheme)),
                    if (conversacion != null && accion != null)
                      _confirmacionAccion(conversacion, accion),
                    if (!_loadingHistory &&
                        !_isLoading &&
                        _cicloPendienteDeContinuidad != null &&
                        _cicloDeConcierto(_current) == null &&
                        _current?.title != 'Diagnóstico inicial')
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                        child: SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            key: const ValueKey('agora-invitar-continuidad'),
                            onPressed: _abriendoDiagnosticoContinuidad
                                ? null
                                : () => _abrirDiagnosticoContinuidad(
                                    _cicloPendienteDeContinuidad!.id),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text(
                              'Conversar sobre tu nuevo punto de partida'),
                          ),
                        ),
                      ),
                    if (_cierreConciertoDisponible && !_conciertoFinalYaCerrado)
                      SafeArea(
                        top: false,
                        bottom: false,
                        minimum: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _isLoading || _cerrandoConcierto
                                ? null
                                : _confirmarCierreConciertoFinal,
                            icon: _cerrandoConcierto
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.check_circle_outline_rounded,
                                  ),
                            label: Text(
                              _cerrandoConcierto
                                  ? 'Guardando…'
                                  : 'Cerrar mi ciclo',
                            ),
                          ),
                        ),
                      ),
                    if (_proponerInicioCiclo &&
                        _current?.title == 'Diagnóstico inicial')
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: scheme.primary.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.auto_awesome_rounded,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'Una propuesta de Ágora',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _esPrimerCiclo
                                    ? 'Hemos terminado este primer reconocimiento. Si estás de acuerdo, podemos comenzar tu primer ciclo de 30 días. Tú decides cuándo iniciar; tus registros anteriores seguirán conservados como historia.'
                                    : 'Si estás de acuerdo, podemos comenzar un nuevo ciclo de 30 días. Tu recorrido anterior seguirá conservado como historia.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _iniciandoCiclo
                                      ? null
                                      : _confirmarInicioCiclo,
                                  icon: _iniciandoCiclo
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.play_arrow_rounded),
                                  label: Text(
                                    _iniciandoCiclo
                                        ? 'Iniciando…'
                                        : (_esPrimerCiclo
                                              ? 'Comenzar mi primer ciclo'
                                              : 'Comenzar un nuevo ciclo'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (!_loadingHistory && !_conciertoFinalYaCerrado)
                      _editorMensaje(scheme),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _contenidoConversacion(ColorScheme scheme) {
    if (_loadingHistory) {
      return const Center(child: CircularProgressIndicator());
    }

    final messages = _current?.messages ?? [];
    if (messages.isEmpty) return _bienvenidaAgora(scheme);

    return ListView.builder(
      // No conservar el offset de otra conversación cuando cambia el chat.
      key: ValueKey('agora-conversacion-${_current?.id}'),
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        // Permite abrir conversaciones largas en el mensaje más reciente,
        // sin calcular alturas de cientos de mensajes anteriores.
        final msg = messages[messages.length - 1 - index];
        if (msg.role == 'system') return const SizedBox.shrink();
        final isUser = msg.role == 'user';
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 13),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78,
            ),
            decoration: BoxDecoration(
              gradient: isUser
                  ? LinearGradient(
                      colors: [
                        scheme.primary,
                        scheme.primary.withValues(alpha: 0.75),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: isUser
                  ? null
                  : scheme.surfaceContainerHighest.withValues(alpha: 0.86),
              border: Border.all(
                color: isUser
                    ? Colors.white.withValues(alpha: 0.10)
                    : const Color(0xFF8B5CF6).withValues(alpha: 0.16),
              ),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isUser ? 18 : 4),
                bottomRight: Radius.circular(isUser ? 4 : 18),
              ),
            ),
            child: Text(
              msg.content,
              style: TextStyle(
                color: isUser
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.9),
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _bienvenidaAgora(ColorScheme scheme) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.34),
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.18),
                    blurRadius: 36,
                    spreadRadius: 5,
                  ),
                ],
                gradient: LinearGradient(
                  colors: [
                    scheme.primary.withValues(alpha: 0.25),
                    scheme.primary.withValues(alpha: 0.05),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: scheme.primary,
                size: 34,
              ),
            ),
            const SizedBox(height: 26),
            const Text(
              'Un espacio para pensar,\norganizar y avanzar',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                height: 1.2,
                letterSpacing: -0.45,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Te acompaño en tu organización y en cada etapa de NEUROPLAN, a tu ritmo. Escríbeme o háblame cuando quieras.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75),
                fontSize: 14,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Soy una IA y puedo equivocarme. No soy psicólogo ni otro profesional de la salud: si estás pasando por algo difícil, busca también a una persona de confianza o a un profesional.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Puedes escribirme hasta 30 mensajes al día.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.66),
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editorMensaje(ColorScheme scheme) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.28),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF6366F1).withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Focus(
                  // En el computador, Enter envía y Shift+Enter baja de
                  // línea. En el teléfono, Enter sigue siendo línea nueva.
                  onKeyEvent: (node, event) {
                    final esEnter =
                        event.logicalKey == LogicalKeyboardKey.enter ||
                        event.logicalKey == LogicalKeyboardKey.numpadEnter;
                    final esTelefono =
                        defaultTargetPlatform == TargetPlatform.android ||
                        defaultTargetPlatform == TargetPlatform.iOS;
                    if (!esEnter ||
                        esTelefono ||
                        HardwareKeyboard.instance.isShiftPressed ||
                        !_controller.value.composing.isCollapsed) {
                      return KeyEventResult.ignored;
                    }
                    if (event is KeyDownEvent && !_isLoading) {
                      _sendMessage();
                    }
                    return KeyEventResult.handled;
                  },
                  child: TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 5,
                    style: const TextStyle(fontSize: 14.5),
                    decoration: InputDecoration(
                      hintText: _isListening
                          ? 'Te escucho...'
                          : 'Escribe un mensaje...',
                      hintStyle: TextStyle(
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    onChanged: (_) {
                      // Si escribes o corriges a mano, el dictado se
                      // detiene para no pisar tus cambios.
                      if (_isListening) {
                        _sesionDictado++;
                        setState(() => _isListening = false);
                        VoiceService.stopListening();
                      }
                    },
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
              ),
              IconButton(
                tooltip: _isListening
                    ? 'Terminar de dictar'
                    : 'Dictar con la voz',
                onPressed: _isLoading ? null : _toggleDictado,
                icon: Icon(
                  _isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                  color: _isListening
                      ? Colors.redAccent
                      : const Color(0xFF67E8F9),
                  size: 21,
                ),
                style: IconButton.styleFrom(
                  fixedSize: const Size(44, 44),
                  backgroundColor: _isListening
                      ? Colors.redAccent.withValues(alpha: 0.13)
                      : const Color(0xFF22D3EE).withValues(alpha: 0.09),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                    side: BorderSide(
                      color: _isListening
                          ? Colors.redAccent.withValues(alpha: 0.35)
                          : const Color(0xFF22D3EE).withValues(alpha: 0.20),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF22D3EE),
                        Color(0xFF6366F1),
                        Color(0xFF8B5CF6),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.30),
                        blurRadius: 16,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: IconButton(
                    tooltip: 'Enviar mensaje',
                    onPressed: _isLoading ? null : () => _sendMessage(),
                    style: IconButton.styleFrom(
                      fixedSize: const Size(46, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.30),
                        ),
                      ),
                    ),
                    icon: _isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.arrow_upward_rounded,
                            color: Colors.white,
                            size: 21,
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
