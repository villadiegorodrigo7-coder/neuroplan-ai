import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
// El cliente HTTP es el mismo que usa Supabase para inyectar su transporte.
// ignore: depend_on_referenced_packages
import 'package:http/http.dart';
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:neuroplan_ai/models/objetivo_rueda.dart';
import 'package:neuroplan_ai/models/productividad_data.dart';
import 'package:neuroplan_ai/services/herramientas_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _uid = 'e82dd8b5-c11c-4df4-8a1a-416a4b4270fe';
const _claveLocal = 'neuroplan_herramientas_v1__$_uid';
const _claveRemota = 'neuroplanHerramientasV1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Reenvía el cierre pendiente y actualiza la otra copia sin perder avances',
    () async {
      final inicio = HerramientasData(
        ciclos: [CicloNeuroplan(id: 'primer-ciclo', fechaInicio: '2025-01-01')],
        objetivosRueda: [
          ObjetivoRueda(
            id: 'ingles',
            nombre: 'Inglés',
            meta: 'Conversar diez minutos',
            fechaMeta: '2025-02-01',
            avances: [
              AvanceObjetivo(
                fecha: DateTime.utc(2025, 1, 1),
                valor: 2,
                nota: '',
              ),
            ],
          ),
        ],
      );
      final nube = _CuadernilloDePrueba(inicio);
      SharedPreferences.setMockInitialValues({});
      final supabase = await Supabase.initialize(
        url: 'https://example.com',
        publishableKey: 'prueba',
        httpClient: MockClient(nube.responder),
        authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false,
          detectSessionInUri: false,
        ),
      );
      addTearDown(supabase.dispose);
      final jwt = [
        base64Url
            .encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'))
            .replaceAll('=', ''),
        base64Url
            .encode(
              utf8.encode(
                jsonEncode({
                  'sub': _uid,
                  'exp': DateTime(2100).millisecondsSinceEpoch ~/ 1000,
                }),
              ),
            )
            .replaceAll('=', ''),
        'firma',
      ].join('.');
      await supabase.client.auth.recoverSession(
        jsonEncode({
          'access_token': jwt,
          'refresh_token': 'prueba',
          'token_type': 'bearer',
          'user': {'id': _uid, 'aud': 'authenticated'},
        }),
      );
      expect(supabase.client.auth.currentUser?.id, _uid);

      final web = await HerramientasService.cargar();
      expect(web.ciclos.single.estado, 'activo');
      final copiaAndroid = (await SharedPreferences.getInstance()).getString(
        _claveLocal,
      )!;

      nube.disponible = false;
      await HerramientasService.cerrarCiclo(
        'primer-ciclo',
        conciertoArchivado: {'fechaHasta': '2025-01-30'},
      );
      await HerramientasService.modificar<void>((datos) {
        datos.objetivosRueda[0] = datos.objetivosRueda[0].registrarAvance(
          AvanceObjetivo(
            fecha: DateTime.utc(2025, 1, 24),
            valor: 7,
            nota: 'Web',
          ),
        );
      });
      expect(
        (await HerramientasService.cargar())
            .ciclos
            .single
            .tieneConciertoCerrado,
        isTrue,
      );
      expect(nube.datos.ciclos.single.estado, 'activo');
      final pendiente = (await SharedPreferences.getInstance()).getString(
        _claveLocal,
      )!;

      // Una escritura en el otro dispositivo cambia la revisión justo cuando
      // vuelve la conexión. La primera actualización debe ceder y reintentarse.
      nube.disponible = true;
      nube.alActualizar = () {
        final remoto = nube.datos;
        remoto.objetivosRueda[0] = remoto.objetivosRueda[0].registrarAvance(
          AvanceObjetivo(
            fecha: DateTime.utc(2025, 1, 20),
            valor: 5,
            nota: 'Android',
          ),
        );
        nube.cambiarDesdeOtroDispositivo(remoto);
      };
      SharedPreferences.setMockInitialValues({_claveLocal: pendiente});
      final sincronizados = await HerramientasService.cargar();
      expect(nube.revisionesObsoletas, 1);
      expect(sincronizados.objetivosRueda.single.avances.map((a) => a.valor), [
        2,
        5,
        7,
      ]);
      expect(nube.datos.ciclos.single.tieneConciertoCerrado, isTrue);
      expect(nube.raiz['formatoAnterior'], {'seConserva': true});

      SharedPreferences.setMockInitialValues({_claveLocal: copiaAndroid});
      final anterior = await HerramientasService.cargar(consultarNube: false);
      expect(anterior.ciclos.single.estado, 'activo');
      await HerramientasService.refrescar();
      final android = await HerramientasService.cargar(consultarNube: false);
      expect(
        android.ciclos.single.conciertoArchivado?['fechaHasta'],
        '2025-01-30',
      );
      expect(android.objetivosRueda.single.avances.last.nota, 'Web');

      // Guardar un dato desde una vista antigua no puede reabrir el ciclo.
      anterior.diagnostico = DiagnosticoConversacional(confirmado: true);
      await HerramientasService.guardar(anterior);
      expect(nube.datos.ciclos.single.tieneConciertoCerrado, isTrue);
      expect(nube.datos.diagnostico?.confirmado, isTrue);
      expect(nube.datos.objetivosRueda.single.avances, hasLength(3));

      final siguiente = await HerramientasService.iniciarCiclo(
        despuesDe: 'primer-ciclo',
        objetivosPausados: {'ingles'},
        primerPaso: 'Revisar el tiempo de práctica',
      );
      expect(nube.datos.cicloActivo?.id, siguiente.id);
      expect(
        nube.datos.cicloActivo?.primerPaso,
        'Revisar el tiempo de práctica',
      );
      expect(nube.datos.objetivosEnCurso, isEmpty);
      expect(nube.datos.objetivosRueda.single.avances, hasLength(3));

      final repetido = await HerramientasService.iniciarCiclo(
        despuesDe: 'primer-ciclo',
      );
      expect(repetido.id, siguiente.id);
      expect(nube.datos.cicloActivo?.objetivosPausados, {'ingles'});
      expect(nube.datos.ciclos, hasLength(2));

      // Una primera escritura crea la fila sin sustituir otra que se haya
      // creado al mismo tiempo.
      nube.existe = false;
      SharedPreferences.setMockInitialValues({});
      final primero = await HerramientasService.iniciarCiclo();
      expect(nube.datos.ciclos.single.id, primero.id);
      expect(await HerramientasService.hayCambiosPendientes(), isFalse);
    },
  );
}

class _CuadernilloDePrueba {
  _CuadernilloDePrueba(HerramientasData inicio)
    : raiz = {
        'formatoAnterior': {'seConserva': true},
        _claveRemota: jsonDecode(jsonEncode(inicio.toJson())),
      };

  Map<String, dynamic> raiz;
  String revision = DateTime.utc(2025, 1, 1).toIso8601String();
  bool disponible = true;
  bool existe = true;
  void Function()? alActualizar;
  int revisionesObsoletas = 0;
  HerramientasData get datos => HerramientasData.fromJson(
    jsonDecode(jsonEncode(raiz[_claveRemota])) as Map<String, dynamic>,
  );

  void cambiarDesdeOtroDispositivo(HerramientasData actual) {
    raiz[_claveRemota] = jsonDecode(jsonEncode(actual.toJson()));
    revision = DateTime.utc(2025, 1, 2).toIso8601String();
  }

  Future<Response> responder(Request request) async {
    Response respuesta(Object body, [int status = 200]) => Response(
      jsonEncode(body),
      status,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

    expect(request.url.path, '/rest/v1/cuadernillos');
    if (!disponible) return respuesta({'message': 'Sin conexión'}, 400);
    if (request.method == 'POST') {
      expect(request.url.queryParameters['on_conflict'], 'user_id');
      expect(
        request.headers['Prefer'],
        contains('resolution=ignore-duplicates'),
      );
      if (existe) return respuesta([]);
      final alta = jsonDecode(request.body) as Map<String, dynamic>;
      expect(alta['user_id'], _uid);
      raiz = alta['datos'] as Map<String, dynamic>;
      revision = alta['actualizada_en'] as String;
      existe = true;
      return respuesta([
        {'user_id': _uid},
      ]);
    }
    expect(request.url.queryParameters['user_id'], 'eq.$_uid');
    if (request.method == 'GET') {
      return respuesta([
        if (existe) {'datos': raiz, 'actualizada_en': revision},
      ]);
    }
    expect(request.method, 'PATCH');
    final cambio = alActualizar;
    alActualizar = null;
    cambio?.call();
    if (request.url.queryParameters['actualizada_en'] != 'eq.$revision') {
      revisionesObsoletas++;
      return respuesta([]);
    }
    final actualizados = jsonDecode(request.body) as Map<String, dynamic>;
    raiz = actualizados['datos'] as Map<String, dynamic>;
    revision = actualizados['actualizada_en'] as String;
    return respuesta([
      {'user_id': _uid},
    ]);
  }
}
