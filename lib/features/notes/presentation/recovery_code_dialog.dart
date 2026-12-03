import 'package:flutter/material.dart';

Future<String?> requestRecoveryCode(BuildContext context, String? suggested) {
  var input = '';
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final valid = suggested == null
            ? RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(input)
            : input == suggested;
        return AlertDialog(
          title: Text(
            suggested == null
                ? 'Recuperar tus notas'
                : 'Protege la recuperación de tus notas',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (suggested != null) ...[
                  const Text(
                    'Guarda este código en tu gestor de contraseñas. Lo necesitarás para abrir tus notas en otro dispositivo.',
                  ),
                  const SizedBox(height: 12),
                  SelectableText(suggested),
                  const SizedBox(height: 12),
                ],
                TextField(
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: suggested == null
                        ? 'Código de recuperación'
                        : 'Confirma el código guardado',
                  ),
                  onChanged: (v) => update(() => input = v.trim()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Más tarde'),
            ),
            FilledButton(
              onPressed: valid ? () => Navigator.pop(context, input) : null,
              child: const Text('Continuar'),
            ),
          ],
        );
      },
    ),
  );
}
