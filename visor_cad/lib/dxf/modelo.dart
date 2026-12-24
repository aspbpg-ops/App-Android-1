import 'dart:typed_data';

/// Capa del plano. [color] es un valor ARGB; [colorAdaptable] indica que se
/// pinta blanco o negro según el fondo.
class Capa {
  Capa(this.nombre, {this.color = colorAdaptable, this.visible = true});

  final String nombre;
  final int color;
  bool visible;
}

/// Color 7 de AutoCAD: se invierte según el fondo.
const int colorAdaptable = 0;

/// Segmentos de una misma capa y color: x1, y1, x2, y2, ...
class Trazos {
  Trazos(this.capa, this.color, this.puntos);

  final int capa;
  final int color;
  final Float32List puntos;
}

class Texto {
  Texto(
    this.capa,
    this.color,
    this.contenido,
    this.x,
    this.y,
    this.alto,
    this.angulo,
    this.alineacion,
    this.vertical,
  );

  final int capa;
  final int color;
  final String contenido;
  final double x;
  final double y;
  final double alto;

  /// Radianes, en sentido horario (coordenadas de pantalla).
  final double angulo;

  /// Fracción del ancho que queda a la izquierda del punto de inserción.
  final double alineacion;

  /// Fracción del alto que queda arriba del punto de inserción.
  final double vertical;
}

/// Plano ya aplanado y listo para dibujar. La Y crece hacia abajo y el origen
/// es el centro del dibujo, para no perder precisión con coordenadas grandes.
class Plano {
  Plano({
    required this.capas,
    required this.trazos,
    required this.textos,
    required this.ancho,
    required this.alto,
    required this.omitidos,
    required this.recortado,
  });

  final List<Capa> capas;
  final List<Trazos> trazos;
  final List<Texto> textos;
  final double ancho;
  final double alto;

  /// Tipos de entidad que no se dibujan, con su cantidad.
  final Map<String, int> omitidos;

  /// Verdadero si el plano era tan grande que se dejó una parte fuera.
  final bool recortado;

  bool get vacio => trazos.isEmpty && textos.isEmpty;
}

class ErrorDxf implements Exception {
  ErrorDxf(this.mensaje);

  final String mensaje;

  @override
  String toString() => mensaje;
}
