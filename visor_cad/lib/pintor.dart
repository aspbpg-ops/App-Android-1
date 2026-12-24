import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'dxf/modelo.dart';

/// Posición del plano en pantalla: punto = origen + plano * escala.
typedef Vista = ({Offset origen, double escala});

class PintorPlano extends CustomPainter {
  PintorPlano(this.plano, this.vista, {required this.fondoClaro, this.capas})
    : super(repaint: vista);

  final Plano plano;
  final ValueNotifier<Vista> vista;
  final bool fondoClaro;

  /// Cambia cuando se encienden o apagan capas.
  final Object? capas;

  Color _color(int argb) => argb == colorAdaptable
      ? (fondoClaro ? Colors.black : Colors.white)
      : Color(argb);

  @override
  void paint(Canvas canvas, Size size) {
    final (:origen, :escala) = vista.value;
    canvas
      ..clipRect(Offset.zero & size)
      ..save()
      ..translate(origen.dx, origen.dy)
      ..scale(escala);
    final pincel = Paint()..strokeWidth = 0; // Siempre de un pixel.
    for (final t in plano.trazos) {
      if (!plano.capas[t.capa].visible) continue;
      pincel.color = _color(t.color);
      canvas.drawRawPoints(ui.PointMode.lines, t.puntos, pincel);
    }
    canvas.restore();

    final pantalla = (Offset.zero & size).inflate(200);
    var dibujados = 0;
    for (final t in plano.textos) {
      if (!plano.capas[t.capa].visible) continue;
      final alto = t.alto * escala;
      // Los textos ilegibles no se dibujan: es lo que más frena al alejar.
      if (alto < 4 || alto > 2000) continue;
      final punto = origen + Offset(t.x, t.y) * escala;
      if (!pantalla.contains(punto)) continue;
      if (++dibujados > 600) break;
      final medida = TextPainter(
        text: TextSpan(
          text: t.contenido,
          style: TextStyle(color: _color(t.color), fontSize: alto, height: 1.2),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas
        ..save()
        ..translate(punto.dx, punto.dy)
        ..rotate(t.angulo);
      medida
        ..paint(
          canvas,
          Offset(-medida.width * t.alineacion, -medida.height * t.vertical),
        )
        ..dispose();
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(PintorPlano anterior) =>
      anterior.plano != plano ||
      anterior.fondoClaro != fondoClaro ||
      anterior.capas != capas;
}
