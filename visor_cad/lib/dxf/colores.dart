import 'modelo.dart';

/// Convierte un índice de color de AutoCAD (ACI) a ARGB.
int colorAci(int indice) {
  const basicos = [
    0xFFFF0000, 0xFFFFFF00, 0xFF00FF00, 0xFF00FFFF, 0xFF0000FF, 0xFFFF00FF, //
    colorAdaptable, 0xFF808080, 0xFFC0C0C0,
  ];
  if (indice >= 1 && indice <= 9) return basicos[indice - 1];
  if (indice >= 250 && indice <= 255) {
    final gris = 51 + (indice - 250) * 40;
    return 0xFF000000 | gris << 16 | gris << 8 | gris;
  }
  if (indice < 10 || indice > 255) return colorAdaptable;

  // Del 10 al 249: 24 tonos, con 5 niveles de brillo, plenos o pálidos.
  final tono = (indice ~/ 10 - 1) * 15.0;
  const brillos = [1.0, 0.65, 0.5, 0.3, 0.15];
  final valor = brillos[(indice % 10) ~/ 2];
  final saturacion = indice.isOdd ? 0.5 : 1.0;
  int canal(double n) {
    final k = (n + tono / 60) % 6;
    final m = k < 4 - k ? k : 4 - k;
    final f = m < 0 ? 0.0 : (m > 1 ? 1.0 : m);
    return (255 * valor * (1 - saturacion * f)).round();
  }

  return 0xFF000000 | canal(5) << 16 | canal(3) << 8 | canal(1);
}
