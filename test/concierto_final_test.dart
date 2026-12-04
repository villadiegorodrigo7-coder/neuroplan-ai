import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroplan_ai/models/chat_conversation.dart';
import 'package:neuroplan_ai/models/productividad_data.dart';
import 'package:neuroplan_ai/models/objetivo_rueda.dart';
import 'package:neuroplan_ai/models/registro_rueda.dart';
import 'package:neuroplan_ai/screens/chat_screen.dart';
import 'package:neuroplan_ai/screens/concierto_final_screen.dart';
import 'package:neuroplan_ai/screens/mi_pulso_screen.dart';
import 'package:neuroplan_ai/services/chat_history_service.dart';
import 'package:neuroplan_ai/services/herramientas_service.dart';
import 'package:neuroplan_ai/services/concierto_final_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.com',
      anonKey: 'prueba',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
    );
  });

  testWidgets('Cierra desde Ágora o desde el recorrido y conserva el archivo', (
    tester,
  ) async {
    final ciclo = CicloNeuroplan(
      id: 'ciclo-1',
      fechaInicio: '2025-01-01',
      objetivosPausados: {'violin'},
    );
    final conversacion = ChatConversation(
      id: 'concierto-1',
      title: 'Concierto Final',
      createdAt: DateTime(2025, 2, 1),
      messages: [
        ChatMessageData(
          role: 'system',
          content: 'CONCIERTO_FINAL_CICLO:ciclo-1',
        ),
        ChatMessageData(role: 'model', content: 'Reconociste tu constancia.'),
      ],
    );
    SharedPreferences.setMockInitialValues({
      'chat_conversations': jsonEncode([conversacion.toJson()]),
      'historial_rueda': jsonEncode([
        RegistroRueda(
          id: 'inicio:Familia',
          pilar: 'Familia',
          tipo: 'inicio',
          fecha: DateTime(2024, 11, 1),
          valor: 2,
        ).toJson(),
        RegistroRueda(
          id: 'familia-previo',
          pilar: 'Familia',
          tipo: 'valoracion',
          fecha: DateTime(2024, 12, 31),
          valor: 3,
          cicloId: 'ciclo-anterior',
        ).toJson(),
        RegistroRueda(
          id: 'familia-fin',
          pilar: 'Familia',
          tipo: 'valoracion',
          fecha: DateTime(2025, 1, 30, 23, 59),
          valor: 4,
          cicloId: ciclo.id,
        ).toJson(),
        RegistroRueda(
          id: 'familia-tarde',
          pilar: 'Familia',
          tipo: 'valoracion',
          fecha: DateTime(2025, 1, 31),
          valor: 8,
          cicloId: ciclo.id,
        ).toJson(),
        RegistroRueda(
          id: 'inicio:Finanzas',
          pilar: 'Finanzas',
          tipo: 'inicio',
          fecha: DateTime(2024, 12, 31),
          valor: 2,
        ).toJson(),
        RegistroRueda(
          id: 'nota-finanzas',
          pilar: 'Finanzas',
          tipo: 'avance',
          fecha: DateTime(2025, 1, 17),
          nota: 'Revisé los gastos de la semana.',
          cicloId: ciclo.id,
        ).toJson(),
        RegistroRueda(
          id: 'nota-finanzas-tarde',
          pilar: 'Finanzas',
          tipo: 'avance',
          fecha: DateTime(2025, 1, 31),
          nota: 'Dejé una nota para el siguiente ciclo.',
          cicloId: ciclo.id,
        ).toJson(),
      ]),
    });

    await tester.runAsync(() async {
      await HerramientasService.guardar(
        HerramientasData(
          ciclos: [ciclo],
          objetivosRueda: [
            ObjetivoRueda(
              id: 'futuro',
              nombre: 'Futuro',
              meta: 'Empezar otra actividad',
              fechaMeta: '2025-02-05',
              creadoEn: DateTime(2025, 1, 31),
            ),
            ObjetivoRueda(
              id: 'violin',
              nombre: 'Violín',
              meta: 'Practicar escalas',
              fechaMeta: '2025-02-05',
              avances: [
                AvanceObjetivo(
                  fecha: DateTime(2024, 12, 31),
                  valor: 4,
                  nota: '',
                ),
              ],
            ),
            ObjetivoRueda(
              id: 'voz',
              nombre: 'Practicar canto',
              meta: 'Ensayar tres canciones',
              fechaMeta: '2025-03-01',
              avances: [
                AvanceObjetivo(
                  fecha: DateTime(2024, 12, 29),
                  valor: 1,
                  nota: '',
                ),
                AvanceObjetivo(
                  fecha: DateTime(2024, 12, 31),
                  valor: 5,
                  nota: 'Primer ensayo',
                ),
                AvanceObjetivo(
                  fecha: DateTime(2025, 1, 30),
                  valor: 7,
                  nota: 'Ensayo del cierre',
                ),
                AvanceObjetivo(
                  fecha: DateTime(2025, 1, 31),
                  valor: 9,
                  nota: '',
                ),
              ],
            ),
          ],
          diagnostico: DiagnosticoConversacional(
            confirmado: true,
            valoresConfirmados: {'Familia': 8, 'Salud': 9},
          ),
        ),
      );
    });

    final preparado = await ConciertoFinalService.preparar(cicloId: ciclo.id);
    expect(preparado.valoresRuedaInicial, {'Familia': 3, 'Finanzas': 2});
    expect(preparado.valoresRuedaActual, {'Familia': 4, 'Finanzas': 2});
    expect(
      preparado.contextoParaAgora,
      contains('Valor registrado antes del ciclo: 5/10'),
    );

    await tester.binding.setSurfaceSize(const Size(360, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await tester.pump(const Duration(milliseconds: 350));

    final cerrar = find.text('Cerrar mi ciclo');
    expect(cerrar, findsOneWidget);
    expect(find.text('Reconociste tu constancia.'), findsOneWidget);

    await tester.tap(cerrar);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Todavía no'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(cerrar, findsOneWidget);

    await tester.tap(cerrar);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Sí, cerrar ciclo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.text('Ciclo cerrado · Disponible en tu historial'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Reconociste tu constancia.'), findsOneWidget);

    final guardado = await HerramientasService.cargar();
    expect(guardado.ciclos.single.estado, 'cerrado');
    expect(guardado.ciclos.single.conciertoFinalCompletado, isTrue);
    expect(guardado.ciclos.single.conciertoArchivado, isNotNull);

    guardado.diagnosticoConversacional!.valoresConfirmados['Familia'] = 10;
    guardado.objetivosRueda.clear();
    await HerramientasService.guardar(guardado);
    await (await SharedPreferences.getInstance()).remove('historial_rueda');
    final reabierto = await ConciertoFinalService.preparar(cicloId: ciclo.id);
    expect(reabierto.ciclo.tieneConciertoCerrado, isTrue);
    expect(reabierto.comparacionDelCiclo, isTrue);
    expect(reabierto.valoresRuedaInicial, {'Familia': 3, 'Finanzas': 2});
    expect(reabierto.valoresRuedaActual, {'Familia': 4, 'Finanzas': 2});
    final finanzas = reabierto.recorridoRueda.singleWhere(
      (p) => p.pilar == 'Finanzas',
    );
    expect(finanzas.notas.single.id, 'nota-finanzas');
    expect(reabierto.puntosDePartidaObjetivos, {'voz': 5});
    expect(reabierto.objetivosDelPeriodo.single.avances.map((a) => a.valor), [
      7,
    ]);
    expect(
      reabierto.objetivosDelPeriodo.single.avances.last.nota,
      'Ensayo del cierre',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.text('Ciclo cerrado · Disponible en tu historial'),
      findsOneWidget,
    );
    expect(cerrar, findsNothing);
    await _probarCharlaArchivada(tester, reabierto);
    await _probarCierreVisual(tester);
    await _probarInicioDesdeAgora(tester);
  });
}

Future<void> _probarCharlaArchivada(
  WidgetTester tester,
  ConciertoFinalSnapshot snapshot,
) async {
  await tester.tap(find.byTooltip('Historial'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  const periodo = '1 ene – 30 ene 2025';
  final historialDelCiclo = find.widgetWithText(ListTile, periodo);
  expect(historialDelCiclo, findsOneWidget);
  await tester.tap(historialDelCiclo);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));

  final antes = await ChatHistoryService.loadConversations();
  expect(antes.single.cicloConciertoId, snapshot.ciclo.id);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    MaterialApp(home: ConciertoFinalScreen(snapshot: snapshot)),
  );
  await tester.pumpAndSettle();
  final charla = find.text('Ver charla con Ágora');
  await tester.scrollUntilVisible(charla, 160);
  await tester.ensureVisible(charla);
  await tester.tap(charla);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  expect(find.text('Reconociste tu constancia.'), findsOneWidget);
  expect(find.text(periodo), findsOneWidget);
  expect(find.byType(TextField), findsNothing);
  final despues = await ChatHistoryService.loadConversations();
  expect(despues.map((c) => c.toJson()), antes.map((c) => c.toJson()));

  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(charla, findsOneWidget);

  final verNotas = find.text('Ver notas de 1 pilar');
  await tester.scrollUntilVisible(verNotas, 160);
  await tester.ensureVisible(verNotas);
  await tester.pumpAndSettle();
  await tester.tap(verNotas);
  await tester.pumpAndSettle();
  final detalle = find.byKey(const ValueKey('concierto-notas-Finanzas'));
  await tester.scrollUntilVisible(
    detalle,
    100,
    scrollable: find.descendant(
      of: find.byType(DraggableScrollableSheet),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.ensureVisible(detalle);
  await tester.pumpAndSettle();
  await tester.tap(detalle);
  await tester.pumpAndSettle();
  expect(
    find.descendant(of: detalle, matching: find.text('2/10')),
    findsNWidgets(2),
  );
  expect(find.text('Revisé los gastos de la semana.'), findsOneWidget);
  expect(find.text('17 ene'), findsOneWidget);
}

Future<void> _probarInicioDesdeAgora(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  Future<void> avanzarTransicion() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  final diagnostico = ChatConversation(
    id: 'diagnostico-previo',
    title: 'Diagnóstico inicial',
    createdAt: DateTime(2025, 1, 1),
    diagnosticoCompleto: true,
    messages: [
      ChatMessageData(role: 'model', content: 'Terminamos el diagnóstico.'),
    ],
  );
  SharedPreferences.setMockInitialValues({
    'chat_conversations': jsonEncode([diagnostico.toJson()]),
  });
  await HerramientasService.guardar(
    HerramientasData(
      ciclos: [
        CicloNeuroplan(
          id: 'cerrado',
          fechaInicio: '2025-01-01',
          estado: 'cerrado',
          conciertoFinalCompletado: true,
        ),
      ],
    ),
  );
  await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
  await avanzarTransicion();
  final empezar = find.text('Comenzar un nuevo ciclo');
  await tester.tap(empezar);
  await avanzarTransicion();
  await tester.tap(find.text('Todavía no'));
  await avanzarTransicion();
  expect((await HerramientasService.cargar()).cicloActivo, isNull);

  await tester.tap(empezar);
  await avanzarTransicion();
  await tester.enterText(
    find.byKey(const ValueKey('plan-ciclo-primer-paso')),
    'Revisar mis objetivos',
  );
  await tester.tap(find.text('Comenzar hoy'));
  await avanzarTransicion();
  final datos = await HerramientasService.cargar();
  expect(datos.ciclos, hasLength(2));
  expect(datos.cicloActivo?.primerPaso, 'Revisar mis objetivos');
}

Future<void> _probarCierreVisual(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  final ciclo = CicloNeuroplan(id: 'ciclo-visual', fechaInicio: '2025-01-01');
  await HerramientasService.guardar(
    HerramientasData(
      ciclos: [ciclo],
      objetivosRueda: [
        ObjetivoRueda(
          id: 'piano',
          nombre: 'Piano',
          meta: 'Aprender una canción',
          fechaMeta: '2025-05-10',
          avances: [
            AvanceObjetivo(
              fecha: DateTime(2024, 12, 31),
              valor: 5,
              nota: 'Punto de partida',
            ),
          ],
        ),
        ObjetivoRueda(
          id: 'guitarra',
          nombre: 'Guitarra',
          meta: 'Practicar un acorde nuevo',
          fechaMeta: '2025-05-10',
          creadoEn: DateTime(2025, 1, 17),
        ),
        ObjetivoRueda(
          id: 'lectura',
          nombre: 'Lectura',
          meta: 'Leer un libro',
          fechaMeta: '2025-01-30',
          completadoEn: DateTime(2025, 1, 22),
          avances: [
            AvanceObjetivo(fecha: DateTime(2024, 12, 31), valor: 2, nota: ''),
            AvanceObjetivo(
              fecha: DateTime(2025, 1, 22),
              valor: 10,
              nota: 'Libro terminado',
            ),
          ],
        ),
      ],
    ),
  );
  await tester.pumpWidget(const MaterialApp(home: MiPulsoScreen()));
  await tester.pumpAndSettle();
  expect(find.text('LISTO PARA CERRAR').hitTestable(), findsOneWidget);
  final abrir = find.text('Abrir Concierto Final');
  expect(abrir.hitTestable(), findsOneWidget);
  await tester.tap(abrir);
  await tester.pumpAndSettle();

  final cerrar = find.text('Cerrar mi ciclo');
  expect(cerrar.hitTestable(), findsOneWidget);
  expect(find.text('Reflexionar con Ágora').hitTestable(), findsOneWidget);
  final pianoEnCierre = find.byKey(const ValueKey('concierto-objetivo-piano'));
  await tester.scrollUntilVisible(pianoEnCierre, 180);
  expect(
    find.descendant(of: pianoEnCierre, matching: find.text('5/10')),
    findsOneWidget,
  );
  expect(find.text('Sin registro nuevo'), findsOneWidget);
  expect(find.text('Por valorar'), findsOneWidget);
  await tester.scrollUntilVisible(find.text('2 → 10'), 250);
  expect(find.text('2 → 10'), findsOneWidget);
  expect(find.text('Libro terminado'), findsOneWidget);
  expect(find.text('Meta cumplida'), findsOneWidget);
  final objetivo = find.text('Lectura');
  await tester.ensureVisible(objetivo);
  await tester.pumpAndSettle();
  await tester.tap(objetivo);
  await tester.pumpAndSettle();
  expect(find.text('Punto de partida · 2/10'), findsOneWidget);
  expect(find.text('1 avance'), findsOneWidget);
  expect(cerrar.hitTestable(), findsOneWidget);
  await tester.tap(cerrar);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sí, cerrar ciclo'));
  await tester.pumpAndSettle();

  final datos = await HerramientasService.cargar();
  expect(datos.ciclos.single.tieneConciertoCerrado, isTrue);
  expect(find.text('CICLO CERRADO'), findsOneWidget);

  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(const MaterialApp(home: MiPulsoScreen()));
  await tester.pumpAndSettle();
  final archivo = find.text('Ciclo del 2025-01-01');
  await tester.scrollUntilVisible(
    archivo,
    220,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(archivo);
  await tester.pumpAndSettle();
  await tester.tap(archivo);
  await tester.pumpAndSettle();
  expect(find.text('Ver charla con Ágora'), findsNothing);
  await tester.scrollUntilVisible(pianoEnCierre, 180);
  expect(
    find.descendant(of: pianoEnCierre, matching: find.text('5/10')),
    findsOneWidget,
  );
  await tester.scrollUntilVisible(find.text('2 → 10'), 250);
  expect(find.text('2 → 10'), findsOneWidget);

  await tester.pageBack();
  await tester.pumpAndSettle();
  final empezar = find.text('Comenzar un nuevo ciclo');
  await tester.scrollUntilVisible(
    empezar,
    -180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(empezar);
  await tester.pumpAndSettle();
  await tester.tap(empezar);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Todavía no'));
  await tester.pumpAndSettle();
  expect((await HerramientasService.cargar()).ciclos, hasLength(1));

  await tester.tap(empezar);
  await tester.pumpAndSettle();
  final piano = find.byKey(const ValueKey('plan-ciclo-objetivo-piano'));
  await tester.tap(piano);
  await tester.pumpAndSettle();
  expect(tester.widget<CheckboxListTile>(piano).value, isFalse);
  final paso = find.byKey(const ValueKey('plan-ciclo-primer-paso'));
  await tester.ensureVisible(paso);
  await tester.enterText(paso, 'Practicar guitarra el sábado');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Comenzar hoy'));
  await tester.pumpAndSettle();
  final siguiente = await HerramientasService.cargar();
  expect(siguiente.ciclos, hasLength(2));
  expect(siguiente.ciclos.first.tieneConciertoCerrado, isTrue);
  expect(siguiente.ciclos.first.conciertoArchivado, isNotNull);
  expect(siguiente.ciclos.last.diaDelCiclo(DateTime.now()), 1);
  expect(siguiente.ciclos.last.primerPaso, 'Practicar guitarra el sábado');
  expect(siguiente.ciclos.last.objetivosPausados, {'piano'});
  expect(siguiente.objetivosEnCurso.single.nombre, 'Guitarra');
  expect(
    siguiente.objetivosRueda.where((o) => o.completado).single.nombre,
    'Lectura',
  );
  expect(siguiente.puedeCrearRuedaObjetivos(DateTime.now()), isTrue);
  expect(find.text('Comenzar un nuevo ciclo'), findsNothing);

  final rueda = find.text('Rueda de Objetivos');
  await tester.ensureVisible(rueda);
  await tester.tap(rueda);
  await tester.pumpAndSettle();
  final objetivoPausado = find.text('Piano');
  await tester.scrollUntilVisible(objetivoPausado, 180);
  await tester.tap(objetivoPausado);
  await tester.pumpAndSettle();
  final retomar = find.text('Retomar en este ciclo');
  await tester.ensureVisible(retomar);
  await tester.tap(retomar);
  await tester.pumpAndSettle();
  final retomado = await HerramientasService.cargar();
  expect(retomado.objetivoPausado('piano'), isFalse);
  expect(retomado.objetivosEnCurso.map((o) => o.nombre), ['Piano', 'Guitarra']);
}
