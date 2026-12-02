import 'dart:convert';

import '../models/objetivo_rueda.dart';
import '../models/productividad_data.dart';
import 'herramientas_service.dart';
import 'historial_rueda_service.dart';
import 'tasks_service.dart';

enum TipoAccionAgora { notaRueda, valorRueda, tarea, avanceObjetivo }

class AccionAgora {
  const AccionAgora._(
    this.tipo,
    this.destino,
    this.texto, {
    this.valor,
    this.objetivo,
  });

  final TipoAccionAgora tipo;
  final String destino;
  final String texto;
  final int? valor;
  final ObjetivoRueda? objetivo;

  static const _marca = '[[ACCION_NEUROPLAN]]';

  static String get instrucciones =>
      '''
HERRAMIENTAS DE NEUROPLAN
Si la persona acaba de expresar que quiere guardar una nota, cambiar una valoración, crear una tarea o registrar el avance de un objetivo, puedes proponer una acción. Solo utiliza datos que ella haya dado. Pregunta por el dato necesario que falte. Presenta la acción como propuesta y espera la confirmación que ofrece la app. No afirmes que ya guardaste nada.
Añade como máximo una acción, en la última línea, sin Markdown, después de tu respuesta normal. Formatos exactos:
$_marca {"tipo":"nota_rueda","destino":"Familia","texto":"Reservar una tarde para compartir"}
$_marca {"tipo":"valor_rueda","destino":"Familia","texto":"4"}
$_marca {"tipo":"tarea","destino":"importanteNoUrgente","texto":"Practicar inglés"}
Pilares válidos: ${pilaresRuedaVida.join(', ')}.
Cuadrantes válidos: ${TasksService.cuadrantesSincronizados.keys.join(', ')}.
Una nota registra un objetivo o avance. No cambia una valoración de la rueda.
Para proponer valor_rueda, la persona debe indicar explícitamente qué pilar quiere valorar y un entero del 0 al 10. El valor debe aparecer como texto numérico, sin unidades. No deduzcas un número de una conversación ni de una nota. Solo puedes proponer una valoración si la rueda inicial ya está confirmada.
''';

  static String get instruccionesObjetivos =>
      """
Para registrar un avance en la Rueda de Objetivos, la persona debe indicar el
objetivo y una puntuación explícita del 0 al 10. Pregunta por el dato que falte;
si hay más de un objetivo con el mismo nombre, pide que aclare cuál. Usa solo
el id de un objetivo abierto presente en el contexto. El texto es una nota
opcional que resume lo que la persona pidió registrar. No deduzcas la puntuación
de esa nota ni del historial. Espera la confirmación del botón de la app.
Un 10 se guarda como avance; la persona confirma por separado si cumplió su meta.
$_marca {"tipo":"avance_objetivo","destino":"id_del_objetivo","valor":6,"texto":"Nota opcional"}
""";

  static ({String mensaje, AccionAgora? accion}) interpretar(
    String respuesta, {
    Iterable<ObjetivoRueda> objetivos = const [],
  }) {
    final lineas = respuesta.trimRight().split('\n');
    final candidatas = lineas.where(
      (linea) => linea.trimLeft().startsWith(_marca),
    );
    final mensaje = lineas
        .where((linea) => !linea.trimLeft().startsWith(_marca))
        .join('\n')
        .trim();
    if (candidatas.length != 1 || candidatas.single != lineas.last) {
      return (mensaje: mensaje, accion: null);
    }
    final contenido = candidatas.single
        .trimLeft()
        .substring(_marca.length)
        .trim();
    if (contenido.length > 1500) return (mensaje: mensaje, accion: null);

    Object? json;
    try {
      json = jsonDecode(contenido);
    } on FormatException {
      return (mensaje: mensaje, accion: null);
    }
    if (json is! Map<String, dynamic>) {
      return (mensaje: mensaje, accion: null);
    }
    final destino = json['destino'];
    final texto = json['texto'];
    if (json['tipo'] == 'avance_objetivo') {
      final valor = json['valor'];
      final objetivo = objetivos
          .where((o) => o.id == destino && !o.completado)
          .firstOrNull;
      if (json.length == 4 &&
          objetivo != null &&
          valor is int &&
          valor >= 0 &&
          valor <= 10 &&
          texto is String &&
          texto.length <= 240) {
        return (
          mensaje: mensaje,
          accion: AccionAgora._(
            TipoAccionAgora.avanceObjetivo,
            objetivo.id,
            texto.trim(),
            valor: valor,
            objetivo: objetivo,
          ),
        );
      }
      return (mensaje: mensaje, accion: null);
    }
    if (json.length != 3 ||
        destino is! String ||
        texto is! String ||
        texto.trim().isEmpty) {
      return (mensaje: mensaje, accion: null);
    }
    final tipo = switch (json['tipo']) {
      'nota_rueda'
          when pilaresRuedaVida.contains(destino) && texto.length <= 500 =>
        TipoAccionAgora.notaRueda,
      'valor_rueda'
          when pilaresRuedaVida.contains(destino) &&
              RegExp(r'^(?:[0-9]|10)$').hasMatch(texto.trim()) =>
        TipoAccionAgora.valorRueda,
      'tarea'
          when TasksService.cuadrantesSincronizados.containsKey(destino) &&
              texto.length <= 160 =>
        TipoAccionAgora.tarea,
      _ => null,
    };
    return (
      mensaje: mensaje,
      accion: tipo == null ? null : AccionAgora._(tipo, destino, texto.trim()),
    );
  }

  String get titulo => switch (tipo) {
    TipoAccionAgora.notaRueda => 'Guardar nota en $destino',
    TipoAccionAgora.valorRueda => 'Actualizar $destino a $texto/10',
    TipoAccionAgora.tarea =>
      'Crear tarea · ${TasksService.cuadrantesSincronizados[destino]}',
    TipoAccionAgora.avanceObjetivo => 'Registrar avance en ${objetivo!.nombre}',
  };

  Future<void> guardar({required bool Function() cuentaVigente}) async {
    switch (tipo) {
      case TipoAccionAgora.notaRueda:
        final datos = await HerramientasService.cargar();
        if (!cuentaVigente()) throw StateError('La sesión cambió.');
        await HistorialRuedaService.registrarAvance(
          pilar: destino,
          nota: texto,
          cicloId: HerramientasService.cicloActivo(datos)?.id,
        );
      case TipoAccionAgora.valorRueda:
        final datos = await HerramientasService.cargar();
        final diagnostico = datos.diagnosticoConversacional;
        if (!cuentaVigente() ||
            diagnostico == null ||
            !diagnostico.confirmado) {
          throw StateError('La rueda inicial debe estar confirmada.');
        }
        final anteriores = Map<String, int>.of(diagnostico.valoresConfirmados);
        final nuevos = {...anteriores, destino: int.parse(texto)};
        await HistorialRuedaService.registrarValoraciones(
          anteriores: anteriores,
          nuevos: nuevos,
          cicloId: HerramientasService.cicloActivo(datos)?.id,
        );
        if (!cuentaVigente()) throw StateError('La sesión cambió.');
        diagnostico.valoresConfirmados = nuevos;
        await HerramientasService.guardar(datos);
      case TipoAccionAgora.tarea:
        await TasksService.instance.cargar();
        if (!cuentaVigente()) throw StateError('La sesión cambió.');
        await TasksService.instance.agregar(texto, destino);
      case TipoAccionAgora.avanceObjetivo:
        if (!cuentaVigente()) throw StateError('La sesión cambió.');
        await HerramientasService.modificar((datos) {
          if (!cuentaVigente()) throw StateError('La sesión cambió.');
          final hoy = DateTime.now();
          final indice = datos.objetivosRueda.indexWhere(
            (o) => o.id == destino,
          );
          if (!datos.puedeCrearRuedaObjetivos(hoy) ||
              indice < 0 ||
              datos.objetivoPausado(destino)) {
            throw StateError('El objetivo ya no está disponible.');
          }
          final actual = datos.objetivosRueda[indice];
          if (actual.meta != objetivo!.meta) {
            throw StateError('La meta cambió. Vuelve a proponer el avance.');
          }
          datos.objetivosRueda[indice] = actual.registrarAvance(
            AvanceObjetivo(fecha: hoy, valor: valor!, nota: texto),
          );
        });
    }
  }
}
