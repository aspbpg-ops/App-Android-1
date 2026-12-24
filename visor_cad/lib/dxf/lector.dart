import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'colores.dart';
import 'modelo.dart';

/// Límites pensados para un celular modesto.
const int maxSegmentos = 1500000;
const int maxTextos = 20000;

/// Lee un DXF de texto y lo aplana a segmentos y textos.
Plano leerDxf(Uint8List bytes) {
  final cabecera = String.fromCharCodes(bytes.take(22));
  if (cabecera.startsWith('AutoCAD Binary DXF')) {
    throw ErrorDxf('Es un DXF binario. Guárdalo como DXF de texto (ASCII).');
  }
  if (RegExp(r'^AC10\d\d').hasMatch(cabecera)) {
    throw ErrorDxf(
      'Es un archivo DWG. En AutoCAD usa «Guardar como» y elige '
      'DXF.',
    );
  }
  String contenido;
  try {
    contenido = utf8.decode(bytes);
  } on FormatException {
    // Las versiones anteriores a 2007 usan la página de códigos de Windows.
    contenido = latin1.decode(bytes);
  }
  return _Lector(const LineSplitter().convert(contenido)).leer();
}

class _Par {
  _Par(this.codigo, this.valor);

  final int codigo;
  final String valor;
}

class _Entidad {
  _Entidad(this.tipo);

  final String tipo;
  final List<_Par> pares = [];

  /// Vértices de una POLYLINE o atributos de un INSERT.
  final List<_Entidad> hijos = [];

  String? texto(int codigo) {
    for (final p in pares) {
      if (p.codigo == codigo) return p.valor;
    }
    return null;
  }

  double num_(int codigo, [double otro = 0]) =>
      double.tryParse(texto(codigo)?.trim() ?? '') ?? otro;

  int entero(int codigo, [int otro = 0]) =>
      int.tryParse(texto(codigo)?.trim() ?? '') ?? otro;

  List<double> numeros(int codigo) => [
    for (final p in pares)
      if (p.codigo == codigo) double.tryParse(p.valor.trim()) ?? 0,
  ];
}

class _Bloque {
  double x = 0;
  double y = 0;
  final List<_Entidad> entidades = [];
}

/// Transformación afín 2D.
class _Mat {
  const _Mat(this.a, this.b, this.c, this.d, this.e, this.f);

  static const identidad = _Mat(1, 0, 0, 1, 0, 0);

  final double a, b, c, d, e, f;

  double x(double px, double py) => a * px + c * py + e;
  double y(double px, double py) => b * px + d * py + f;

  _Mat por(_Mat o) => _Mat(
    a * o.a + c * o.b,
    b * o.a + d * o.b,
    a * o.c + c * o.d,
    b * o.c + d * o.d,
    a * o.e + c * o.f + e,
    b * o.e + d * o.f + f,
  );
}

/// Lo que una entidad hereda del bloque que la inserta.
class _Contexto {
  const _Contexto(this.mat, this.capa, this.color, this.nivel);

  final _Mat mat;
  final int capa;
  final int color;
  final int nivel;
}

class _Lector {
  _Lector(this.lineas);

  final List<String> lineas;
  final List<Capa> capas = [];
  final Map<String, int> indiceCapas = {};
  final Map<String, _Bloque> bloques = {};
  final Map<(int, int), List<double>> trazos = {};
  final List<Texto> textos = [];
  final Map<String, int> omitidos = {};
  int segmentos = 0;
  int visitas = 0;
  bool recortado = false;

  Plano leer() {
    final principales = <_Entidad>[];
    final todas = _entidades();
    if (todas.isEmpty) throw ErrorDxf('El archivo no parece un DXF válido.');

    var seccion = '';
    _Bloque? bloque;
    _Entidad? padre;
    for (final e in todas) {
      if (e.tipo == 'SECTION') {
        seccion = e.texto(2) ?? '';
      } else if (e.tipo == 'ENDSEC') {
        seccion = '';
        padre = null;
      } else if (seccion == 'TABLES' && e.tipo == 'LAYER') {
        _agregarCapa(e);
      } else if (seccion == 'BLOCKS' && e.tipo == 'BLOCK') {
        bloque = _Bloque()
          ..x = e.num_(10)
          ..y = e.num_(20);
        bloques[e.texto(2) ?? ''] = bloque;
      } else if (seccion == 'BLOCKS' && e.tipo == 'ENDBLK') {
        bloque = null;
        padre = null;
      } else if (seccion == 'ENTITIES' || seccion == 'BLOCKS') {
        final destino = seccion == 'ENTITIES' ? principales : bloque?.entidades;
        if (e.tipo == 'SEQEND') {
          padre = null;
        } else if (e.tipo == 'VERTEX' || e.tipo == 'ATTRIB') {
          padre?.hijos.add(e);
        } else {
          destino?.add(e);
          final conHijos =
              e.tipo == 'POLYLINE' || (e.tipo == 'INSERT' && e.entero(66) == 1);
          padre = conHijos ? e : null;
        }
      }
    }

    const raiz = _Contexto(_Mat.identidad, -1, colorAdaptable, 0);
    for (final e in principales) {
      // El espacio papel (láminas) se dibujaría encima del modelo.
      if (e.entero(67) == 1) continue;
      _dibujar(e, raiz);
    }
    return _armar();
  }

  List<_Entidad> _entidades() {
    final lista = <_Entidad>[];
    _Entidad? actual;
    for (var i = 0; i + 1 < lineas.length; i += 2) {
      final codigo = int.tryParse(lineas[i].trim());
      if (codigo == null) {
        throw ErrorDxf('El archivo está dañado o no es DXF (línea ${i + 1}).');
      }
      final valor = lineas[i + 1];
      if (codigo == 0) {
        final tipo = valor.trim();
        if (tipo == 'EOF') break;
        actual = _Entidad(tipo);
        lista.add(actual);
      } else {
        actual?.pares.add(_Par(codigo, valor));
      }
    }
    return lista;
  }

  void _agregarCapa(_Entidad e) {
    final nombre = e.texto(2) ?? '0';
    final color = e.entero(62, 7);
    final real = e.texto(420) != null
        ? 0xFF000000 | e.entero(420)
        : colorAci(color.abs());
    indiceCapas[nombre] = capas.length;
    capas.add(
      Capa(
        nombre,
        color: real,
        // Color negativo: apagada. Bit 1 de las banderas: congelada.
        visible: color >= 0 && e.entero(70) & 1 == 0,
      ),
    );
  }

  int _capa(String nombre) => indiceCapas.putIfAbsent(nombre, () {
    capas.add(Capa(nombre));
    return capas.length - 1;
  });

  void _dibujar(_Entidad e, _Contexto ctx) {
    if (e.entero(60) == 1) return; // Invisible.
    // Cota a los bloques que se insertan a sí mismos en abanico.
    if (++visitas > 3000000) {
      recortado = true;
      return;
    }

    final nombreCapa = e.texto(8) ?? '0';
    // Dentro de un bloque, la capa 0 toma la capa de la inserción.
    final capa = nombreCapa == '0' && ctx.capa >= 0
        ? ctx.capa
        : _capa(nombreCapa);
    final aci = e.entero(62, 256);
    final int color;
    if (e.texto(420) != null) {
      color = 0xFF000000 | e.entero(420);
    } else if (aci == 0) {
      color = ctx.color; // Por bloque.
    } else if (aci == 256) {
      color = capas[capa].color; // Por capa.
    } else {
      color = colorAci(aci);
    }

    // Con extrusión hacia -Z, las coordenadas propias van reflejadas en X.
    const deObjeto = {
      'CIRCLE', 'ARC', 'LWPOLYLINE', 'POLYLINE', 'TEXT', 'ATTRIB', 'SOLID', //
      'TRACE', 'INSERT',
    };
    final mat = e.num_(230, 1) < 0 && deObjeto.contains(e.tipo)
        ? ctx.mat.por(const _Mat(-1, 0, 0, 1, 0, 0))
        : ctx.mat;

    List<double> salida() => trazos.putIfAbsent((capa, color), () => []);

    void linea(double x1, double y1, double x2, double y2) {
      if (segmentos >= maxSegmentos) {
        recortado = true;
        return;
      }
      final ax = mat.x(x1, y1), ay = mat.y(x1, y1);
      final bx = mat.x(x2, y2), by = mat.y(x2, y2);
      // Descarta coordenadas absurdas o que no son números.
      if (![ax, ay, bx, by].every((v) => v.abs() < 1e12)) return;
      salida().addAll([ax, ay, bx, by]);
      segmentos++;
    }

    void cadena(List<(double, double)> p, {bool cerrada = false}) {
      for (var i = 0; i + 1 < p.length; i++) {
        linea(p[i].$1, p[i].$2, p[i + 1].$1, p[i + 1].$2);
      }
      if (cerrada && p.length > 2) {
        linea(p.last.$1, p.last.$2, p.first.$1, p.first.$2);
      }
    }

    void arco(double cx, double cy, double r, double inicio, double barrido) {
      final n = math.max(2, (barrido.abs() / (math.pi / 36)).ceil());
      cadena([
        for (var i = 0; i <= n; i++)
          (
            cx + r * math.cos(inicio + barrido * i / n),
            cy + r * math.sin(inicio + barrido * i / n),
          ),
      ]);
    }

    double positivo(double angulo) {
      final a = angulo % (2 * math.pi);
      return a <= 1e-9 ? a + 2 * math.pi : a;
    }

    /// Polilínea cuyos tramos pueden ser arcos (bulge).
    void polilinea(List<(double, double, double)> v, bool cerrada) {
      final tramos = cerrada ? v.length : v.length - 1;
      for (var i = 0; i < tramos; i++) {
        final (x1, y1, bulge) = v[i];
        final (x2, y2, _) = v[(i + 1) % v.length];
        final cuerda = math.sqrt(math.pow(x2 - x1, 2) + math.pow(y2 - y1, 2));
        if (bulge.abs() < 1e-9 || cuerda < 1e-12) {
          linea(x1, y1, x2, y2);
          continue;
        }
        final barrido = 4 * math.atan(bulge);
        final r = cuerda * (1 + bulge * bulge) / (4 * bulge.abs());
        // Distancia con signo del punto medio de la cuerda al centro.
        final h = cuerda * (1 - bulge * bulge) / (4 * bulge);
        final cx = (x1 + x2) / 2 - (y2 - y1) / cuerda * h;
        final cy = (y1 + y2) / 2 + (x2 - x1) / cuerda * h;
        arco(cx, cy, r, math.atan2(y1 - cy, x1 - cx), barrido);
      }
    }

    void texto(
      String crudo,
      double x,
      double y,
      double alto,
      double angulo,
      double alineacion,
      double vertical,
    ) {
      final limpio = limpiarTexto(crudo);
      if (limpio.isEmpty || alto <= 0) return;
      if (textos.length >= maxTextos) {
        recortado = true;
        return;
      }
      // Dirección y tamaño del texto después de la transformación.
      final dx = mat.a * math.cos(angulo) + mat.c * math.sin(angulo);
      final dy = mat.b * math.cos(angulo) + mat.d * math.sin(angulo);
      final escala = math.sqrt(mat.c * mat.c + mat.d * mat.d);
      final px = mat.x(x, y), py = mat.y(x, y);
      if (![px, py, alto * escala].every((v) => v.abs() < 1e12)) return;
      textos.add(
        Texto(
          capa,
          color,
          limpio,
          px,
          py,
          alto * escala,
          -math.atan2(dy, dx),
          alineacion,
          vertical,
        ),
      );
    }

    switch (e.tipo) {
      case 'LINE':
        linea(e.num_(10), e.num_(20), e.num_(11), e.num_(21));
      case 'CIRCLE':
        arco(e.num_(10), e.num_(20), e.num_(40), 0, 2 * math.pi);
      case 'ARC':
        final a = e.num_(50) * math.pi / 180;
        final b = e.num_(51) * math.pi / 180;
        arco(e.num_(10), e.num_(20), e.num_(40), a, positivo(b - a));
      case 'ELLIPSE':
        final cx = e.num_(10), cy = e.num_(20);
        final ux = e.num_(11), uy = e.num_(21);
        final razon = e.num_(40, 1) * (e.num_(230, 1) < 0 ? -1 : 1);
        final a = e.num_(41);
        final barrido = positivo(e.num_(42, 2 * math.pi) - a);
        final n = math.max(2, (barrido / (math.pi / 36)).ceil());
        cadena([
          for (var i = 0; i <= n; i++)
            (
              cx +
                  ux * math.cos(a + barrido * i / n) -
                  uy * razon * math.sin(a + barrido * i / n),
              cy +
                  uy * math.cos(a + barrido * i / n) +
                  ux * razon * math.sin(a + barrido * i / n),
            ),
        ]);
      case 'LWPOLYLINE':
        final v = <(double, double, double)>[];
        for (final p in e.pares) {
          final n = double.tryParse(p.valor.trim()) ?? 0;
          if (p.codigo == 10) {
            v.add((n, 0, 0));
          } else if (p.codigo == 20 && v.isNotEmpty) {
            v.last = (v.last.$1, n, v.last.$3);
          } else if (p.codigo == 42 && v.isNotEmpty) {
            v.last = (v.last.$1, v.last.$2, n);
          }
        }
        polilinea(v, e.entero(70) & 1 == 1);
      case 'POLYLINE':
        if (e.entero(70) & (16 | 64) != 0) {
          _omitir('MALLA 3D');
          break;
        }
        polilinea([
          for (final h in e.hijos)
            // 16: punto de control de una curva suavizada; no se dibuja.
            if (h.entero(70) & 16 == 0) (h.num_(10), h.num_(20), h.num_(42)),
        ], e.entero(70) & 1 == 1);
      case 'SPLINE':
        cadena(_spline(e));
      case 'LEADER':
        final xs = e.numeros(10), ys = e.numeros(20);
        cadena([
          for (var i = 0; i < math.min(xs.length, ys.length); i++)
            (xs[i], ys[i]),
        ]);
      case 'SOLID' || 'TRACE' || '3DFACE':
        // SOLID y TRACE guardan la tercera y cuarta esquina cruzadas.
        final orden = e.tipo == '3DFACE' ? [0, 1, 2, 3] : [0, 1, 3, 2];
        cadena([
          for (final i in orden)
            (e.num_(10 + i, e.num_(12)), e.num_(20 + i, e.num_(22))),
        ], cerrada: true);
      case 'TEXT' || 'ATTRIB':
        final h = e.entero(72);
        final v = e.entero(e.tipo == 'ATTRIB' ? 74 : 73);
        final usaSegundo = (h != 0 || v != 0) && e.texto(11) != null;
        texto(
          e.texto(1) ?? '',
          e.num_(usaSegundo ? 11 : 10),
          e.num_(usaSegundo ? 21 : 20),
          e.num_(40),
          e.num_(50) * math.pi / 180,
          h == 1 || h == 4 ? 0.5 : (h == 2 ? 1 : 0),
          v == 3 ? 0 : (v == 2 || h == 4 ? 0.5 : 1),
        );
      case 'MTEXT':
        final union = e.pares.where((p) => p.codigo == 3).map((p) => p.valor);
        final punto = e.entero(71, 1) - 1;
        texto(
          union.join() + (e.texto(1) ?? ''),
          e.num_(10),
          e.num_(20),
          e.num_(40),
          e.texto(11) != null
              ? math.atan2(e.num_(21), e.num_(11))
              : e.num_(50) * math.pi / 180,
          (punto % 3) / 2,
          (punto ~/ 3) / 2,
        );
      case 'INSERT':
        _insertar(e, _Contexto(mat, capa, color, ctx.nivel));
        for (final h in e.hijos) {
          // Los atributos ya vienen en coordenadas del dibujo.
          if (h.entero(70) & 1 == 0) {
            _dibujar(h, _Contexto(ctx.mat, capa, color, ctx.nivel));
          }
        }
      case 'DIMENSION':
        // La cota ya viene dibujada en un bloque anónimo.
        final b = bloques[e.texto(2)];
        if (b == null || ctx.nivel >= 8) {
          _omitir(e.tipo);
          break;
        }
        for (final hija in b.entidades) {
          _dibujar(hija, _Contexto(ctx.mat, capa, color, ctx.nivel + 1));
        }
      case 'POINT' || 'ATTDEF' || 'VIEWPORT':
        break;
      default:
        _omitir(e.tipo);
    }
  }

  void _insertar(_Entidad e, _Contexto ctx) {
    final b = bloques[e.texto(2)];
    if (b == null || ctx.nivel >= 8) return;
    final giro = e.num_(50) * math.pi / 180;
    final cos = math.cos(giro), sin = math.sin(giro);
    final sx = e.num_(41, 1), sy = e.num_(42, 1);
    final columnas = e.entero(70, 1).clamp(1, 200);
    final filas = e.entero(71, 1).clamp(1, 200);
    for (var f = 0; f < filas; f++) {
      for (var c = 0; c < columnas; c++) {
        final dx = c * e.num_(44), dy = f * e.num_(45);
        final mat = ctx.mat
            .por(_Mat(cos, sin, -sin, cos, e.num_(10), e.num_(20)))
            .por(_Mat(sx, 0, 0, sy, dx * 1.0 - b.x * sx, dy * 1.0 - b.y * sy));
        for (final hija in b.entidades) {
          if (segmentos >= maxSegmentos) {
            recortado = true;
            return;
          }
          _dibujar(hija, _Contexto(mat, ctx.capa, ctx.color, ctx.nivel + 1));
        }
      }
    }
  }

  /// Puntos de una spline (algoritmo de De Boor, con pesos).
  List<(double, double)> _spline(_Entidad e) {
    final grado = e.entero(71, 3);
    final nudos = e.numeros(40);
    final xs = e.numeros(10), ys = e.numeros(20);
    final pesos = e.numeros(41);
    final n = math.min(xs.length, ys.length);
    if (grado < 1 ||
        grado > 10 ||
        n <= grado ||
        nudos.length != n + grado + 1) {
      final ax = e.numeros(11), ay = e.numeros(21);
      final ajuste = math.min(ax.length, ay.length);
      return ajuste > 1
          ? [for (var i = 0; i < ajuste; i++) (ax[i], ay[i])]
          : [for (var i = 0; i < n; i++) (xs[i], ys[i])];
    }
    final inicio = nudos[grado], fin = nudos[n];
    final muestras = math.min(400, n * 8);
    final puntos = <(double, double)>[];
    var k = grado;
    for (var m = 0; m <= muestras; m++) {
      final t = inicio + (fin - inicio) * m / muestras;
      while (k < n - 1 && t >= nudos[k + 1]) {
        k++;
      }
      final d = [
        for (var j = 0; j <= grado; j++)
          () {
            final i = k - grado + j;
            final w = i < pesos.length ? pesos[i] : 1.0;
            return [xs[i] * w, ys[i] * w, w];
          }(),
      ];
      for (var r = 1; r <= grado; r++) {
        for (var j = grado; j >= r; j--) {
          final i = k - grado + j;
          final largo = nudos[i + grado - r + 1] - nudos[i];
          final a = largo == 0 ? 0.0 : (t - nudos[i]) / largo;
          for (var c = 0; c < 3; c++) {
            d[j][c] = (1 - a) * d[j - 1][c] + a * d[j][c];
          }
        }
      }
      final w = d[grado][2] == 0 ? 1.0 : d[grado][2];
      puntos.add((d[grado][0] / w, d[grado][1] / w));
    }
    return puntos;
  }

  void _omitir(String tipo) => omitidos[tipo] = (omitidos[tipo] ?? 0) + 1;

  Plano _armar() {
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    void medir(double x, double y) {
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
    }

    for (final t in trazos.values) {
      for (var i = 0; i < t.length; i += 2) {
        medir(t[i], t[i + 1]);
      }
    }
    for (final t in textos) {
      medir(t.x, t.y);
      medir(t.x, t.y + t.alto);
    }
    if (minX > maxX) minX = maxX = minY = maxY = 0;
    final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2;

    return Plano(
      capas: capas,
      trazos: [
        for (final MapEntry(:key, :value) in trazos.entries)
          if (value.isNotEmpty) Trazos(key.$1, key.$2, _centrar(value, cx, cy)),
      ],
      textos: [
        for (final t in textos)
          Texto(
            t.capa,
            t.color,
            t.contenido,
            t.x - cx,
            cy - t.y,
            t.alto,
            t.angulo,
            t.alineacion,
            t.vertical,
          ),
      ],
      ancho: maxX - minX,
      alto: maxY - minY,
      omitidos: omitidos,
      recortado: recortado,
    );
  }

  static Float32List _centrar(List<double> v, double cx, double cy) {
    final r = Float32List(v.length);
    for (var i = 0; i < v.length; i += 2) {
      r[i] = v[i] - cx;
      r[i + 1] = cy - v[i + 1];
    }
    return r;
  }
}

/// Quita los códigos de formato de TEXT y MTEXT.
String limpiarTexto(String crudo) {
  // Primero se apartan las barras y llaves que son texto de verdad.
  var t = crudo
      .replaceAll(r'\\', '\u0001')
      .replaceAll(r'\{', '\u0002')
      .replaceAll(r'\}', '\u0003');
  t = t.replaceAllMapped(
    RegExp(r'\\U\+([0-9A-Fa-f]{4})'),
    (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
  );
  t = t
      .replaceAll(r'\P', '\n')
      .replaceAll(r'\~', ' ')
      .replaceAllMapped(
        RegExp(r'\\S([^;]*?)[\^#/]([^;]*);'),
        (m) => '${m[1]}/${m[2]}',
      )
      .replaceAll(RegExp(r'\\[ACcFfHQTWp][^;\\]*;'), '')
      .replaceAll(RegExp(r'\\[LlOoKk]'), '')
      .replaceAll(RegExp('[{}]'), '')
      .replaceAll(RegExp('%%[cC]'), 'Ø')
      .replaceAll(RegExp('%%[dD]'), '°')
      .replaceAll(RegExp('%%[pP]'), '±')
      .replaceAll(RegExp('%%[uUoO]'), '');
  return t
      .replaceAll('\u0001', r'\')
      .replaceAll('\u0002', '{')
      .replaceAll('\u0003', '}')
      .trim();
}
