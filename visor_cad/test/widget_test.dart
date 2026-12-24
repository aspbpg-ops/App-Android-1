import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visor_cad/dxf/lector.dart';
import 'package:visor_cad/dxf/modelo.dart';
import 'package:visor_cad/main.dart';
import 'package:visor_cad/visor.dart';

/// Arma un DXF a partir de pares «código, valor».
Uint8List dxf(List<Object> entidades, {List<Object> bloques = const []}) {
  final pares = <Object>[
    0, 'SECTION', 2, 'TABLES', //
    0, 'LAYER', 2, 'MUROS', 62, 1, 70, 0,
    0, 'LAYER', 2, 'OCULTA', 62, -3, 70, 0,
    0, 'ENDSEC',
    0, 'SECTION', 2, 'BLOCKS', ...bloques, 0, 'ENDSEC',
    0, 'SECTION', 2, 'ENTITIES', ...entidades, 0, 'ENDSEC',
    0, 'EOF',
  ];
  return utf8.encode(pares.join('\n'));
}

const linea = [0, 'LINE', 8, 'MUROS', 10, 0, 20, 0, 11, 10, 21, 5];

void main() {
  test('lee líneas, capas, colores y centra el dibujo', () {
    final plano = leerDxf(dxf(linea));
    expect(plano.ancho, 10);
    expect(plano.alto, 5);
    expect(plano.trazos.single.color, 0xFFFF0000);
    // Centrado y con la Y hacia abajo.
    expect(plano.trazos.single.puntos, [-5, 2.5, 5, -2.5]);
    expect(plano.capas.map((c) => c.visible), [true, false]);
  });

  test('un bloque se coloca girado y escalado, y hereda la capa', () {
    final plano = leerDxf(
      dxf(
        [0, 'INSERT', 8, 'MUROS', 2, 'B', 10, 0, 20, 0, 41, 2, 42, 2, 50, 90],
        bloques: [
          0, 'BLOCK', 2, 'B', 10, 0, 20, 0, //
          0, 'LINE', 8, '0', 10, 0, 20, 0, 11, 5, 21, 0,
          0, 'ENDBLK',
        ],
      ),
    );
    expect(plano.ancho, closeTo(0, 1e-6));
    expect(plano.alto, closeTo(10, 1e-6));
    expect(plano.capas[plano.trazos.single.capa].nombre, 'MUROS');
  });

  test('el bulge de una polilínea dibuja un semicírculo', () {
    final plano = leerDxf(
      dxf([0, 'LWPOLYLINE', 90, 2, 10, 0, 20, 0, 42, 1, 10, 10, 20, 0]),
    );
    expect(plano.ancho, closeTo(10, 1e-6));
    expect(plano.alto, closeTo(5, 1e-6));
  });

  test('cuenta lo que no sabe dibujar', () {
    final plano = leerDxf(dxf([...linea, 0, 'HATCH', 8, 'MUROS']));
    expect(plano.omitidos, {'HATCH': 1});
  });

  test('limpia el formato de los textos', () {
    expect(
      limpiarTexto(r'{\fArial|b0;TUBO %%c4}\PNIVEL 1'),
      'TUBO Ø4\nNIVEL 1',
    );
  });

  test('explica por qué no abre un DWG o un archivo cualquiera', () {
    expect(() => leerDxf(utf8.encode('AC1032....')), throwsA(isA<ErrorDxf>()));
    expect(() => leerDxf(utf8.encode('hola\nmundo')), throwsA(isA<ErrorDxf>()));
    expect(() => leerDxf(Uint8List(0)), throwsA(isA<ErrorDxf>()));
  });

  testWidgets('la pantalla inicial ofrece abrir un plano', (tester) async {
    await tester.pumpWidget(const VisorApp());
    expect(find.text('Abrir plano'), findsOneWidget);
  });

  testWidgets('el visor dibuja y permite apagar capas', (tester) async {
    final plano = leerDxf(
      dxf([
        ...linea,
        0, 'TEXT', 8, 'MUROS', 10, 0, 20, 0, 40, 1, 1, 'Sala', //
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VisorPage(nombre: 'casa.dxf', plano: plano),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Capas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MUROS'));
    await tester.pumpAndSettle();
    expect(plano.capas.first.visible, isFalse);
    expect(tester.takeException(), isNull);
  });
}
