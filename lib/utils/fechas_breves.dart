const _meses = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String fechaBreve(DateTime fecha, {bool conAnio = false}) =>
    '${fecha.day} ${_meses[fecha.month - 1]}${conAnio ? ' ${fecha.year}' : ''}';

String periodoBreve(DateTime inicio, DateTime fin) =>
    '${fechaBreve(inicio, conAnio: inicio.year != fin.year)} – '
    '${fechaBreve(fin, conAnio: true)}';
