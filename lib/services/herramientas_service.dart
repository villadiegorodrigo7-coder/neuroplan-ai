import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/enums.dart';
import 'package:uuid/uuid.dart';

import '../models/productividad_data.dart';
import '../models/objetivo_rueda.dart';
import 'mezcla_herramientas.dart';

/// Datos de las herramientas activas de NEUROPLAN.
/// Almacena las herramientas actuales de forma independiente.
class HerramientasData {
  MatrizEisenhower matriz;
  Seguimiento30Dias seguimiento;
  EvaluacionFinal evaluacionFinal;
  List<EvaluacionBloque> evaluacionesBloques;
  List<HabitoSeguimiento> habitos;
  List<CicloNeuroplan> ciclos;
  List<ObjetivoRueda> objetivosRueda;
  DiagnosticoConversacional? diagnostico;

  HerramientasData({
    MatrizEisenhower? matriz,
    Seguimiento30Dias? seguimiento,
    EvaluacionFinal? evaluacionFinal,
    List<EvaluacionBloque>? evaluacionesBloques,
    List<HabitoSeguimiento>? habitos,
    List<CicloNeuroplan>? ciclos,
    List<ObjetivoRueda>? objetivosRueda,
    this.diagnostico,
  }) : matriz = matriz ?? MatrizEisenhower(),
       seguimiento = seguimiento ?? Seguimiento30Dias(),
       evaluacionFinal = evaluacionFinal ?? EvaluacionFinal(),
       evaluacionesBloques = evaluacionesBloques ?? [],
       habitos = habitos ?? [],
       ciclos = ciclos ?? [],
       objetivosRueda = objetivosRueda ?? [];

  bool puedeCrearRuedaObjetivos(DateTime ahora) => ciclos.any(
    (ciclo) =>
        (ciclo.estado == 'activo' ||
            (ciclo.estado == 'cerrado' && ciclo.conciertoFinalCompletado)) &&
        ciclo.tieneContextoDeConcierto(ahora),
  );

  CicloNeuroplan? get cicloActivo =>
      ciclos.reversed.where((ciclo) => ciclo.estado == 'activo').firstOrNull;

  CicloNeuroplan? get cicloVisible => cicloActivo ?? ciclos.lastOrNull;

  bool objetivoPausado(String id) =>
      cicloVisible?.objetivosPausados.contains(id) ?? false;

  Iterable<ObjetivoRueda> get objetivosEnCurso {
    final pausados = cicloVisible?.objetivosPausados;
    return objetivosRueda.where(
      (objetivo) =>
          !objetivo.completado && !(pausados?.contains(objetivo.id) ?? false),
    );
  }

  MatrizEisenhower get matrizEisenhower => matriz;
  set matrizEisenhower(MatrizEisenhower value) => matriz = value;
  Seguimiento30Dias get seguimiento30Dias => seguimiento;
  set seguimiento30Dias(Seguimiento30Dias value) => seguimiento = value;
  DiagnosticoConversacional? get diagnosticoConversacional => diagnostico;
  set diagnosticoConversacional(DiagnosticoConversacional? value) =>
      diagnostico = value;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'matriz': matriz.toJson(),
    'seguimiento': seguimiento.toJson(),
    'evaluacionFinal': evaluacionFinal.toJson(),
    'evaluacionesBloques': evaluacionesBloques.map((e) => e.toJson()).toList(),
    'habitos': habitos.map((h) => h.toJson()).toList(),
    'ciclos': ciclos.map((c) => c.toJson()).toList(),
    'objetivosRueda': objetivosRueda
        .map((objetivo) => objetivo.toJson())
        .toList(),
    if (diagnostico != null) 'diagnostico': diagnostico!.toJson(),
  };

  factory HerramientasData.fromJson(Map<String, dynamic> json) {
    return HerramientasData(
      matriz: json['matriz'] is Map
          ? MatrizEisenhower.fromJson(Map<String, dynamic>.from(json['matriz']))
          : MatrizEisenhower(),
      seguimiento: json['seguimiento'] is Map
          ? Seguimiento30Dias.fromJson(
              Map<String, dynamic>.from(json['seguimiento']),
            )
          : Seguimiento30Dias(),
      evaluacionFinal: json['evaluacionFinal'] is Map
          ? EvaluacionFinal.fromJson(
              Map<String, dynamic>.from(json['evaluacionFinal']),
            )
          : EvaluacionFinal(),
      evaluacionesBloques: ((json['evaluacionesBloques'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => EvaluacionBloque.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      habitos: ((json['habitos'] as List?) ?? const [])
          .whereType<Map>()
          .map((h) => HabitoSeguimiento.fromJson(Map<String, dynamic>.from(h)))
          .toList(),
      ciclos: ((json['ciclos'] as List?) ?? const [])
          .whereType<Map>()
          .map((c) => CicloNeuroplan.fromJson(Map<String, dynamic>.from(c)))
          .toList(),
      objetivosRueda: (json['objetivosRueda'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ObjetivoRueda.fromJson)
          .toList(),
      diagnostico: json['diagnostico'] is Map
          ? DiagnosticoConversacional.fromJson(
              Map<String, dynamic>.from(json['diagnostico']),
            )
          : null,
    );
  }

  /// Convierte una sola vez la estructura antigua a herramientas independientes.
  factory HerramientasData.desdeDatosAnteriores(Map<String, dynamic> json) {
    // Conservamos las estructuras anteriores como antecedentes separados.
    // Nunca las convertimos automáticamente en puntuaciones propuestas o
    // confirmadas: Ágora debe contrastarlas con la situación actual.
    final antecedentes = <String, dynamic>{};
    if (json['ruedaVida'] is Map) {
      antecedentes['ruedaVida'] = Map<String, dynamic>.from(json['ruedaVida']);
    }
    if (json['diagnosticoInicial'] is Map) {
      antecedentes['diagnosticoInicial'] = Map<String, dynamic>.from(
        json['diagnosticoInicial'],
      );
    }

    final diagnosticoActual = json['diagnosticoConversacional'] is Map
        ? DiagnosticoConversacional.fromJson(
            Map<String, dynamic>.from(json['diagnosticoConversacional']),
          )
        : null;
    if (diagnosticoActual != null) {
      diagnosticoActual.antecedentesHistoricos.addAll(antecedentes);
    }

    return HerramientasData(
      matriz: json['matrizEisenhower'] is Map
          ? MatrizEisenhower.fromJson(
              Map<String, dynamic>.from(json['matrizEisenhower']),
            )
          : MatrizEisenhower(),
      seguimiento: json['seguimiento30Dias'] is Map
          ? Seguimiento30Dias.fromJson(
              Map<String, dynamic>.from(json['seguimiento30Dias']),
            )
          : Seguimiento30Dias(),
      evaluacionFinal: json['evaluacionFinal'] is Map
          ? EvaluacionFinal.fromJson(
              Map<String, dynamic>.from(json['evaluacionFinal']),
            )
          : EvaluacionFinal(),
      evaluacionesBloques: ((json['evaluacionesBloques'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => EvaluacionBloque.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      habitos: ((json['habitos'] as List?) ?? const [])
          .whereType<Map>()
          .map((h) => HabitoSeguimiento.fromJson(Map<String, dynamic>.from(h)))
          .toList(),
      diagnostico:
          diagnosticoActual ??
          (antecedentes.isNotEmpty
              ? DiagnosticoConversacional(antecedentesHistoricos: antecedentes)
              : null),
    );
  }
}

typedef _CopiaHerramientas = ({
  Map<String, dynamic> datos,
  Map<String, dynamic>? basePendiente,
  bool conciliada,
});

/// Copia por cuenta con cambios pendientes que se vuelven a sincronizar al
/// cargar. El cuadernillo conserva las claves históricas ajenas al método.
class HerramientasService {
  static const _localKey = 'neuroplan_herramientas_v1';
  static const _claveHerramientas = 'neuroplanHerramientasV1';
  static const _tablaAntigua = 'cuadernillos';
  static const _esperaNube = Duration(seconds: 6);
  static const _claveBase = '_basePendiente';
  static const _claveConciliada = '_conciliada';
  static final cambios = ValueNotifier<int>(0);
  static final _bases =
      Expando<({String? cuenta, Map<String, dynamic> datos})>();
  static Future<void>? _cola;

  static SupabaseClient get _db => Supabase.instance.client;
  static String? get _uid => _db.auth.currentUser?.id;
  static String _claveCuenta(String? uid) =>
      uid == null ? _localKey : '${_localKey}__$uid';

  static Future<T> _enCola<T>(Future<T> Function() tarea) {
    final anterior = _cola;
    final resultado = anterior == null
        ? Future<T>.sync(tarea)
        : anterior.then((_) => tarea());
    final turno = resultado.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    _cola = turno;
    turno.then((_) {
      if (identical(_cola, turno)) _cola = null;
    });
    return resultado;
  }

  static Map<String, dynamic>? _leerJson(String? raw) {
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _foto(HerramientasData datos) =>
      jsonDecode(jsonEncode(datos.toJson())) as Map<String, dynamic>;

  static _CopiaHerramientas _copia(SharedPreferences prefs, String? uid) {
    final raw = _leerJson(prefs.getString(_claveCuenta(uid)));
    final base = raw?.remove(_claveBase);
    final conciliada = raw?.remove(_claveConciliada) == true;
    final legado = uid == null
        ? _leerJson(prefs.getString('cuadernillo_neuroplan_data'))
        : null;
    try {
      final datos = raw == null
          ? _foto(_desdeLegado(legado))
          : _foto(HerramientasData.fromJson(raw));
      return (
        datos: datos,
        basePendiente: base is Map<String, dynamic> ? base : null,
        conciliada: conciliada,
      );
    } catch (_) {
      return (
        datos: _foto(HerramientasData()),
        basePendiente: null,
        conciliada: false,
      );
    }
  }

  static HerramientasData _desdeLegado(Map<String, dynamic>? legado) {
    if (legado == null) return HerramientasData();
    return legado['version'] == 1
        ? HerramientasData.fromJson(legado)
        : HerramientasData.desdeDatosAnteriores(legado);
  }

  static Future<void> _guardarCopia(
    SharedPreferences prefs,
    String? uid,
    _CopiaHerramientas copia,
  ) async {
    final guardado = await prefs.setString(
      _claveCuenta(uid),
      jsonEncode({
        ...copia.datos,
        if (copia.basePendiente != null) _claveBase: copia.basePendiente,
        if (copia.conciliada) _claveConciliada: true,
      }),
    );
    if (!guardado) throw StateError('No se pudo guardar la copia local.');
  }

  /// Recupera las fechas y el diagnóstico histórico conservados antes de
  /// separar las herramientas. Una fecha existente identifica el mismo ciclo.
  static void _recuperarAntecedentes(
    HerramientasData datos,
    HerramientasData anterior,
  ) {
    if (datos.ciclos.isEmpty) {
      if (datos.seguimiento.fechaInicio.trim().isEmpty) {
        datos.seguimiento.fechaInicio = anterior.seguimiento.fechaInicio;
      }
      final fecha = datos.seguimiento.fechaInicio.trim();
      if (DateTime.tryParse(fecha) != null) {
        datos.ciclos.add(
          CicloNeuroplan(id: 'ciclo_migrado_$fecha', fechaInicio: fecha),
        );
      }
    }
    final actual = datos.diagnostico;
    if (actual == null ||
        (!actual.confirmado &&
            actual.valoresPropuestos.isEmpty &&
            actual.valoresConfirmados.isEmpty &&
            actual.antecedentesHistoricos.isEmpty &&
            actual.contextoPorPilar.isEmpty)) {
      datos.diagnostico = anterior.diagnostico ?? actual;
    }
  }

  static Future<Map<String, dynamic>?> _leerNube(String uid) => _db
      .from(_tablaAntigua)
      .select('datos,actualizada_en')
      .eq('user_id', uid)
      .maybeSingle()
      .timeout(_esperaNube);

  static Future<bool> _escribirNube(
    String uid,
    Map<String, dynamic> raiz,
    Map<String, dynamic>? fila,
  ) async {
    if (_uid != uid) return false;
    final revision = fila?['actualizada_en'] as String?;
    final anterior = revision == null ? null : DateTime.parse(revision);
    final hoy = DateTime.now().toUtc();
    final siguiente = anterior != null && !hoy.isAfter(anterior)
        ? anterior.add(const Duration(microseconds: 1))
        : hoy;
    final valores = {
      'datos': raiz,
      'actualizada_en': siguiente.toIso8601String(),
    };
    // La condición impide reemplazar una fila que cambió desde la consulta.
    final consulta = revision == null
        ? _db
              .from(_tablaAntigua)
              .upsert(
                {'user_id': uid, ...valores},
                onConflict: 'user_id',
                ignoreDuplicates: true,
              )
        : _db
              .from(_tablaAntigua)
              .update(valores)
              .eq('user_id', uid)
              .eq('actualizada_en', revision);
    final resultado = await consulta.select('user_id').timeout(_esperaNube);
    return resultado.isNotEmpty;
  }

  static Future<Map<String, dynamic>> _sincronizar(
    SharedPreferences prefs,
    String? uid,
    _CopiaHerramientas copia,
  ) async {
    if (uid == null) {
      final anterior = _desdeLegado(
        _leerJson(prefs.getString('cuadernillo_neuroplan_data')),
      );
      final datos = HerramientasData.fromJson(copia.datos);
      _recuperarAntecedentes(datos, anterior);
      final json = _foto(datos);
      if (!datosHerramientasIguales(json, copia.datos)) {
        await _guardarCopia(prefs, null, (
          datos: json,
          basePendiente: null,
          conciliada: false,
        ));
      }
      return json;
    }

    try {
      for (var intento = 0; intento < 3; intento++) {
        final fila = await _leerNube(uid);
        if (_uid != uid) return _foto(HerramientasData());
        final raiz =
            fila?['datos'] as Map<String, dynamic>? ?? <String, dynamic>{};
        final antiguas = _desdeLegado(raiz);
        final remotas = raiz[_claveHerramientas] as Map<String, dynamic>?;
        final remoto = _foto(
          remotas == null ? antiguas : HerramientasData.fromJson(remotas),
        );
        final vacio = _foto(HerramientasData());
        final base = copia.basePendiente;
        var mezclado = remoto;
        if (!copia.conciliada) {
          // Versiones anteriores no distinguían lo sincronizado de lo local.
          // Recupera datos que solo existen aquí y conserva la nube si hay
          // dos versiones incompatibles del mismo campo.
          mezclado = mezclarHerramientas(
            vacio,
            base ?? copia.datos,
            remoto,
            recuperarLegado: true,
          );
        }
        if (base != null) {
          mezclado = mezclarHerramientas(base, copia.datos, mezclado);
        }

        final datos = HerramientasData.fromJson(mezclado);
        _recuperarAntecedentes(datos, antiguas);
        final resultado = _foto(datos);
        if (remotas != null || !datosHerramientasIguales(resultado, vacio)) {
          if (remotas == null || !datosHerramientasIguales(resultado, remoto)) {
            if (!await _escribirNube(uid, {
              ...raiz,
              _claveHerramientas: resultado,
            }, fila)) {
              continue;
            }
          }
        }
        if (_uid != uid) return vacio;
        final cambioLocal =
            !copia.conciliada ||
            base != null ||
            !datosHerramientasIguales(copia.datos, resultado);
        if (cambioLocal &&
            (fila != null || prefs.containsKey(_claveCuenta(uid)))) {
          await _guardarCopia(prefs, uid, (
            datos: resultado,
            basePendiente: null,
            conciliada: true,
          ));
        }
        return _uid == uid ? resultado : vacio;
      }
    } catch (error) {
      debugPrint(
        'HerramientasService: sincronización pendiente (${error.runtimeType}).',
      );
    }
    return _uid == uid ? copia.datos : _foto(HerramientasData());
  }

  static HerramientasData _conBase(Map<String, dynamic> json, String? uid) {
    final datos = HerramientasData.fromJson(json);
    _bases[datos] = (cuenta: uid, datos: _foto(datos));
    return datos;
  }

  static Future<Map<String, dynamic>> _actualizarCopia(
    SharedPreferences prefs,
    String? uid,
    _CopiaHerramientas copia,
  ) async {
    final actual = await _sincronizar(prefs, uid, copia);
    if (_uid == uid && !datosHerramientasIguales(copia.datos, actual)) {
      cambios.value++;
    }
    return actual;
  }

  static Future<HerramientasData> cargar({bool consultarNube = true}) {
    final uid = _uid;
    return _enCola(() async {
      final prefs = await SharedPreferences.getInstance();
      if (_uid != uid) return _conBase(_foto(HerramientasData()), uid);
      final copia = _copia(prefs, uid);
      final datos = consultarNube
          ? await _actualizarCopia(prefs, uid, copia)
          : copia.datos;
      return _conBase(datos, uid);
    });
  }

  /// Vuelve a consultar el cuadernillo al regresar a Mi Pulso.
  static Future<void> refrescar() async {
    await cargar();
  }

  static Future<bool> hayCambiosPendientes() async {
    final uid = _uid;
    if (uid == null) return false;
    final prefs = await SharedPreferences.getInstance();
    return _copia(prefs, uid).basePendiente != null;
  }

  static Future<void> _guardar(
    SharedPreferences prefs,
    String? uid,
    _CopiaHerramientas copia,
    Map<String, dynamic> base,
    Map<String, dynamic> nuevo,
  ) async {
    if (_uid != uid) throw StateError('La sesión cambió.');
    if (datosHerramientasIguales(base, nuevo)) return;
    final local = mezclarHerramientas(base, nuevo, copia.datos);
    final pendiente = (
      datos: local,
      basePendiente: uid == null ? null : copia.basePendiente ?? copia.datos,
      conciliada: copia.conciliada,
    );
    await _guardarCopia(prefs, uid, pendiente);
    if (uid != null) await _sincronizar(prefs, uid, pendiente);
    if (_uid != uid) throw StateError('La sesión cambió.');
    cambios.value++;
  }

  static Future<void> guardar(HerramientasData data) {
    final uid = _uid;
    final anterior = _bases[data];
    final nuevo = _foto(data);
    return _enCola(() async {
      final prefs = await SharedPreferences.getInstance();
      if (anterior != null && anterior.cuenta != uid) {
        throw StateError('La sesión cambió.');
      }
      final copia = _copia(prefs, uid);
      await _guardar(prefs, uid, copia, anterior?.datos ?? copia.datos, nuevo);
      _bases[data] = (cuenta: uid, datos: nuevo);
    });
  }

  /// Consulta la versión vigente y aplica el cambio dentro del mismo turno.
  static Future<T> modificar<T>(T Function(HerramientasData) cambio) {
    final uid = _uid;
    return _enCola(() async {
      final prefs = await SharedPreferences.getInstance();
      if (_uid != uid) throw StateError('La sesión cambió.');
      final base = await _actualizarCopia(prefs, uid, _copia(prefs, uid));
      if (_uid != uid) throw StateError('La sesión cambió.');
      final datos = HerramientasData.fromJson(base);
      final resultado = cambio(datos);
      await _guardar(prefs, uid, _copia(prefs, uid), base, _foto(datos));
      return resultado;
    });
  }

  static CicloNeuroplan? cicloActivo(HerramientasData data) => data.cicloActivo;

  /// Se llama al confirmar expresamente el comienzo de un ciclo.
  static Future<CicloNeuroplan> iniciarCiclo({
    int duracionDias = 30,
    String? despuesDe,
    Set<String> objetivosPausados = const {},
    String primerPaso = '',
  }) => modificar((data) {
    if (duracionDias < 1) {
      throw ArgumentError.value(
        duracionDias,
        'duracionDias',
        'Debe ser mayor que cero.',
      );
    }
    final existente = cicloActivo(data);
    if (existente != null) return existente;
    final anterior = data.ciclos.lastOrNull;
    if (despuesDe != null &&
        (anterior?.id != despuesDe ||
            anterior?.tieneConciertoCerrado != true)) {
      throw StateError('El ciclo anterior todavía no está cerrado.');
    }

    final ahora = DateTime.now();
    final fecha = ahora.toIso8601String().split('T').first;
    // Dos dispositivos pueden confirmar el mismo comienzo a la vez.
    final id = const Uuid().v5(
      Namespace.url.value,
      'neuroplan/ciclo/${_uid ?? 'local'}/${anterior?.id ?? 'primero'}',
    );
    final ciclo = CicloNeuroplan(
      id: 'ciclo_$id',
      fechaInicio: fecha,
      duracionDias: duracionDias,
      objetivosPausados: data.objetivosRueda
          .where(
            (objetivo) =>
                !objetivo.completado && objetivosPausados.contains(objetivo.id),
          )
          .map((objetivo) => objetivo.id),
      primerPaso: primerPaso.trim(),
    );
    data.ciclos.add(ciclo);
    return ciclo;
  });

  static Future<void> cerrarCiclo(
    String cicloId, {
    required Map<String, dynamic> conciertoArchivado,
  }) => modificar((data) {
    final ciclo = data.ciclos.where((c) => c.id == cicloId).firstOrNull;
    if (ciclo == null) throw StateError('No se encontró el ciclo solicitado.');
    if (ciclo.tieneConciertoCerrado) return;
    if (!ciclo.puedeRealizarConciertoFinal) {
      throw StateError('El ciclo todavía no está disponible para el cierre.');
    }
    ciclo.conciertoArchivado = conciertoArchivado;
    ciclo.conciertoFinalCompletado = true;
    ciclo.estado = 'cerrado';
  });

  static Future<bool> tieneDatosGuardados() async {
    final uid = _uid;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_claveCuenta(uid)) != null) return true;
    if (uid == null) {
      return prefs.getString('cuadernillo_neuroplan_data') != null;
    }
    try {
      return await _leerNube(uid) != null;
    } catch (_) {
      return false;
    }
  }

  static Future<void> borrarTodo() {
    final uid = _uid;
    return _enCola(() async {
      final prefs = await SharedPreferences.getInstance();
      if (_uid != uid) return;
      if (uid != null) {
        for (var intento = 0; intento < 3; intento++) {
          final fila = await _leerNube(uid);
          if (_uid != uid) return;
          if (fila == null) break;
          final raiz = Map<String, dynamic>.from(fila['datos'] as Map);
          if (raiz.remove(_claveHerramientas) == null ||
              await _escribirNube(uid, raiz, fila)) {
            break;
          }
          if (intento == 2) {
            throw StateError(
              'El cuadernillo cambió mientras se intentaba borrar.',
            );
          }
        }
      }
      await prefs.remove(_claveCuenta(uid));
      if (_uid == uid) cambios.value++;
    });
  }
}
