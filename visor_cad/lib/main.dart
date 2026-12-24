import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'dxf/lector.dart';
import 'dxf/modelo.dart';
import 'visor.dart';

/// Arriba de este peso un celular modesto puede quedarse sin memoria.
const int pesoDeAviso = 25 * 1024 * 1024;

void main() => runApp(const VisorApp());

class VisorApp extends StatelessWidget {
  const VisorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Visor CAD',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
      ),
      home: const InicioPage(),
    );
  }
}

class InicioPage extends StatefulWidget {
  const InicioPage({super.key});

  @override
  State<InicioPage> createState() => _InicioPageState();
}

class _InicioPageState extends State<InicioPage> {
  bool _abriendo = false;

  Future<bool> _confirmarPeso(int bytes) async {
    final mb = (bytes / 1024 / 1024).round();
    final seguir = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archivo grande'),
        content: Text('Pesa $mb MB. Puede tardar o cerrar la app.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Abrir'),
          ),
        ],
      ),
    );
    return seguir ?? false;
  }

  Future<void> _abrir() async {
    setState(() => _abriendo = true);
    try {
      // Android no conoce el tipo .dxf, así que no se puede filtrar.
      final archivo = await FilePicker.pickFile();
      if (archivo == null || !mounted) return;
      final peso = await archivo.length() ?? 0;
      if (!mounted) return;
      if (peso > pesoDeAviso && !await _confirmarPeso(peso)) return;
      final bytes = await archivo.readAsBytes();
      // En otro hilo para que la pantalla no se trabe.
      final plano = await Isolate.run(() => leerDxf(bytes));
      if (!mounted) return;
      if (plano.vacio) {
        _avisar('El plano no tiene nada que este visor pueda dibujar.');
        return;
      }
      final cerrado = Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => VisorPage(nombre: archivo.name, plano: plano),
        ),
      );
      _avisarFaltantes(plano);
      await cerrado;
    } on ErrorDxf catch (e) {
      _avisar(e.mensaje);
    } on Object catch (e) {
      _avisar('No se pudo abrir el archivo: $e');
    } finally {
      if (mounted) setState(() => _abriendo = false);
    }
  }

  void _avisarFaltantes(Plano plano) {
    final partes = [
      if (plano.recortado) 'El plano es muy grande y se muestra incompleto.',
      if (plano.omitidos.isNotEmpty)
        'Sin dibujar: ${plano.omitidos.entries.map((e) => '${e.value} ${e.key}').join(', ')}.',
    ];
    if (partes.isNotEmpty) _avisar(partes.join(' '));
  }

  void _avisar(String mensaje) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(mensaje)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Visor CAD')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.architecture, size: 72),
              const SizedBox(height: 16),
              const Text(
                'Abre planos DXF. Todo se queda en tu celular.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (_abriendo)
                const CircularProgressIndicator()
              else
                FilledButton.icon(
                  onPressed: _abrir,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Abrir plano'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
