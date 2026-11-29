/// Aplica los cambios de una copia desde su punto de partida, conservando
/// las ediciones independientes que ya llegaron a la nube.
Map<String, dynamic> mezclarHerramientas(
  Map<String, dynamic> base,
  Map<String, dynamic> local,
  Map<String, dynamic> nube, {
  bool recuperarLegado = false,
}) {
  return _mezclar(base, local, nube, '', recuperarLegado: recuperarLegado)
      as Map<String, dynamic>;
}

bool datosHerramientasIguales(Object? a, Object? b) {
  if (a == b) return true;
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (clave) =>
              b.containsKey(clave) &&
              datosHerramientasIguales(a[clave], b[clave]),
        );
  }
  if (a is List && b is List && a.length == b.length) {
    for (var i = 0; i < a.length; i++) {
      if (!datosHerramientasIguales(a[i], b[i])) return false;
    }
    return true;
  }
  return false;
}

Object? _mezclar(
  Object? base,
  Object? local,
  Object? nube,
  String campo, {
  required bool recuperarLegado,
}) {
  if (datosHerramientasIguales(base, local)) return nube;
  if (datosHerramientasIguales(local, nube)) return nube;

  if (campo == 'ciclos' && local is Map && nube is Map) {
    // El primer cierre sincronizado conserva la partitura que se archivó.
    if (nube['estado'] == 'cerrado' &&
        (nube['conciertoArchivado'] != null || local['estado'] != 'cerrado')) {
      return nube;
    }
    if (local['estado'] == 'cerrado') return local;
    if (base == null) return nube;
  }

  if (datosHerramientasIguales(base, nube)) return local;

  if (local is Map && nube is Map && (base == null || base is Map)) {
    final anterior = base as Map?;
    final resultado = <String, dynamic>{};
    for (final clave in {
      ...nube.keys.cast<String>(),
      ...local.keys.cast<String>(),
    }) {
      final valor = _mezclar(
        anterior?[clave],
        local[clave],
        nube[clave],
        clave,
        recuperarLegado: recuperarLegado,
      );
      if (valor != null) resultado[clave] = valor;
    }
    return resultado;
  }

  if (local is List && nube is List) {
    if (campo == 'avances') {
      final unidos = [...nube];
      for (final avance in local) {
        if (!unidos.any((otro) => datosHerramientasIguales(avance, otro))) {
          unidos.add(avance);
        }
      }
      return unidos..sort(
        (a, b) =>
            DateTime.parse(a['fecha'] as String)
                .compareTo(DateTime.parse(b['fecha'] as String)),
      );
    }

    final clave = switch (campo) {
      'ciclos' || 'objetivosRueda' || 'habitos' => 'id',
      'registros' => 'dia',
      _ => null,
    };
    if (clave != null) {
      Map<Object?, Map> porClave(Object? elementos) => {
        if (elementos is List)
          for (final elemento in elementos.whereType<Map>())
            elemento[clave]: elemento,
      };
      final anteriores = porClave(base);
      final locales = porClave(local);
      final remotos = porClave(nube);
      final resultado = [
        for (final id in {...remotos.keys, ...locales.keys})
          _mezclar(
            anteriores[id],
            locales[id],
            remotos[id],
            campo,
            recuperarLegado: recuperarLegado,
          ),
      ].whereType<Map>().toList();
      if (campo == 'ciclos') {
        // Una copia de una versión antigua puede tener un inicio distinto.
        final activoRemoto = remotos.values
            .where((c) => c['estado'] == 'activo')
            .where(
              (c) => resultado.any(
                (r) => r['id'] == c['id'] && r['estado'] == 'activo',
              ),
            )
            .firstOrNull;
        if (activoRemoto != null) {
          resultado.removeWhere(
            (c) => c['estado'] == 'activo' && c['id'] != activoRemoto['id'],
          );
        }
        resultado.sort(
          (a, b) => (a['fechaInicio'] as String).compareTo(
            b['fechaInicio'] as String,
          ),
        );
      }
      return resultado;
    }
  }

  // Un objetivo ya confirmado conserva la fecha aunque otro dispositivo
  // haya guardado un avance con una copia anterior.
  if (campo == 'completadoEn' && nube != null) return nube;
  return recuperarLegado ? nube : local;
}
