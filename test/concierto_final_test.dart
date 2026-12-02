import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroplan_ai/models/chat_conversation.dart';
import 'package:neuroplan_ai/models/productividad_data.dart';
import 'package:neuroplan_ai/models/objetivo_rueda.dart';
import 'package:neuroplan_ai/screens/chat_screen.dart';
import 'package:neuroplan_ai/screens/concierto_final_screen.dart';
import 'package:neuroplan_ai/screens/mi_pulso_screen.dart';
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
    final ciclo = CicloNeuroplan(id: 'ciclo-1', fechaInicio: '2025-01-01');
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
    });

    await tester.runAsync(() async {
      await HerramientasService.guardar(
        HerramientasData(
          ciclos: [ciclo],
          objetivosRueda: [
            ObjetivoRueda(
              id: 'voz',
              nombre: 'Practicar canto',
              meta: 'Ensayar tres canciones',
              fechaMeta: '2025-03-01',
              avances: [
                AvanceObjetivo(
                  fecha: DateTime(2024, 12, 31),
                  valor: 1,
                  nota: '',
                ),
                AvanceObjetivo(
                  fecha: DateTime(2025, 1, 1),
                  valor: 2,
                  nota: 'Primer ensayo',
                ),
                AvanceObjetivo(
                  fecha: DateTime(2025, 1, 30),
                  valor: 6,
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
            valoresConfirmados: {'Familia': 4},
          ),
        ),
      );
    });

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

    guardado.diagnosticoConversacional!.valoresConfirmados['Familia'] = 8;
    guardado.objetivosRueda.clear();
    await HerramientasService.guardar(guardado);
    final reabierto = await ConciertoFinalService.preparar(cicloId: ciclo.id);
    expect(reabierto.ciclo.tieneConciertoCerrado, isTrue);
    expect(reabierto.valoresRuedaActual['Familia'], 4);
    expect(reabierto.objetivosDelPeriodo.single.avances.map((a) => a.valor), [
      2,
      6,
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
    await _probarCierreVisual(tester);
  });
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
        ),
        ObjetivoRueda(
          id: 'lectura',
          nombre: 'Lectura',
          meta: 'Leer un libro',
          fechaMeta: '2025-01-30',
          completadoEn: DateTime(2025, 1, 22),
          avances: [
            AvanceObjetivo(fecha: DateTime(2025, 1, 2), valor: 2, nota: ''),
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
  final snapshot = await ConciertoFinalService.preparar(cicloId: ciclo.id);

  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ConciertoFinalScreen(snapshot: snapshot),
            ),
          ),
          child: const Text('Abrir recorrido'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir recorrido'));
  await tester.pumpAndSettle();

  final cerrar = find.text('Cerrar mi ciclo');
  expect(cerrar.hitTestable(), findsOneWidget);
  expect(find.text('Reflexionar con Ágora').hitTestable(), findsOneWidget);
  await tester.scrollUntilVisible(find.text('2 → 10'), 250);
  expect(find.text('2 → 10'), findsOneWidget);
  expect(find.text('Libro terminado'), findsOneWidget);
  expect(find.text('Meta cumplida'), findsOneWidget);
  final objetivo = find.text('Lectura');
  await tester.ensureVisible(objetivo);
  await tester.pumpAndSettle();
  await tester.tap(objetivo);
  await tester.pumpAndSettle();
  expect(find.text('2 ene · 2/10'), findsOneWidget);
  expect(cerrar.hitTestable(), findsOneWidget);
  await tester.tap(cerrar);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sí, cerrar ciclo'));
  await tester.pumpAndSettle();

  final datos = await HerramientasService.cargar();
  expect(datos.ciclos.single.tieneConciertoCerrado, isTrue);
  expect(find.text('Abrir recorrido'), findsOneWidget);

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
  await tester.tap(find.text('Comenzar hoy'));
  await tester.pumpAndSettle();
  final siguiente = await HerramientasService.cargar();
  expect(siguiente.ciclos, hasLength(2));
  expect(siguiente.ciclos.first.tieneConciertoCerrado, isTrue);
  expect(siguiente.ciclos.first.conciertoArchivado, isNotNull);
  expect(siguiente.ciclos.last.diaDelCiclo(DateTime.now()), 1);
  expect(
    siguiente.objetivosRueda.where((o) => o.completado).single.nombre,
    'Lectura',
  );
  expect(
    siguiente.objetivosRueda.where((o) => !o.completado).single.nombre,
    'Piano',
  );
  expect(siguiente.puedeCrearRuedaObjetivos(DateTime.now()), isTrue);
  expect(find.text('Comenzar un nuevo ciclo'), findsNothing);
}
