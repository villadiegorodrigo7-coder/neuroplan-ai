import 'package:flutter/material.dart';

import '../models/objetivo_rueda.dart';
import '../models/productividad_data.dart';

Future<({Set<String> objetivosPausados, String primerPaso})?>
mostrarPlanSiguienteCiclo(
  BuildContext context, {
  required CicloNeuroplan anterior,
  required List<ObjetivoRueda> objetivos,
}) {
  final abiertos = objetivos.where((objetivo) => !objetivo.completado).toList();
  final pausados = Set<String>.of(anterior.objetivosPausados);
  var primerPaso = '';

  return showDialog<({Set<String> objetivosPausados, String primerPaso})>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, actualizar) => AlertDialog(
        title: const Text('Comenzar un nuevo ciclo'),
        scrollable: true,
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Hoy será el día 1 de tu nuevo ciclo de 30 días.'),
              if (abiertos.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Objetivos para este ciclo',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                const Text('Desmarca los que quieras dejar en pausa.'),
                for (final objetivo in abiertos)
                  CheckboxListTile(
                    key: ValueKey('plan-ciclo-objetivo-${objetivo.id}'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: !pausados.contains(objetivo.id),
                    title: Text(objetivo.nombre),
                    subtitle: Text(
                      pausados.contains(objetivo.id)
                          ? 'En pausa'
                          : objetivo.valor == null
                          ? 'Por valorar'
                          : '${objetivo.valor}/10',
                    ),
                    onChanged: (continuar) => actualizar(() {
                      if (continuar == true) {
                        pausados.remove(objetivo.id);
                      } else {
                        pausados.add(objetivo.id);
                      }
                    }),
                  ),
              ],
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('plan-ciclo-primer-paso'),
                decoration: const InputDecoration(
                  labelText: 'Primer paso (opcional)',
                ),
                textCapitalization: TextCapitalization.sentences,
                maxLength: 240,
                maxLines: 3,
                minLines: 1,
                onChanged: (texto) => primerPaso = texto,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Todavía no'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, (
              objetivosPausados: pausados,
              primerPaso: primerPaso.trim(),
            )),
            child: const Text('Comenzar hoy'),
          ),
        ],
      ),
    ),
  );
}
