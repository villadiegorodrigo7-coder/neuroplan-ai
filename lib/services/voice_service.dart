import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Voz de Ágora: hablar (texto a voz) y dictar (voz a texto).
///
/// Las dos cosas usan lo que ya trae el navegador o el teléfono. La calidad de
/// la voz depende de las voces instaladas en cada dispositivo.
class VoiceService {
  static final stt.SpeechToText _speech = stt.SpeechToText();
  static final FlutterTts _tts = FlutterTts();

  // ------------------------------------------------------------------
  // HABLAR
  // ------------------------------------------------------------------

  static bool _ttsReady = false;

  /// Estado observable para que la interfaz acompañe el habla real de Ágora.
  static final ValueNotifier<bool> isSpeaking = ValueNotifier<bool>(false);
  static bool _handlersConfigured = false;

  static void _configureSpeechHandlers() {
    if (_handlersConfigured) return;
    _handlersConfigured = true;
    _tts.setStartHandler(() => isSpeaking.value = true);
    _tts.setCompletionHandler(() => isSpeaking.value = false);
    _tts.setCancelHandler(() => isSpeaking.value = false);
    _tts.setErrorHandler((_) => isSpeaking.value = false);
  }
  static int _intentosVoz = 0;

  /// Velocidad elegida: 1,05 veces la normal. En la web la normal es 1.0; en
  /// Android y iPhone la normal es 0.5, de modo que 1,05 equivale a 0.525.
  static double get _velocidad => kIsWeb ? 1.05 : 0.525;

  /// Tono elegido (1.0 es el normal).
  static const double _tono = 1.0;

  /// Voz elegida por Rodrigo con el probador de voces. Si el dispositivo no la
  /// tiene (por ejemplo, fuera de Chrome), se usa la mejor voz disponible.
  static const List<String> _vocesPreferidas = [
    'google español de estados unidos',
  ];

  /// Acentos de español, del que más queremos al que menos. El de España va al
  /// final a propósito: la persona que usa la app es latinoamericana.
  static const List<String> _acentos = [
    'es-US', 'es-CO', 'es-MX', 'es-419', 'es-AR', 'es-CL', 'es-PE', 'es-VE',
  ];

  /// Pistas en el nombre de una voz que suelen indicar mejor calidad.
  static const List<String> _pistasCalidad = [
    'natural', 'neural', 'online', 'premium', 'enhanced', 'wavenet', 'google',
  ];

  static String _normalizar(String s) => s.replaceAll('_', '-').toLowerCase();

  /// Busca en el dispositivo la voz en español que más probablemente suene
  /// cálida. Devuelve null si todavía no hay voces cargadas.
  static Future<Map<String, String>?> _elegirMejorVoz() async {
    final crudas = await _tts.getVoices;
    if (crudas is! List) return null;

    // 1) La voz elegida por nombre, si está en este dispositivo.
    for (final pref in _vocesPreferidas) {
      for (final v in crudas) {
        if (v is! Map) continue;
        final nombre = (v['name'] ?? '').toString();
        final locale = (v['locale'] ?? '').toString();
        if (nombre.isNotEmpty &&
            locale.isNotEmpty &&
            nombre.toLowerCase().contains(pref)) {
          return {'name': nombre, 'locale': locale};
        }
      }
    }

    // 2) Si no, la que mejor puntúe entre las voces en español.
    Map<String, String>? mejor;
    var mejorPuntaje = -1;

    for (final v in crudas) {
      if (v is! Map) continue;
      final nombre = (v['name'] ?? '').toString();
      final locale = (v['locale'] ?? '').toString();
      final loc = _normalizar(locale);
      if (nombre.isEmpty || !loc.startsWith('es')) continue;

      var puntaje = 10; // cualquier español
      final posicion = _acentos.indexWhere((a) => a.toLowerCase() == loc);
      if (posicion >= 0) puntaje += (_acentos.length - posicion) * 10;
      final n = nombre.toLowerCase();
      for (final pista in _pistasCalidad) {
        if (n.contains(pista)) {
          puntaje += 25;
          break;
        }
      }

      if (puntaje > mejorPuntaje) {
        mejorPuntaje = puntaje;
        mejor = {'name': nombre, 'locale': locale};
      }
    }
    return mejor;
  }

  static Future<void> _ensureTts() async {
    _configureSpeechHandlers();
    if (_ttsReady) return;
    try {
      await _tts.setSpeechRate(_velocidad);
      await _tts.setPitch(_tono);
      await _tts.setVolume(1.0);

      final voz = await _elegirMejorVoz();
      if (voz != null) {
        await _tts.setVoice(voz);
        await _tts.setLanguage(voz['locale']!);
        _ttsReady = true;
      } else {
        // En la web las voces pueden tardar en cargar: se reintenta en el
        // próximo mensaje y, tras tres intentos, se sigue con español genérico.
        await _tts.setLanguage('es-US');
        _intentosVoz++;
        if (_intentosVoz >= 3) _ttsReady = true;
      }
    } catch (e) {
      debugPrint('Voz: no se pudo preparar la síntesis: $e');
      _intentosVoz++;
      if (_intentosVoz >= 3) _ttsReady = true;
    }
  }

  static Future<void> speak(String text) async {
    final limpio = text.trim();
    if (limpio.isEmpty) return;
    await _ensureTts();
    await _tts.stop();
    await _tts.speak(limpio);
  }

  static Future<void> stopSpeaking() async {
    isSpeaking.value = false;
    await _tts.stop();
  }

  // ------------------------------------------------------------------
  // DICTAR
  // ------------------------------------------------------------------

  static bool _speechReady = false;
  static String? _idiomaDictado;
  static bool _idiomaDictadoCargado = false;
  static bool _escuchaSolicitada = false;
  static bool _deteniendoManualmente = false;
  static bool _reanudando = false;
  static bool _reanudacionPendiente = false;
  static bool _segmentoActivo = false;
  static int _sesionVoz = 0;
  static int _intentosReanudacion = 0;
  static bool _resultadoFinalEntregado = false;
  static String _ultimoParcialSegmento = '';
  static int _numeroSegmento = 0;
  static void Function()? _alTerminar;
  static void Function(String mensaje)? _alFallar;
  static void Function(String texto, bool finalResult)? _alResultado;

  /// Android a veces cierra un tramo sin mandar el resultado final. Antes de
  /// reabrir el micrófono, conservamos su último texto parcial para que el
  /// tramo siguiente no lo reemplace. Si llega el resultado final, prevalece
  /// sobre este borrador.
  static void _conservarUltimoTramo() {
    if (!_resultadoFinalEntregado && _ultimoParcialSegmento.isNotEmpty) {
      _resultadoFinalEntregado = true;
      _alResultado?.call(_ultimoParcialSegmento, true);
    }
    _ultimoParcialSegmento = '';
  }

  /// Se ejecuta una sola vez cuando la persona detiene el dictado o el
  /// dispositivo ya no puede continuar. Las pausas normales no lo disparan.
  static void _terminar() {
    _conservarUltimoTramo();
    _escuchaSolicitada = false;
    _segmentoActivo = false;
    _sesionVoz++;
    _alResultado = null;
    _alFallar = null;
    final callback = _alTerminar;
    _alTerminar = null;
    callback?.call();
  }

  static bool _errorRecuperable(String codigo) {
    final normalizado = codigo.toLowerCase();
    return normalizado.contains('no_match') ||
        normalizado.contains('speech_timeout') ||
        normalizado.contains('error_speech_timeout') ||
        normalizado.contains('no_speech');
  }

  static Future<bool> initSpeech() async {
    if (_speechReady) return true;
    try {
      _speechReady = await _speech.initialize(
        onError: (error) {
          debugPrint('Error de voz: $error');
          if (!_escuchaSolicitada) return;
          if (_errorRecuperable(error.errorMsg)) {
            _reanudarEscucha();
          } else {
            _alFallar?.call(error.errorMsg);
            _terminar();
          }
        },
        onStatus: (status) {
          debugPrint('Estado de voz: $status');
          if (!_escuchaSolicitada) return;
          if (status == 'listening') _segmentoActivo = true;
          if (_segmentoActivo &&
              (status == 'done' || status == 'notListening')) {
            _segmentoActivo = false;
            _reanudarEscucha();
          }
        },
      );
    } catch (error) {
      debugPrint('No se pudo inicializar reconocimiento de voz: $error');
      _speechReady = false;
    }
    return _speechReady;
  }

  static bool get isListening => _escuchaSolicitada;

  /// Escoge español de Colombia cuando el teléfono lo tenga disponible.
  static Future<String?> _elegirIdiomaDictado() async {
    if (_idiomaDictadoCargado) return _idiomaDictado;
    try {
      final idiomas = await _speech.locales();
      for (final pref in ['es_CO', 'es_MX', 'es_US', 'es_419']) {
        for (final idioma in idiomas) {
          if (_normalizar(idioma.localeId) == _normalizar(pref)) {
            _idiomaDictadoCargado = true;
            return _idiomaDictado = idioma.localeId;
          }
        }
      }
      for (final idioma in idiomas) {
        if (_normalizar(idioma.localeId).startsWith('es')) {
          _idiomaDictadoCargado = true;
          return _idiomaDictado = idioma.localeId;
        }
      }
    } catch (error) {
      debugPrint('Voz: no se pudieron leer los idiomas: $error');
    }
    _idiomaDictadoCargado = true;
    return null;
  }

  static Future<void> _escucharSegmento(int sesion) async {
    if (!_escuchaSolicitada || sesion != _sesionVoz) return;
    _resultadoFinalEntregado = false;
    _ultimoParcialSegmento = '';
    final segmento = ++_numeroSegmento;
    final idioma = await _elegirIdiomaDictado();
    if (!_escuchaSolicitada || sesion != _sesionVoz) return;

    // Marcarlo activo antes de escuchar evita perder un "done" muy rápido
    // que en ciertos Android llega incluso antes de finalizar listen().
    _segmentoActivo = true;
    try {
      await _speech.listen(
        localeId: idioma,
        onResult: (resultado) {
          if ((!_escuchaSolicitada && !_deteniendoManualmente) ||
              sesion != _sesionVoz || segmento != _numeroSegmento) return;
          final texto = resultado.recognizedWords.trim();
          if (texto.isEmpty) return;
          if (resultado.finalResult) {
            // Algunos reconocedores notifican el resultado final dos veces.
            if (_resultadoFinalEntregado) return;
            _resultadoFinalEntregado = true;
            _ultimoParcialSegmento = '';
            _alResultado?.call(texto, true);
          } else if (!_resultadoFinalEntregado) {
            _ultimoParcialSegmento = texto;
            _alResultado?.call(texto, false);
          }
        },
        listenFor: const Duration(minutes: 5),
        // Android puede imponer su propio límite al silencio aun siendo mayor.
        pauseFor: const Duration(seconds: 30),
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          autoPunctuation: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );
    } catch (_) {
      _segmentoActivo = false;
      rethrow;
    }
  }

  static void _reanudarEscucha() {
    if (!_escuchaSolicitada) return;
    if (_reanudando) {
      // Android puede emitir "done" mientras ya se está creando un segmento.
      // Nunca perdemos esa petición; dejamos un único reinicio pendiente.
      _reanudacionPendiente = true;
      return;
    }
    _reanudando = true;
    final sesion = _sesionVoz;
    Future<void>(() async {
      try {
        // El motor nativo necesita liberar el micrófono antes de reabrirlo.
        // El usuario no tiene que pulsar de nuevo tras cada silencio.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (!_escuchaSolicitada || sesion != _sesionVoz) return;
        _conservarUltimoTramo();
        await _escucharSegmento(sesion);
        _intentosReanudacion = 0;
      } catch (error) {
        debugPrint('Voz: no se pudo reanudar el dictado: $error');
        if (!_escuchaSolicitada || sesion != _sesionVoz) return;
        _intentosReanudacion++;
        if (_intentosReanudacion >= 3) {
          _alFallar?.call('No pude reactivar el micrófono.');
          _terminar();
        } else {
          _reanudacionPendiente = true;
        }
      } finally {
        _reanudando = false;
      }
      // Si "done" llegó durante listen(), reintentar al finalizar, sin
      // dejar dos sesiones simultáneas ni perder la última frase.
      if (_escuchaSolicitada &&
          sesion == _sesionVoz &&
          _reanudacionPendiente) {
        _reanudacionPendiente = false;
        _reanudarEscucha();
      }
    });
  }

  /// Inicia un dictado que soporta pausas y guarda cada tramo reconocido.
  /// Android puede detener una sesión: se reabre si la persona sigue dictando.
  static Future<bool> startListening({
    required void Function(String text, bool finalResult) onResult,
    required void Function() onDone,
    void Function(String mensaje)? onError,
  }) async {
    if (_escuchaSolicitada) return true;
    final sesion = ++_sesionVoz;
    _escuchaSolicitada = true;
    _alTerminar = onDone;
    _alFallar = onError;
    _alResultado = onResult;
    _intentosReanudacion = 0;
    _reanudacionPendiente = false;
    _ultimoParcialSegmento = '';
    final disponible = await initSpeech();
    if (!disponible) {
      onError?.call('no_disponible');
      _terminar();
      return false;
    }
    try {
      await _escucharSegmento(sesion);
      return _escuchaSolicitada && sesion == _sesionVoz;
    } catch (error) {
      debugPrint('No se pudo activar el micrófono: $error');
      onError?.call('no_disponible');
      _terminar();
      return false;
    }
  }

  static Future<void> stopListening() async {
    if (!_escuchaSolicitada) return;
    _escuchaSolicitada = false;
    _deteniendoManualmente = true;
    // Dar oportunidad al motor de completar la última frase al detener.
    try {
      await _speech.stop();
      _conservarUltimoTramo();
    } finally {
      _deteniendoManualmente = false;
      _terminar();
    }
  }

}
