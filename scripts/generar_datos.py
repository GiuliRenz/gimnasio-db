"""
generar_datos.py
Genera datos ficticios pero realistas para la base del gimnasio y los
guarda como CSV en la carpeta datos/.

Solo usa la biblioteca estándar de Python. Siempre genera los mismos datos
(semilla fija), así los resultados de las consultas son reproducibles.

Uso:  python3 scripts/generar_datos.py
"""

import csv
import random
from datetime import date, timedelta
from pathlib import Path

random.seed(42)

INICIO = date(2025, 1, 1)
CORTE = date(2026, 11, 30)          # "hoy" para el dataset
SALIDA = Path(__file__).resolve().parent.parent / "datos"
SALIDA.mkdir(exist_ok=True)

tablas = {}  # nombre -> (columnas, filas)


def guardar(nombre, columnas, filas):
    tablas[nombre] = (columnas, filas)


def primer_dia_mes(d):
    return d.replace(day=1)


def sumar_meses(d, n):
    m = d.month - 1 + n
    return date(d.year + m // 12, m % 12 + 1, 1)


def fin_de_mes(d):
    return sumar_meses(primer_dia_mes(d), 1) - timedelta(days=1)


def elegir(opciones, pesos):
    return random.choices(opciones, weights=pesos, k=1)[0]


# ---------------------------------------------------------------- sedes
sedes = [
    (1, "Sede Palermo",   "Palermo",   "Av. Santa Fe 3800",  date(2025, 1, 2)),
    (2, "Sede Caballito", "Caballito", "Av. Rivadavia 5100", date(2025, 1, 2)),
    (3, "Sede Belgrano",  "Belgrano",  "Av. Cabildo 2200",   date(2025, 9, 1)),
]
guardar("sedes", ["sede_id", "nombre", "barrio", "direccion", "fecha_apertura"], sedes)

# ---------------------------------------------------------------- planes
planes = [
    (1, "Musculación",            0,    True,  "Acceso libre a sala de musculación"),
    (2, "Clases 2x semana",       2,    False, "Hasta 2 clases grupales por semana"),
    (3, "Pase Libre",             None, True,  "Musculación + clases ilimitadas"),
    (4, "Pase Libre Estudiante",  None, True,  "Pase Libre con descuento para estudiantes"),
]
guardar("planes", ["plan_id", "nombre", "clases_semanales", "incluye_musculacion", "descripcion"], planes)

# Precios con aumentos trimestrales (inflación)
precio_base = {1: 28000, 2: 32000, 3: 45000, 4: 34000}
precios = []
historial_precios = {p: [] for p in precio_base}
d = INICIO
factor = 1.0
while d <= CORTE:
    for plan_id, base in precio_base.items():
        precio = round(base * factor / 500) * 500   # redondeo a $500
        precios.append((plan_id, d, f"{precio:.2f}"))
        historial_precios[plan_id].append((d, precio))
    d = sumar_meses(d, 3)
    factor *= random.uniform(1.06, 1.11)
guardar("precios_planes", ["plan_id", "vigente_desde", "precio"], precios)


def precio_en(plan_id, fecha):
    vigente = None
    for desde, precio in historial_precios[plan_id]:
        if desde <= fecha:
            vigente = precio
    return vigente


# ---------------------------------------------------------------- actividades
actividades = [
    (1, "Spinning",  "alta"),
    (2, "Funcional", "alta"),
    (3, "Yoga",      "baja"),
    (4, "Pilates",   "media"),
    (5, "CrossFit",  "alta"),
    (6, "Boxeo",     "alta"),
    (7, "Zumba",     "media"),
]
guardar("actividades", ["actividad_id", "nombre", "intensidad"], actividades)
cupo_actividad = {1: 20, 2: 25, 3: 15, 4: 12, 5: 16, 6: 18, 7: 30}
popularidad_actividad = {1: 1.4, 2: 1.5, 3: 1.0, 4: 0.9, 5: 1.1, 6: 0.8, 7: 0.9}

# ---------------------------------------------------------------- instructores
nombres_inst = [
    ("Lucía", "Fernández"), ("Martín", "Gómez"), ("Sofía", "Díaz"), ("Tomás", "Romero"),
    ("Camila", "Sosa"), ("Nicolás", "Álvarez"), ("Valentina", "Torres"), ("Federico", "Ruiz"),
    ("Agustina", "Benítez"), ("Julián", "Herrera"), ("Florencia", "Medina"), ("Matías", "Castro"),
]
instructores = []
inst_act = []
especialidades = [(1, 2), (3, 4), (5, 2), (6, 7), (1, 5), (3, 4), (2, 7), (6, 5), (1, 2), (3, 4), (5, 6), (7, 2)]
for i, (nom, ape) in enumerate(nombres_inst, start=1):
    sede = (i - 1) // 4 + 1
    ingreso = sedes[sede - 1][4] - timedelta(days=random.randint(10, 40))
    instructores.append((i, nom, ape, sede, ingreso))
    for a in especialidades[i - 1]:
        inst_act.append((i, a))
guardar("instructores", ["instructor_id", "nombre", "apellido", "sede_id", "fecha_ingreso"], instructores)
guardar("instructor_actividades", ["instructor_id", "actividad_id"], inst_act)

# ---------------------------------------------------------------- grilla de clases
horas = ["07:00", "08:00", "09:00", "12:00", "18:00", "19:00", "20:00"]
popularidad_hora = {"07:00": 0.9, "08:00": 1.0, "09:00": 0.7, "12:00": 0.6,
                    "18:00": 1.4, "19:00": 1.6, "20:00": 1.2}
clases = []
clase_id = 1
for sede_id, *_ in sedes:
    slots = random.sample([(dia, h) for dia in range(1, 7) for h in horas], 18)
    inst_sede = [x for x in instructores if x[3] == sede_id]
    for dia, h in sorted(slots):
        inst = random.choice(inst_sede)
        act = random.choice([a for (i, a) in inst_act if i == inst[0]])
        clases.append((clase_id, act, inst[0], sede_id, dia, h,
                       random.choice([45, 60, 60]), cupo_actividad[act]))
        clase_id += 1
guardar("clases", ["clase_id", "actividad_id", "instructor_id", "sede_id", "dia_semana",
                   "hora_inicio", "duracion_min", "cupo"], clases)

# ---------------------------------------------------------------- socios
NOMBRES = ["Juan", "María", "Santiago", "Paula", "Lucas", "Carolina", "Mateo", "Micaela",
           "Benjamín", "Julieta", "Joaquín", "Rocío", "Facundo", "Antonella", "Gonzalo",
           "Milagros", "Franco", "Daniela", "Ignacio", "Belén", "Ezequiel", "Natalia",
           "Leandro", "Victoria", "Pablo", "Agustina", "Diego", "Florencia", "Bruno", "Lara",
           "Emiliano", "Candela", "Rodrigo", "Martina", "Alejandro", "Celeste", "Maximiliano",
           "Sabrina", "Germán", "Brenda"]
APELLIDOS = ["González", "Rodríguez", "Fernández", "López", "Martínez", "García", "Pérez",
             "Romero", "Sánchez", "Díaz", "Álvarez", "Torres", "Ruiz", "Ramírez", "Flores",
             "Acosta", "Benítez", "Medina", "Herrera", "Suárez", "Aguirre", "Giménez",
             "Molina", "Silva", "Castro", "Rojas", "Ortiz", "Núñez", "Luna", "Juárez",
             "Cabrera", "Ríos", "Ferreyra", "Godoy", "Morales", "Domínguez", "Moreno", "Peralta"]


def sin_tildes(s):
    return (s.lower().replace("á", "a").replace("é", "e").replace("í", "i")
            .replace("ó", "o").replace("ú", "u").replace("ñ", "n"))


estacionalidad = {1: 1.6, 2: 1.3, 3: 1.5, 4: 1.1, 5: 0.9, 6: 0.7,
                  7: 0.7, 8: 0.9, 9: 1.2, 10: 1.2, 11: 1.0, 12: 0.6}
socios = []
socio_id = 1
mes = INICIO
while mes <= CORTE:
    n_altas = round(26 * estacionalidad[mes.month] * random.uniform(0.85, 1.15))
    for _ in range(n_altas):
        alta = mes + timedelta(days=random.randint(0, fin_de_mes(mes).day - 1))
        alta = max(alta, sedes[0][4])          # nadie se anota antes de la apertura
        if alta > CORTE:
            continue
        sedes_abiertas = [s for s in sedes if s[4] <= alta]
        sede = elegir([s[0] for s in sedes_abiertas],
                      [{1: 1.3, 2: 1.0, 3: 1.6}[s[0]] for s in sedes_abiertas])
        nom, ape = random.choice(NOMBRES), random.choice(APELLIDOS)
        email = f"{sin_tildes(nom)}.{sin_tildes(ape)}{socio_id}@example.com"
        socios.append([socio_id, nom, ape, email, None, sede, alta])
        socio_id += 1
    mes = sumar_meses(mes, 1)

# ---------------------------------------------------------------- membresías
prob_baja = {1: 0.08, 2: 0.09, 3: 0.05, 4: 0.07}
membresias = []
membresia_id = 1
for s in socios:
    sid, alta = s[0], s[6]
    plan = elegir([1, 2, 3, 4], [0.25, 0.25, 0.32, 0.18])
    edad = random.randint(18, 26) if plan == 4 else random.randint(16, 65)
    s[4] = alta - timedelta(days=edad * 365 + random.randint(0, 364))

    inicio = alta
    mes = primer_dia_mes(alta)
    while True:
        mes_sig = sumar_meses(mes, 1)
        if mes_sig > CORTE:
            membresias.append([membresia_id, sid, plan, inicio, None])
            membresia_id += 1
            break
        p = prob_baja[plan] * (1.8 if mes.month == 12 else 1.0)
        r = random.random()
        if r < p:                                    # baja
            fin = fin_de_mes(mes)
            membresias.append([membresia_id, sid, plan, inicio, fin])
            membresia_id += 1
            if random.random() < 0.22:               # vuelve más adelante
                vuelve = sumar_meses(mes, random.randint(2, 7))
                vuelve += timedelta(days=random.randint(0, 20))
                if vuelve <= CORTE:
                    inicio, mes = vuelve, primer_dia_mes(vuelve)
                    plan = elegir([1, 2, 3, 4], [0.25, 0.25, 0.35, 0.15])
                    continue
            break
        elif r < p + 0.025:                          # cambio de plan
            fin = fin_de_mes(mes)
            membresias.append([membresia_id, sid, plan, inicio, fin])
            membresia_id += 1
            plan = random.choice([x for x in (1, 2, 3, 4) if x != plan])
            inicio, mes = mes_sig, mes_sig
            continue
        mes = mes_sig

guardar("socios", ["socio_id", "nombre", "apellido", "email", "fecha_nacimiento", "sede_id", "fecha_alta"], socios)
guardar("membresias", ["membresia_id", "socio_id", "plan_id", "fecha_inicio", "fecha_fin"], membresias)

# ---------------------------------------------------------------- cuotas y pagos
medios = ["mercadopago", "transferencia", "debito", "efectivo", "credito"]
cuotas, pagos = [], []
cuota_id = pago_id = 1
for m_id, sid, plan, inicio, fin in membresias:
    periodo = primer_dia_mes(inicio)
    ultimo = primer_dia_mes(fin) if fin else primer_dia_mes(CORTE)
    while periodo <= ultimo:
        monto = precio_en(plan, periodo)
        venc = periodo + timedelta(days=9)
        cuotas.append((cuota_id, m_id, periodo, f"{monto:.2f}", venc))
        r = random.random()
        if r < 0.80:
            fecha_pago = periodo + timedelta(days=random.randint(0, 9))
        elif r < 0.97:
            fecha_pago = periodo + timedelta(days=random.randint(10, 35))   # paga tarde
        else:
            fecha_pago = None                                                # no paga
        fecha_pago = max(fecha_pago, inicio) if fecha_pago else None
        if fecha_pago and fecha_pago <= CORTE:
            pesos_medios = [35, 25, 20, 12 if periodo.year == 2025 else 7, 8]
            pagos.append((pago_id, cuota_id, fecha_pago, f"{monto:.2f}", elegir(medios, pesos_medios)))
            pago_id += 1
        cuota_id += 1
        periodo = sumar_meses(periodo, 1)
guardar("cuotas", ["cuota_id", "membresia_id", "periodo", "monto", "fecha_vencimiento"], cuotas)
guardar("pagos", ["pago_id", "cuota_id", "fecha_pago", "monto", "medio_pago"], pagos)

# ---------------------------------------------------------------- reservas
socio_sede = {s[0]: s[5] for s in socios}
clases_por_sede = {}
for c in clases:
    clases_por_sede.setdefault(c[3], []).append(c)
preferidas = {s[0]: random.sample(range(1, 8), 2) for s in socios}
# Socios "fantasma": siguen pagando pero dejaron de venir hace un tiempo
abandono = {s[0]: CORTE - timedelta(days=random.randint(35, 120))
            for s in socios if random.random() < 0.08}
ocupacion = {}  # (clase_id, fecha) -> cantidad
reservas = []
reserva_id = 1

semana = INICIO - timedelta(days=INICIO.weekday())   # lunes
while semana <= CORTE:
    for m_id, sid, plan, inicio, fin in membresias:
        if plan == 1:
            continue
        fin_ef = min(fin or CORTE, CORTE)
        if inicio > semana + timedelta(days=6) or fin_ef < semana:
            continue
        if plan == 2:
            n = elegir([0, 1, 2], [0.2, 0.35, 0.45])
        else:
            n = elegir([0, 1, 2, 3, 4], [0.15, 0.2, 0.3, 0.25, 0.1])
        # Los socios que se van a ir asisten menos en sus últimas semanas
        if fin and (fin - semana).days < 45 and random.random() < 0.6:
            n = 0
        if sid in abandono and semana >= abandono[sid]:
            n = 0
        candidatas = [c for c in clases_por_sede[socio_sede[sid]]
                      if inicio <= semana + timedelta(days=c[4] - 1) <= fin_ef]
        elegidas = set()
        for _ in range(n):
            if not candidatas:
                break
            pesos = [popularidad_hora[c[5]] * popularidad_actividad[c[1]]
                     * (4 if c[1] in preferidas[sid] else 1) for c in candidatas]
            c = elegir(candidatas, pesos)
            fecha = semana + timedelta(days=c[4] - 1)
            clave = (c[0], fecha)
            if c[0] in elegidas or ocupacion.get(clave, 0) >= c[7]:
                continue
            elegidas.add(c[0])
            ocupacion[clave] = ocupacion.get(clave, 0) + 1
            asistio = random.random() < 0.88
            reservas.append((reserva_id, c[0], sid, fecha, asistio))
            reserva_id += 1
    semana += timedelta(days=7)
guardar("reservas", ["reserva_id", "clase_id", "socio_id", "fecha", "asistio"], reservas)

# ---------------------------------------------------------------- escritura
for nombre, (columnas, filas) in tablas.items():
    with open(SALIDA / f"{nombre}.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(columnas)
        for fila in filas:
            w.writerow(["" if v is None else v for v in fila])
    print(f"{nombre:<24} {len(filas):>7} filas")
