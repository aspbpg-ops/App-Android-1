import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'dxf/modelo.dart';
import 'pintor.dart';

class VisorPage extends StatefulWidget {
  const VisorPage({required this.nombre, required this.plano, super.key});

  final String nombre;
  final Plano plano;

  @override
  State<VisorPage> createState() => _VisorPageState();
}

class _VisorPageState extends State<VisorPage> {
  final _vista = ValueNotifier<Vista>((origen: Offset.zero, escala: 1));
  Size? _tamano;
  Offset _anclaje = Offset.zero;
  double _escalaInicial = 1;
  bool _fondoClaro = false;
  int _revisionCapas = 0;

  @override
  void dispose() {
    _vista.dispose();
    super.dispose();
  }

  void _encuadrar() {
    final tamano = _tamano;
    if (tamano == null) return;
    final plano = widget.plano;
    final escala =
        0.92 *
        math.min(
          tamano.width / math.max(plano.ancho, 1e-9),
          tamano.height / math.max(plano.alto, 1e-9),
        );
    _vista.value = (
      origen: tamano.center(Offset.zero),
      escala: escala.isFinite && escala > 0 ? escala : 1,
    );
  }

  void _empezarGesto(ScaleStartDetails d) {
    final (:origen, :escala) = _vista.value;
    _escalaInicial = escala;
    // Punto del plano que está bajo los dedos.
    _anclaje = (d.localFocalPoint - origen) / escala;
  }

  void _moverGesto(ScaleUpdateDetails d) {
    final escala = (_escalaInicial * d.scale).clamp(1e-9, 1e9);
    _vista.value = (
      origen: d.localFocalPoint - _anclaje * escala,
      escala: escala,
    );
  }

  void _mostrarCapas() {
    final capas = widget.plano.capas;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, actualizar) {
          void cambiar(void Function() accion) {
            actualizar(accion);
            setState(() => _revisionCapas++);
          }

          void todas({required bool visible}) => cambiar(() {
            for (final c in capas) {
              c.visible = visible;
            }
          });

          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.7,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => todas(visible: true),
                      child: const Text('Encender todas'),
                    ),
                    TextButton(
                      onPressed: () => todas(visible: false),
                      child: const Text('Apagar todas'),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: capas.length,
                    itemBuilder: (context, i) => CheckboxListTile(
                      title: Text(capas[i].nombre),
                      secondary: Icon(
                        Icons.square,
                        color: capas[i].color == colorAdaptable
                            ? Theme.of(context).colorScheme.onSurface
                            : Color(capas[i].color),
                      ),
                      value: capas[i].visible,
                      onChanged: (v) =>
                          cambiar(() => capas[i].visible = v ?? true),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.nombre, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Ver todo',
            onPressed: _encuadrar,
            icon: const Icon(Icons.fit_screen),
          ),
          IconButton(
            tooltip: 'Capas',
            onPressed: _mostrarCapas,
            icon: const Icon(Icons.layers),
          ),
          IconButton(
            tooltip: 'Cambiar fondo',
            onPressed: () => setState(() => _fondoClaro = !_fondoClaro),
            icon: const Icon(Icons.contrast),
          ),
        ],
      ),
      body: ColoredBox(
        color: _fondoClaro ? Colors.white : const Color(0xFF16181C),
        child: LayoutBuilder(
          builder: (context, limites) {
            if (_tamano != limites.biggest) {
              _tamano = limites.biggest;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _encuadrar();
              });
            }
            return GestureDetector(
              onScaleStart: _empezarGesto,
              onScaleUpdate: _moverGesto,
              child: CustomPaint(
                size: Size.infinite,
                painter: PintorPlano(
                  widget.plano,
                  _vista,
                  fondoClaro: _fondoClaro,
                  capas: _revisionCapas,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
