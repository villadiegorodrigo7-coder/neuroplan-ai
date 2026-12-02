import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroplan_ai/services/acciones_agora.dart';
import 'package:neuroplan_ai/models/productividad_data.dart';
import 'package:neuroplan_ai/models/objetivo_rueda.dart';
import 'package:neuroplan_ai/services/herramientas_service.dart';
import 'package:neuroplan_ai/services/historial_rueda_service.dart';
import 'package:neuroplan_ai/services/tasks_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const nota =
      '[[ACCION_NEUROPLAN]] {"tipo":"nota_rueda","destino":"Familia","texto":"Reservé una tarde"}';
  const tarea =
      '[[ACCION_NEUROPLAN]] {"tipo":"tarea","destino":"importanteNoUrgente","texto":"Practicar inglés"}';

  const avance =
      '[[ACCION_NEUROPLAN]] {"tipo":"avance_objetivo","destino":"ingles","valor":10,"texto":"Terminé mi primera charla"}';
  final ingles = ObjetivoRueda(
    id: 'ingles',
    nombre: 'Inglés',
    meta: 'Conversar en inglés',
    fechaMeta: '2026-12-01',
    avances: [AvanceObjetivo(fecha: DateTime(2025, 1, 1), valor: 2, nota: '')],
  );

  test('Ofrece puntuar solo un objetivo abierto presente en el contexto', () {
    final interpretada = AccionAgora.interpretar(avance, objetivos: [ingles]);
    expect(interpretada.accion?.valor, 10);
    expect(interpretada.accion?.titulo, 'Registrar avance en Inglés');
    expect(interpretada.mensaje, isEmpty);
    expect(AccionAgora.interpretar(avance).accion, isNull);
    for (final valor in ['11', '-1', '6.5', jsonEncode('10')]) {
      final invalido = avance.replaceFirst('valor":10', 'valor":$valor');
      expect(
        AccionAgora.interpretar(invalido, objetivos: [ingles]).accion,
        isNull,
      );
    }
    final logrado = ingles
        .registrarAvance(
          AvanceObjetivo(fecha: DateTime(2025, 2, 1), valor: 10, nota: ''),
        )
        .completar(DateTime(2025, 2, 2));
    expect(
      AccionAgora.interpretar(avance, objetivos: [logrado]).accion,
      isNull,
    );
  });

  test('Acepta una sola propuesta válida al final del mensaje', () {
    final propuesta = AccionAgora.interpretar(
      'Puedo guardar el avance.\n$nota',
    );
    expect(propuesta.mensaje, 'Puedo guardar el avance.');
    expect(propuesta.accion?.tipo, TipoAccionAgora.notaRueda);
    expect(AccionAgora.interpretar('$nota\n$tarea').accion, isNull);
    expect(AccionAgora.interpretar('$nota\nTexto posterior').accion, isNull);
    expect(
      AccionAgora.interpretar(nota.replaceFirst('Familia', 'Inventado')).accion,
      isNull,
    );
    expect(
      AccionAgora.interpretar(tarea.replaceFirst('importanteNoUrgente', 'otro'))
          .accion,
      isNull,
    );
  });

  test('Escribe en las herramientas solo al ejecutar una propuesta', () async {
    SharedPreferences.setMockInitialValues({});
    final supabase = await Supabase.initialize(
      url: 'https://example.com',
      anonKey: 'prueba',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
    );
    addTearDown(supabase.dispose);

    final guardarNota = AccionAgora.interpretar(nota).accion!;
    final crearTarea = AccionAgora.interpretar(tarea).accion!;
    expect(await HistorialRuedaService.cargar(), isEmpty);
    await expectLater(
      guardarNota.guardar(cuentaVigente: () => false),
      throwsStateError,
    );
    expect(await HistorialRuedaService.cargar(), isEmpty);
    await guardarNota.guardar(cuentaVigente: () => true);
    await crearTarea.guardar(cuentaVigente: () => true);

    final registro = (await HistorialRuedaService.cargar()).single;
    expect(registro.pilar, 'Familia');
    expect(registro.valor, isNull);
    expect(registro.nota, 'Reservé una tarde');
    final guardada = TasksService.instance.tasks.single;
    expect(guardada.title, 'Practicar inglés');
    expect(guardada.cuadrante, 'importanteNoUrgente');
    const valorar =
        '[[ACCION_NEUROPLAN]] {"tipo":"valor_rueda","destino":"Familia","texto":"4"}';
    final valoracion = AccionAgora.interpretar(valorar).accion!;
    await expectLater(
      valoracion.guardar(cuentaVigente: () => true),
      throwsStateError,
    );
    await HerramientasService.guardar(
      HerramientasData(
        diagnostico: DiagnosticoConversacional(
          confirmado: true,
          valoresConfirmados: {'Familia': 2},
        ),
      ),
    );
    await valoracion.guardar(cuentaVigente: () => true);
    final datos = await HerramientasService.cargar();
    expect(datos.diagnosticoConversacional?.valoresConfirmados['Familia'], 4);
    final registrar = AccionAgora.interpretar(
      avance,
      objetivos: [ingles],
    ).accion!;
    await expectLater(
      registrar.guardar(cuentaVigente: () => true),
      throwsStateError,
    );
    datos.ciclos.add(CicloNeuroplan(id: 'actual', fechaInicio: '2025-01-01'));
    datos.objetivosRueda.add(ingles);
    await HerramientasService.guardar(datos);
    await expectLater(
      registrar.guardar(cuentaVigente: () => false),
      throwsStateError,
    );
    expect((await HerramientasService.cargar()).objetivosRueda.single.valor, 2);
    await HerramientasService.modificar<void>((datos) {
      datos.cicloActivo!.objetivosPausados.add(ingles.id);
    });
    await expectLater(
      registrar.guardar(cuentaVigente: () => true),
      throwsStateError,
    );
    expect((await HerramientasService.cargar()).objetivosRueda.single.valor, 2);
    await HerramientasService.modificar<void>((datos) {
      datos.cicloActivo!.objetivosPausados.remove(ingles.id);
    });
    await registrar.guardar(cuentaVigente: () => true);
    final actualizado =
        (await HerramientasService.cargar()).objetivosRueda.single;
    expect(actualizado.avances.map((a) => a.valor), [2, 10]);
    expect(actualizado.avances.last.nota, 'Terminé mi primera charla');
    expect(actualizado.completado, isFalse);
    await HerramientasService.modificar<void>((datos) {
      datos.objetivosRueda[0] = actualizado.completar(DateTime.now());
    });
    await expectLater(
      registrar.guardar(cuentaVigente: () => true),
      throwsStateError,
    );
    final historial = await HistorialRuedaService.cargar();
    expect(historial.singleWhere((r) => r.tipo == 'inicio').valor, 2);
    expect(historial.singleWhere((r) => r.tipo == 'valoracion').valor, 4);
  });
}
