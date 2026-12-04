import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/agenda_event.dart';
import '../models/chat_conversation.dart';
import '../models/entrada_diario.dart';
import '../models/objetivo_rueda.dart';
import '../models/productividad_data.dart';
import '../models/recorrido_rueda.dart';
import '../models/task.dart';
import 'agenda_store.dart';
import 'chat_history_service.dart';
import 'diario_store.dart';
import 'herramientas_service.dart';
import 'historial_rueda_service.dart';
import 'tasks_service.dart';

/// Fotografía de solo lectura de un ciclo ya completado.
/// No cierra el ciclo, no modifica registros y no genera interpretaciones.
class ConciertoFinalSnapshot {
  final CicloNeuroplan ciclo;
  final List<RecorridoPilar> recorridoRueda;
  final List<ObjetivoRueda> objetivosDelPeriodo;
  final Map<String, int> puntosDePartidaObjetivos;
  /// Vista de seguimiento: no habilita reflexión ni cierre definitivo.
  final bool esVistaPrevia;
  final String fechaHasta;
  /// Únicamente dimensiones confirmadas; no incorpora propuestas de Ágora.
  final Map<String, int> valoresRuedaInicial;
  /// Últimas valoraciones disponibles hasta [fechaHasta].
  final Map<String, int> valoresRuedaActual;
  /// Los archivos anteriores conservan su comparación con el diagnóstico.
  final bool comparacionDelCiclo;
  /// Verdadero solo si todas las dimensiones se reconstruyeron del historial.
  final bool ruedaInicialHistorica;
  final List<EntradaDiario> diarios;
  final List<Task> tareas;
  final List<AgendaOcurrenciaSnapshot> agenda;
  final List<HabitoRegistroSnapshot> habitos;
  final List<EvaluacionBloque> evaluaciones;
  final List<ChatConversation> conversaciones;
  final List<Map<String, dynamic>> historialActividades;
  final bool historialActividadesDisponible;
  final bool historialActividadesConsultado;
  final bool conversacionesConFechaIndividual;

  ConciertoFinalSnapshot({
    required this.ciclo,
    this.esVistaPrevia = false,
    this.fechaHasta = '',
    Map<String, int> valoresRuedaInicial = const {},
    Map<String, int> valoresRuedaActual = const {},
    this.comparacionDelCiclo = false,
    this.ruedaInicialHistorica = false,
    List<RecorridoPilar> recorridoRueda = const [],
    List<ObjetivoRueda> objetivosDelPeriodo = const [],
    Map<String, int> puntosDePartidaObjetivos = const {},
    required List<EntradaDiario> diarios,
    required List<Task> tareas,
    required List<AgendaOcurrenciaSnapshot> agenda,
    required List<HabitoRegistroSnapshot> habitos,
    required List<EvaluacionBloque> evaluaciones,
    required List<ChatConversation> conversaciones,
    required List<Map<String, dynamic>> historialActividades,
    required this.historialActividadesDisponible,
    required this.historialActividadesConsultado,
    this.conversacionesConFechaIndividual = false,
  })  : valoresRuedaInicial = Map.unmodifiable(valoresRuedaInicial),
        valoresRuedaActual = Map.unmodifiable(valoresRuedaActual),
        recorridoRueda = List.unmodifiable(recorridoRueda),
        objetivosDelPeriodo = List.unmodifiable(objetivosDelPeriodo),
        puntosDePartidaObjetivos = Map.unmodifiable(puntosDePartidaObjetivos),
        diarios = List.unmodifiable(diarios),
        tareas = List.unmodifiable(tareas),
        agenda = List.unmodifiable(agenda),
        habitos = List.unmodifiable(habitos),
        evaluaciones = List.unmodifiable(evaluaciones),
        conversaciones = List.unmodifiable(conversaciones),
        historialActividades = List.unmodifiable(historialActividades);

  /// Guarda los datos de la vista visual, sin duplicar mensajes de chat.
  Map<String, dynamic> _archivar() => {
    'fechaHasta': fechaHasta,
    'objetivosDelPeriodo': objetivosDelPeriodo.map((e) => e.toJson()).toList(),
    'puntosDePartidaObjetivos': puntosDePartidaObjetivos,
    'valoresRuedaInicial': valoresRuedaInicial,
    'valoresRuedaActual': valoresRuedaActual,
    'comparacionDelCiclo': comparacionDelCiclo,
    'ruedaInicialHistorica': ruedaInicialHistorica,
    if (recorridoRueda.isNotEmpty)
      'recorridoRueda': recorridoRueda.map((pilar) => pilar.toJson()).toList(),
    'diarios': diarios.map((e) => {
      'fecha': e.fecha, 'semaforo': e.semaforo,
      'energia': e.energia, 'estado': e.estado,
    }).toList(),
    'tareas': tareas.map((e) => e.toJson()).toList(),
    'agenda': agenda.map((e) => {
      'eventoId': e.eventoId, 'titulo': e.titulo, 'fecha': e.fecha,
      'marcada': e.marcada, 'cumplida': e.cumplida,
    }).toList(),
    'habitos': habitos.map((e) => {
      'habitoId': e.habitoId, 'nombre': e.nombre, 'tipo': e.tipo,
      'fecha': e.fecha, 'realizado': e.realizado,
    }).toList(),
  };

  factory ConciertoFinalSnapshot._desdeArchivo(
    CicloNeuroplan ciclo, Map<String, dynamic> json,
  ) {
    List<Map<String, dynamic>> lista(String clave) =>
        (json[clave] as List? ?? const []).cast<Map<String, dynamic>>();

    return ConciertoFinalSnapshot(
      ciclo: ciclo,
      fechaHasta: json['fechaHasta'] as String,
      objetivosDelPeriodo: lista('objetivosDelPeriodo').map(ObjetivoRueda.fromJson).toList(),
      puntosDePartidaObjetivos: Map<String, int>.from(
        json['puntosDePartidaObjetivos'] as Map? ?? const {},
      ),
      valoresRuedaInicial: Map<String, int>.from(json['valoresRuedaInicial'] as Map),
      valoresRuedaActual: Map<String, int>.from(json['valoresRuedaActual'] as Map),
      comparacionDelCiclo: json['comparacionDelCiclo'] == true,
      ruedaInicialHistorica: json['ruedaInicialHistorica'] == true,
      recorridoRueda: lista('recorridoRueda').map(RecorridoPilar.fromJson).toList(),
      diarios: lista('diarios').map(EntradaDiario.fromJson).toList(),
      tareas: lista('tareas').map(Task.fromJson).toList(),
      agenda: lista('agenda').map((e) => AgendaOcurrenciaSnapshot(
        eventoId: e['eventoId'] as String, titulo: e['titulo'] as String,
        fecha: e['fecha'] as String, marcada: e['marcada'] as bool,
        cumplida: e['cumplida'] as bool,
      )).toList(),
      habitos: lista('habitos').map((e) => HabitoRegistroSnapshot(
        habitoId: e['habitoId'] as String, nombre: e['nombre'] as String,
        tipo: e['tipo'] as String, fecha: e['fecha'] as String,
        realizado: e['realizado'] as bool,
      )).toList(),
      evaluaciones: const [],
      conversaciones: const [],
      historialActividades: const [],
      historialActividadesDisponible: false,
      historialActividadesConsultado: false,
    );
  }

  /// Solo los tres indicadores actualmente disponibles en Mi Pulso.
  int get diasConPulso => diarios.where((e) =>
      e.semaforo.trim().isNotEmpty || e.energia > 0 || e.estado > 0).length;
  // Compatibilidad con consumidores previos; no representa una pantalla Diario.
  int get diasConDiario => diasConPulso;
  int get diasConEnergia => diarios.where((e) => e.energia > 0).length;
  int get diasConEstado => diarios.where((e) => e.estado > 0).length;
  int get tareasCompletadas => tareas.where((t) => t.done).length;
  int get tareasPendientesRegistradas => tareas.where((t) => !t.done).length;
  int get compromisosCumplidos => agenda.where((e) => e.cumplida).length;
  int get compromisosMarcadosNoCumplidos =>
      agenda.where((e) => e.marcada && !e.cumplida).length;
  int get compromisosSinMarca => agenda.where((e) => !e.marcada).length;
  int get registrosHabitos => habitos.length;

  /// Síntesis estructurada y prudente que Ágora recibe como contexto.
  /// Los registros originales permanecen intactos; esto no es una evaluación.
  String get contextoParaAgora {
    final salida = StringBuffer()
      ..writeln('CONCIERTO FINAL · RECORRIDO DEL CICLO')
      ..writeln('Período: ${ciclo.fechaInicio} a ${ciclo.fechaFin ?? 'sin fecha final'}.')
      ..writeln('Duración prevista: ${ciclo.duracionDias} días.')
      ..writeln('Estos datos son registros disponibles, no una medida del valor ni del esfuerzo de la persona.')
      ..writeln('Días con indicadores de Mi Pulso: $diasConPulso. Registros de energía: $diasConEnergia. Registros de estado emocional: $diasConEstado.')
      ..writeln('Tareas completadas: $tareasCompletadas. Tareas pendientes registradas: $tareasPendientesRegistradas.')
      ..writeln('Ocurrencias de agenda cumplidas: $compromisosCumplidos. Marcadas como no cumplidas: $compromisosMarcadosNoCumplidos. Sin marca: $compromisosSinMarca.')
      ..writeln('Registros de hábitos: $registrosHabitos. Evaluaciones de bloques: ${evaluaciones.length}.')
      ..writeln('Historial de actividad: ${!historialActividadesConsultado ? 'no consultado' : (historialActividadesDisponible ? 'disponible' : 'no disponible')}.');
    if (valoresRuedaInicial.isNotEmpty || valoresRuedaActual.isNotEmpty) {
      salida.writeln('RUEDA DE LA VIDA · VALORACIONES CONFIRMADAS');
      salida.writeln(comparacionDelCiclo
          ? 'Compara el punto de partida disponible al comenzar, o la primera '
            'valoración del período, con el último valor disponible hasta $fechaHasta.'
          : 'La referencia inicial corresponde al diagnóstico registrado.');
      if (!ruedaInicialHistorica) {
        salida.writeln('Algunos puntos de partida faltan; describe solo los cambios confirmados.');
      }
      for (final pilar in pilaresRuedaVida) {
        final inicial = valoresRuedaInicial[pilar];
        final actual = valoresRuedaActual[pilar];
        if (inicial == null && actual == null) continue;
        salida.writeln('- $pilar: partida ${inicial == null ? 'sin dato' : '$inicial/10'}, '
            'última valoración ${actual == null ? 'sin dato' : '$actual/10'}.');
      }
      salida.writeln('Que no exista una valoración nueva dentro del ciclo NO significa que falte la valoración actual ni que el bienestar haya empeorado. La Rueda pertenece a la vida de la persona, no a los 30 días.');
    }
    if (recorridoRueda.isNotEmpty) {
      salida.writeln('RUEDA DE LA VIDA · REGISTROS DEL PERÍODO');
      for (final pilar in recorridoRueda) {
        final partida = pilar.inicio?.valor;
        final ultima = pilar.ultimo?.valor;
        if (partida != null && ultima != null) {
          salida.writeln('- ${pilar.pilar}: partida $partida, última dentro del período $ultima.');
        }
        for (final nota in pilar.notas.reversed.take(3)) {
          salida.writeln('NOTA EN ${pilar.pilar}: ${EntradaDiario.claveFecha(nota.fecha.toLocal())}: ${nota.nota}');
        }
      }
      salida.writeln('No conviertas las notas en puntuaciones ni asumas que un aumento en estrés representa una mejoría.');
    }
    if (objetivosDelPeriodo.isNotEmpty) {
      salida.writeln('RUEDA DE OBJETIVOS · AVANCES REGISTRADOS DURANTE EL CICLO');
      salida.writeln('Usa las puntuaciones como registros de la persona. '
          'Describe el avance sin asumir que un 10 confirma el logro de la meta.');
      for (final objetivo in objetivosDelPeriodo.take(20)) {
        salida.writeln('- ${objetivo.nombre} · Meta: ${objetivo.meta}');
        final puntoDePartida = puntosDePartidaObjetivos[objetivo.id];
        if (puntoDePartida != null) {
          salida.writeln('  Valor registrado antes del ciclo: $puntoDePartida/10.');
        }
        if (objetivo.avances.isEmpty && !objetivo.completado) {
          salida.writeln('  Objetivo en curso durante el período, sin registro nuevo.');
        }
        if (objetivo.completado) salida.writeln('  Meta cumplida según confirmación de la persona.');
        for (final avance in objetivo.avances.reversed.take(5)) {
          final fecha = EntradaDiario.claveFecha(avance.fecha.toLocal());
          salida.writeln('  $fecha · ${avance.valor}/10 · ${avance.nota}');
        }
      }
    }
    if (diarios.isNotEmpty) {
      salida.writeln('INDICADORES DE MI PULSO:');
      for (final e in diarios.where((e) =>
          e.semaforo.trim().isNotEmpty || e.energia > 0 || e.estado > 0).take(30)) {
        final partes = <String>[];
        if (e.semaforo.trim().isNotEmpty) partes.add('semáforo: ${e.semaforo}');
        if (e.energia > 0) partes.add('energía: ${e.energia}');
        if (e.estado > 0) partes.add('estado: ${e.estado}');
        if (partes.isNotEmpty) salida.writeln('- ${e.fecha}: ${partes.join('; ')}');
      }
    }
    if (tareas.isNotEmpty) {
      salida.writeln('TAREAS REGISTRADAS:');
      for (final t in tareas.take(40)) {
        salida.writeln('- ${t.fecha}: ${t.done ? 'completada' : 'pendiente registrada'} · ${t.title}');
      }
    }
    if (agenda.isNotEmpty) {
      salida.writeln('AGENDA:');
      for (final a in agenda.take(40)) {
        final estado = !a.marcada ? 'sin marca' : (a.cumplida ? 'cumplida' : 'marcada como no cumplida');
        salida.writeln('- ${a.fecha}: ${a.titulo} · $estado');
      }
    }
    if (habitos.isNotEmpty) {
      salida.writeln('HÁBITOS:');
      for (final h in habitos.take(40)) {
        salida.writeln('- ${h.fecha}: ${h.nombre} (${h.tipo}) · ${h.realizado ? 'registro realizado' : 'registro no realizado'}');
      }
    }
    if (evaluaciones.isNotEmpty) {
      salida.writeln('EVALUACIONES DE BLOQUES:');
      for (final e in evaluaciones.take(20)) {
        final bloque = e.bloque == 'manana' ? 'mañana' : e.bloque;
        final detalles = <String>[];
        if (e.porQueDiaSalioAsi.trim().isNotEmpty) detalles.add('por qué: ${e.porQueDiaSalioAsi}');
        if (e.comoSalieronActividades.trim().isNotEmpty) detalles.add('actividades: ${e.comoSalieronActividades}');
        if (e.satisfaccion > 0) detalles.add('satisfacción declarada: ${e.satisfaccion}/5');
        if (e.porQueSatisfaccion.trim().isNotEmpty) detalles.add('motivo: ${e.porQueSatisfaccion}');
        salida.writeln('- ${e.fecha}, $bloque: ${detalles.join('; ')}');
      }
    }
    if (conversaciones.isNotEmpty) {
      salida.writeln('CONVERSACIONES CREADAS DURANTE EL CICLO (los mensajes no tienen fecha individual; no se puede asegurar que todos se escribieran dentro del período):');
      var incluidos = 0;
      for (final c in conversaciones) {
        for (final m in c.messages.where((m) => m.role == 'user')) {
          if (incluidos >= 16) break;
          final texto = m.content.trim().replaceAll(RegExp(r'\s+'), ' ');
          if (texto.isNotEmpty) {
            salida.writeln('- ${c.title}: ${texto.length > 220 ? '${texto.substring(0, 220)}…' : texto}');
            incluidos++;
          }
        }
        if (incluidos >= 16) break;
      }
    }
    if (historialActividadesDisponible && historialActividades.isNotEmpty) {
      salida.writeln('TRAZA DE ACTIVIDAD:');
      for (final a in historialActividades.take(30)) {
        final fecha = (a['fecha'] ?? '').toString();
        final accion = (a['accion'] ?? '').toString();
        final titulo = (a['titulo'] ?? '').toString();
        salida.writeln('- $fecha: ${accion.isEmpty ? 'actividad' : accion}${titulo.isEmpty ? '' : ' · $titulo'}');
      }
    }
    salida.writeln('CRITERIOS DE LECTURA: un día sin registro significa ausencia de información, no incumplimiento. Una tarea pendiente no define a la persona. Distingue los hechos registrados de cualquier interpretación. No inventes datos ni atribuyas causas. No emitas una nota ni un diagnóstico. Haz una sola pregunta a la vez y deja que la persona corrija cualquier lectura.');
    return salida.toString();
  }
}

/// Una ocurrencia concreta, no el evento recurrente completo.
class AgendaOcurrenciaSnapshot {
  final String eventoId;
  final String titulo;
  final String fecha;
  final bool marcada;
  final bool cumplida;

  const AgendaOcurrenciaSnapshot({
    required this.eventoId,
    required this.titulo,
    required this.fecha,
    required this.marcada,
    required this.cumplida,
  });
}

/// Registro de un hábito en una fecha del ciclo.
class HabitoRegistroSnapshot {
  final String habitoId;
  final String nombre;
  final String tipo;
  final String fecha;
  final bool realizado;

  const HabitoRegistroSnapshot({
    required this.habitoId,
    required this.nombre,
    required this.tipo,
    required this.fecha,
    required this.realizado,
  });
}

/// Prepara el recorrido y archiva la vista visual al confirmar el cierre.
class ConciertoFinalService {
  ConciertoFinalService._();

  static const String _tablaHistorial = 'historial_actividades';

  /// Devuelve si el dispositivo todavía debe subir el cierre a la nube.
  static Future<bool> cerrar(String cicloId) async {
    final cuenta = Supabase.instance.client.auth.currentUser?.id;
    final snapshot = await preparar(cicloId: cicloId);
    if (Supabase.instance.client.auth.currentUser?.id != cuenta) {
      throw StateError('La sesión cambió.');
    }
    if (!snapshot.ciclo.tieneConciertoCerrado) {
      await HerramientasService.cerrarCiclo(
        cicloId,
        conciertoArchivado: snapshot._archivar(),
      );
    }
    return HerramientasService.hayCambiosPendientes();
  }

  static Future<ConciertoFinalSnapshot> preparar({
    required String cicloId,
    bool vistaPrevia = false,
  }) async {
    final herramientas = await HerramientasService.cargar();
    CicloNeuroplan? ciclo;
    for (final candidato in herramientas.ciclos) {
      if (candidato.id == cicloId) {
        ciclo = candidato;
        break;
      }
    }

    if (ciclo == null) {
      throw StateError('No se encontró el ciclo solicitado.');
    }
    final cerrado = ciclo.tieneConciertoCerrado;
    if (!cerrado && ciclo.estado != 'activo') {
      throw StateError('Este ciclo no está disponible para el Concierto Final.');
    }
    final archivo = ciclo.conciertoArchivado;
    if (cerrado && !vistaPrevia && archivo != null) {
      return ConciertoFinalSnapshot._desdeArchivo(ciclo, archivo);
    }
    final hoy = DateTime.now();
    final inicioCiclo = ciclo.inicio;
    if (inicioCiclo == null) {
      throw StateError('El ciclo no tiene una fecha de inicio válida.');
    }
    if (vistaPrevia) {
      if (!ciclo.puedeVerVistaPreviaConcierto(hoy)) {
        throw StateError('La vista previa solo está disponible desde el día 16 y antes del Concierto Final.');
      }
    } else if (!ciclo.periodoCompletado(hoy)) {
      throw StateError('El período del ciclo todavía no ha terminado.');
    }

    final inicio = ciclo.inicio;
    final fin = ciclo.fechaFin;
    if (inicio == null || fin == null) {
      throw StateError('El ciclo no tiene un período válido.');
    }

    await Future.wait([
      DiarioStore.instance.cargar(),
      TasksService.instance.cargar(),
      AgendaStore.instance.cargar(),
    ]);

    final desde = _clave(inicio);
    // La vista previa no cuenta compromisos o registros de fechas futuras.
    final hasta = _clave(vistaPrevia ? hoy : fin);
    final finConsulta = vistaPrevia ? hoy : fin;

    final diarios = DiarioStore.instance.entradas
        .where((e) => e.fecha.compareTo(desde) >= 0 && e.fecha.compareTo(hasta) <= 0)
        .toList()
      ..sort((a, b) => a.fecha.compareTo(b.fecha));

    final tareas = TasksService.instance.tasks
        .where((t) => t.fecha.isNotEmpty && t.fecha.compareTo(desde) >= 0 && t.fecha.compareTo(hasta) <= 0)
        .toList()
      ..sort((a, b) => a.fecha.compareTo(b.fecha));

    final agenda = _recopilarAgenda(
      AgendaStore.instance.eventos,
      inicio,
      finConsulta,
    );

    final habitos = <HabitoRegistroSnapshot>[];
    for (final habito in herramientas.habitos) {
      for (final registro in habito.registros.entries) {
        if (registro.key.compareTo(desde) < 0 || registro.key.compareTo(hasta) > 0) {
          continue;
        }
        habitos.add(HabitoRegistroSnapshot(
          habitoId: habito.id,
          nombre: habito.nombre,
          tipo: habito.tipo,
          fecha: registro.key,
          realizado: registro.value,
        ));
      }
    }
    habitos.sort((a, b) => a.fecha.compareTo(b.fecha));

    final evaluaciones = herramientas.evaluacionesBloques
        .where((e) => e.fecha.compareTo(desde) >= 0 && e.fecha.compareTo(hasta) <= 0)
        .toList()
      ..sort((a, b) => a.fecha.compareTo(b.fecha));

    final conversaciones = cerrado
        ? const <ChatConversation>[]
        : await ChatHistoryService.loadConversations();
    // Los mensajes no tienen marca temporal individual en el modelo actual.
    // Por honestidad, solo se incluyen conversaciones creadas dentro del ciclo;
    // no se afirma que todos sus mensajes pertenezcan a ese período.
    final conversacionesDelCiclo = conversaciones
        .where((c) {
          final fecha = DateTime(c.createdAt.year, c.createdAt.month, c.createdAt.day);
          final primero = DateTime(inicio.year, inicio.month, inicio.day);
          final ultimo = DateTime(finConsulta.year, finConsulta.month, finConsulta.day);
          return !fecha.isBefore(primero) && !fecha.isAfter(ultimo);
        })
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final diagnostico = herramientas.diagnosticoConversacional;
    final confirmados = <String, int>{
      if (vistaPrevia && diagnostico?.confirmado == true)
        for (final pilar in pilaresRuedaVida)
          if (diagnostico!.valoresConfirmados[pilar] != null &&
              diagnostico.valoresConfirmados[pilar]! >= 0 &&
              diagnostico.valoresConfirmados[pilar]! <= 10)
            pilar: diagnostico.valoresConfirmados[pilar]!,
    };
    final iniciales = <String, int>{};
    var recorridoRueda = <RecorridoPilar>[];
    try {
      final registros = await HistorialRuedaService.cargar();
      recorridoRueda = RecorridoPilar.delCiclo(
        registros,
        cicloId: ciclo.id,
        desde: desde,
        hasta: hasta,
      );
      for (final pilar in recorridoRueda) {
        if (pilar.inicio?.valor case final int valor) {
          iniciales[pilar.pilar] = valor;
        }
        final ultimo = pilar.ultimo?.valor ?? pilar.inicio?.valor;
        if (ultimo != null) {
          // La vista previa puede usar la Rueda confirmada de hoy. El cierre
          // solo admite puntuaciones con fecha hasta el fin del período.
          confirmados.putIfAbsent(pilar.pilar, () => ultimo);
        }
      }
    } catch (error) {
      debugPrint('No se pudo consultar el historial de la Rueda: $error');
    }
    final objetivosDelPeriodo = <ObjetivoRueda>[];
    final puntosDePartidaObjetivos = <String, int>{};
    for (final objetivo in herramientas.objetivosRueda) {
      final ordenados = objetivo.avances.toList()
        ..sort((a, b) => a.fecha.compareTo(b.fecha));
      final avances = <AvanceObjetivo>[];
      int? puntoDePartida;
      for (final avance in ordenados) {
        final fecha = _clave(avance.fecha.toLocal());
        if (fecha.compareTo(hasta) > 0) break;
        if (fecha.compareTo(desde) < 0) {
          puntoDePartida = avance.valor;
        } else {
          avances.add(avance);
        }
      }
      final cierre = objetivo.completadoEn;
      final fechaCierre = cierre == null ? null : _clave(cierre.toLocal());
      final confirmadoEnPeriodo = fechaCierre != null &&
          fechaCierre.compareTo(desde) >= 0 && fechaCierre.compareTo(hasta) <= 0;
      final abiertoAlFinal = fechaCierre == null || fechaCierre.compareTo(hasta) > 0;
      final creadoEn = objetivo.creadoEn;
      final existiaEnPeriodo = puntoDePartida != null ||
          (creadoEn != null && _clave(creadoEn.toLocal()).compareTo(hasta) <= 0) ||
          (vistaPrevia && creadoEn == null && ordenados.isEmpty);
      final seguiaEnCurso = abiertoAlFinal && existiaEnPeriodo &&
          !ciclo.objetivosPausados.contains(objetivo.id);
      if (avances.isEmpty && !confirmadoEnPeriodo && !seguiaEnCurso) continue;
      if (puntoDePartida != null) {
        puntosDePartidaObjetivos[objetivo.id] = puntoDePartida;
      }
      objetivosDelPeriodo.add(ObjetivoRueda(
        id: objetivo.id,
        nombre: objetivo.nombre,
        meta: objetivo.meta,
        fechaMeta: objetivo.fechaMeta,
        creadoEn: creadoEn,
        avances: avances,
        completadoEn: confirmadoEnPeriodo ? cierre : null,
      ));
    }

    final historial = await _cargarHistorial(desde, hasta);

    return ConciertoFinalSnapshot(
      ciclo: ciclo,
      esVistaPrevia: vistaPrevia,
      fechaHasta: hasta,
      valoresRuedaInicial: iniciales,
      valoresRuedaActual: confirmados,
      comparacionDelCiclo: true,
      ruedaInicialHistorica: iniciales.isNotEmpty &&
          confirmados.keys.every(iniciales.containsKey),
      recorridoRueda: recorridoRueda,
      objetivosDelPeriodo: objetivosDelPeriodo,
      puntosDePartidaObjetivos: puntosDePartidaObjetivos,
      diarios: diarios,
      tareas: tareas,
      agenda: agenda,
      habitos: habitos,
      evaluaciones: evaluaciones,
      conversaciones: conversacionesDelCiclo,
      historialActividades: historial.registros,
      historialActividadesDisponible: historial.disponible,
      historialActividadesConsultado: historial.consultado,
    );
  }

  static List<AgendaOcurrenciaSnapshot> _recopilarAgenda(
    List<AgendaEvent> eventos,
    DateTime inicio,
    DateTime fin,
  ) {
    final resultado = <AgendaOcurrenciaSnapshot>[];
    for (var dia = DateTime(inicio.year, inicio.month, inicio.day);
        !dia.isAfter(fin);
        dia = dia.add(const Duration(days: 1))) {
      for (final evento in eventos) {
        if (!evento.ocurreEl(dia)) continue;
        final clave = evento.claveOcurrencia(dia);
        final marcada = evento.cumplimientos.containsKey(clave);
        final cumplida = evento.cumplimientos[clave] == true;
        resultado.add(AgendaOcurrenciaSnapshot(
          eventoId: evento.id,
          titulo: evento.title,
          fecha: clave,
          marcada: marcada,
          cumplida: cumplida,
        ));
      }
    }
    resultado.sort((a, b) => a.fecha.compareTo(b.fecha));
    return resultado;
  }

  static Future<_ResultadoHistorial> _cargarHistorial(
    String desde,
    String hasta,
  ) async {
    final db = Supabase.instance.client;
    final uid = db.auth.currentUser?.id;
    if (uid == null) {
      return const _ResultadoHistorial(
        registros: [],
        disponible: false,
        consultado: false,
      );
    }

    try {
      final respuesta = await db
          .from(_tablaHistorial)
          .select()
          .eq('user_id', uid)
          .gte('fecha', desde)
          .lte('fecha', hasta);
      final registros = List<Map<String, dynamic>>.from(respuesta);
      registros.sort((a, b) =>
          (a['fecha'] ?? '').toString().compareTo((b['fecha'] ?? '').toString()));
      return _ResultadoHistorial(
        registros: registros,
        disponible: true,
        consultado: true,
      );
    } catch (error, stackTrace) {
      debugPrint('ConciertoFinalService: no se pudo leer el historial: $error');
      debugPrintStack(stackTrace: stackTrace);
      return const _ResultadoHistorial(
        registros: [],
        disponible: false,
        consultado: true,
      );
    }
  }

  static String _clave(DateTime fecha) =>
      '${fecha.year.toString().padLeft(4, '0')}-'
      '${fecha.month.toString().padLeft(2, '0')}-'
      '${fecha.day.toString().padLeft(2, '0')}';
}

class _ResultadoHistorial {
  final List<Map<String, dynamic>> registros;
  final bool disponible;
  final bool consultado;

  const _ResultadoHistorial({
    required this.registros,
    required this.disponible,
    required this.consultado,
  });
}
