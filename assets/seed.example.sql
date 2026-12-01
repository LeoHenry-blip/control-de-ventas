-- PLANTILLA de assets/seed.sql (sin datos reales).
-- Copia este archivo como assets/seed.sql antes de compilar:
--   copy assets\seed.example.sql assets\seed.sql
-- El seed.sql real NO se sube al repositorio (contiene usuarios, ventas y ganancias).
-- Se ejecuta SOLO la primera vez, cuando la base inventario.db no existe.
-- El resto de tablas y columnas (tienda, categorias, sync_id, etc.) las crea lib/db.dart al abrir.

CREATE TABLE productos (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nombre TEXT,
  imagen TEXT,
  stock INTEGER,
  precio_venta REAL,
  precio_capital REAL,
  fecha TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE usuarios (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nombre TEXT,
  usuario TEXT UNIQUE,
  password TEXT,
  rol TEXT NOT NULL CHECK (rol IN ('admin','jefe','vendedor')),
  estado INTEGER DEFAULT 1,
  fecha_creacion TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE ventas (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  id_producto INTEGER REFERENCES productos(id),
  id_vendedor INTEGER REFERENCES usuarios(id),
  cantidad INTEGER,
  precio_unitario REAL,
  precio_capital_unitario REAL,
  total REAL,
  ganancia REAL,
  fecha TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE reinversiones (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  monto REAL NOT NULL,
  observacion TEXT,
  id_usuario INTEGER NOT NULL,
  fecha TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE reinversiones_detalle (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  reinversion_id INTEGER NOT NULL REFERENCES reinversiones(id) ON DELETE CASCADE,
  producto_id INTEGER NOT NULL REFERENCES productos(id),
  cantidad INTEGER NOT NULL,
  precio_unitario REAL NOT NULL,
  subtotal REAL NOT NULL
);

CREATE TABLE ganancias_recogidas (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  monto REAL NOT NULL,
  fecha_inicio TEXT NOT NULL,
  fecha_fin TEXT NOT NULL,
  fecha_recogida TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
