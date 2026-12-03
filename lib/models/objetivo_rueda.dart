class ObjetivoRueda {
  ObjetivoRueda({
    required this.id,
    required this.nombre,
    required this.meta,
    required this.fechaMeta,
    this.creadoEn,
    List<AvanceObjetivo> avances = const [],
    this.completadoEn,
  }) : avances = List.unmodifiable(avances);

  final String id;
  final String nombre;
  final String meta;
  final String fechaMeta;
  final DateTime? creadoEn;
  final List<AvanceObjetivo> avances;
  final DateTime? completadoEn;

  bool get completado => completadoEn != null;

  ObjetivoRueda registrarAvance(AvanceObjetivo avance) {
    if (completado || avance.valor < 0 || avance.valor > 10) {
      throw StateError('Este avance no se puede registrar.');
    }
    return ObjetivoRueda(
      id: id,
      nombre: nombre,
      meta: meta,
      fechaMeta: fechaMeta,
      creadoEn: creadoEn,
      avances: [...avances, avance]..sort((a, b) => a.fecha.compareTo(b.fecha)),
    );
  }

  ObjetivoRueda completar(DateTime fecha) {
    if (completado || valor != 10) return this;
    return ObjetivoRueda(
      id: id,
      nombre: nombre,
      meta: meta,
      fechaMeta: fechaMeta,
      creadoEn: creadoEn,
      avances: avances,
      completadoEn: fecha,
    );
  }

  int? get valor => avances.lastOrNull?.valor;

  Map<String, dynamic> toJson() => {
    'id': id,
    'nombre': nombre,
    'meta': meta,
    'fechaMeta': fechaMeta,
    if (creadoEn != null) 'creadoEn': creadoEn!.toUtc().toIso8601String(),
    if (completadoEn != null)
      'completadoEn': completadoEn!.toUtc().toIso8601String(),
    'avances': avances.map((avance) => avance.toJson()).toList(),
  };

  factory ObjetivoRueda.fromJson(Map<String, dynamic> json) => ObjetivoRueda(
    id: json['id'] as String,
    nombre: json['nombre'] as String,
    meta: json['meta'] as String,
    fechaMeta: json['fechaMeta'] as String,
    creadoEn: DateTime.tryParse(json['creadoEn'] as String? ?? ''),
    completadoEn: DateTime.tryParse(json['completadoEn'] as String? ?? ''),
    avances: (json['avances'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AvanceObjetivo.fromJson)
        .toList(),
  );
}

class AvanceObjetivo {
  const AvanceObjetivo({
    required this.fecha,
    required this.valor,
    required this.nota,
  });

  final DateTime fecha;
  final int valor;
  final String nota;

  Map<String, dynamic> toJson() => {
    'fecha': fecha.toUtc().toIso8601String(),
    'valor': valor,
    'nota': nota,
  };

  factory AvanceObjetivo.fromJson(Map<String, dynamic> json) => AvanceObjetivo(
    fecha: DateTime.parse(json['fecha'] as String),
    valor: json['valor'] as int,
    nota: json['nota'] as String? ?? '',
  );
}
